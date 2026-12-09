import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.39.8';

// Overall request deadline strictly inside Flutter GooglePlacesService's 8_000 ms
// client timeout (1_500 ms headroom for RTT, auth check, and JSON serialization)
// and shared across Places API (New) + Legacy fallback combined (AC7).
export const DEFAULT_REQUEST_DEADLINE_MS = 6_500;
const BASE_CORS_HEADERS = {
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  Vary: 'Origin',
};

// Process-local fallback rate limiter (used only when the authoritative
// PostgreSQL `check_and_increment_edge_rate_limit` RPC is unavailable, e.g.
// unit-test mocks without an `.rpc()` stub).
interface RateLimitEntry {
  count: number;
  resetAt: number;
}
const rateLimits = new Map<string, RateLimitEntry>();
const MAX_REQUESTS_PER_MINUTE = 60;
const RATE_LIMIT_WINDOW_SECONDS = 60;

export function resetRateLimitsForTesting(): void {
  rateLimits.clear();
}

export interface PlacesSearchDeps {
  getEnv?: (key: string) => string | undefined;
  fetchImpl?: typeof fetch;
  createSupabaseClient?: typeof createClient;
  timeoutMs?: number;
  now?: () => number;
}

function buildCorsResult(
  req: Request,
  getEnv: (k: string) => string | undefined,
): { allowed: boolean; headers: Record<string, string> } {
  const origin = req.headers.get('origin')?.trim();
  const configured = (getEnv('PLACES_ALLOWED_ORIGINS') || '')
    .split(',')
    .map((s) => s.trim())
    .filter((s) => s.length > 0);

  // Desktop native clients do not send an Origin header
  if (!origin) {
    return { allowed: true, headers: { ...BASE_CORS_HEADERS } };
  }

  // Browser origins require explicit allowlisting (no unconditional wildcard '*')
  if (configured.includes(origin)) {
    return {
      allowed: true,
      headers: { ...BASE_CORS_HEADERS, 'Access-Control-Allow-Origin': origin },
    };
  }

  return { allowed: false, headers: { ...BASE_CORS_HEADERS } };
}

function getRemainingDeadlineMs(deadlineAt: number, nowFn: () => number): number {
  return Math.max(0, deadlineAt - nowFn());
}

/**
 * Keeps the AbortController timeout active across BOTH the initial HTTP fetch
 * AND full response-body JSON consumption so a stalled response body cannot
 * hang the isolate after headers arrive promptly. If the shared overall request
 * deadline has already expired (timeoutMs <= 0), aborts immediately without
 * starting another upstream call.
 */
async function fetchJsonWithTimeout<T = any>(
  fetchImpl: typeof fetch,
  url: string,
  init: RequestInit | undefined,
  timeoutMs: number,
): Promise<{ res: Response; data: T }> {
  if (timeoutMs <= 0) {
    throw new DOMException('The operation was aborted.', 'AbortError');
  }
  const controller = new AbortController();
  let timedOut = false;
  let onAbortReject: (() => void) | null = null;
  const abortPromise = new Promise<never>((_resolve, reject) => {
    onAbortReject = () =>
      reject(new DOMException('The operation was aborted.', 'AbortError'));
  });
  const timer = setTimeout(() => {
    timedOut = true;
    controller.abort();
    onAbortReject?.();
  }, timeoutMs);

  let res: Response | undefined;
  try {
    res = await Promise.race([
      fetchImpl(url, { ...(init ?? {}), signal: controller.signal }),
      abortPromise,
    ]);
    const data = await Promise.race([res.json() as Promise<T>, abortPromise]);
    return { res, data };
  } catch (err) {
    if (timedOut) {
      try {
        await res?.body?.cancel();
      } catch {
        // ignore stream cancellation errors during timeout cleanup
      }
      throw new DOMException('The operation was aborted.', 'AbortError');
    }
    throw err;
  } finally {
    clearTimeout(timer);
  }
}

export async function handlePlacesSearchRequest(
  req: Request,
  deps: PlacesSearchDeps = {},
): Promise<Response> {
  const getEnv = deps.getEnv ?? ((k: string) => Deno.env.get(k));
  const fetchImpl = deps.fetchImpl ?? fetch;
  const createSupabaseClient = deps.createSupabaseClient ?? createClient;
  const nowFn = deps.now ?? (() => Date.now());
  const requestDeadlineMs = deps.timeoutMs ?? DEFAULT_REQUEST_DEADLINE_MS;
  const requestDeadlineAt = nowFn() + requestDeadlineMs;

  const cors = buildCorsResult(req, getEnv);
  if (!cors.allowed) {
    return new Response(
      JSON.stringify({ ok: false, error: 'Origin not allowed.' }),
      {
        headers: { ...cors.headers, 'Content-Type': 'application/json' },
        status: 403,
      },
    );
  }
  const corsHeaders = cors.headers;

  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  try {
    // 1. Require Authentication: Validate Supabase user session
    const authHeader = req.headers.get('Authorization') || req.headers.get('authorization');
    if (!authHeader) {
      return new Response(
        JSON.stringify({ ok: false, error: 'Unauthorized: Missing Authorization header.' }),
        {
          headers: { ...corsHeaders, 'Content-Type': 'application/json' },
          status: 401,
        },
      );
    }

    const supabaseUrl = getEnv('SUPABASE_URL') || '';
    const supabaseAnonKey = getEnv('SUPABASE_ANON_KEY') || '';
    const supabase = createSupabaseClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: authHeader } },
    });

    const {
      data: { user },
      error: userError,
    } = await supabase.auth.getUser();

    if (userError || !user) {
      return new Response(
        JSON.stringify({ ok: false, error: 'Unauthorized: Invalid or expired session.' }),
        {
          headers: { ...corsHeaders, 'Content-Type': 'application/json' },
          status: 401,
        },
      );
    }

    // 2. Enforce Rate Limiting per authenticated user.
    // Primary: PostgreSQL-backed atomic quota shared across all Edge isolates
    // and cold starts (Migration 088). Falls back to in-memory limiter if RPC
    // is unavailable (e.g. unit test mocks).
    let rateLimited = false;
    let retryAfterSeconds = 60;
    let usedDbRateLimit = false;

    if (typeof (supabase as { rpc?: unknown }).rpc === 'function') {
      try {
        const { data: rlData, error: rlError } = await supabase.rpc(
          'check_and_increment_edge_rate_limit',
          {
            p_endpoint: 'places-search',
            p_max_requests: MAX_REQUESTS_PER_MINUTE,
            p_window_seconds: RATE_LIMIT_WINDOW_SECONDS,
          },
        );
        if (!rlError && rlData && typeof rlData === 'object' && 'allowed' in rlData) {
          usedDbRateLimit = true;
          const allowed = Boolean((rlData as Record<string, unknown>).allowed);
          if (!allowed) {
            rateLimited = true;
            const rawRetry = Number((rlData as Record<string, unknown>).retry_after_seconds);
            retryAfterSeconds = Number.isFinite(rawRetry) && rawRetry > 0 ? Math.ceil(rawRetry) : 60;
          }
        }
      } catch {
        // Fall through to in-memory fallback so transient RPC issues do not cause 500s.
      }
    }

    if (!usedDbRateLimit) {
      const now = nowFn();
      const entry = rateLimits.get(user.id);
      if (entry && now < entry.resetAt) {
        if (entry.count >= MAX_REQUESTS_PER_MINUTE) {
          rateLimited = true;
          retryAfterSeconds = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
        } else {
          entry.count++;
        }
      } else {
        rateLimits.set(user.id, {
          count: 1,
          resetAt: now + RATE_LIMIT_WINDOW_SECONDS * 1000,
        });
      }
    }

    if (rateLimited) {
      return new Response(
        JSON.stringify({
          ok: false,
          error: 'Rate limit exceeded. Please wait a moment before searching again.',
        }),
        {
          headers: {
            ...corsHeaders,
            'Content-Type': 'application/json',
            'Retry-After': String(retryAfterSeconds),
          },
          status: 429,
        },
      );
    }

    // 3. Verify Server-side Google API Key Secret
    const apiKey =
      getEnv('GOOGLE_MAPS_API_KEY') ||
      getEnv('GOOGLE_PLACES_API_KEY');

    const googleKeyConfigured = Boolean(apiKey && apiKey.trim().length > 0);

    if (!googleKeyConfigured) {
      console.error('[PlacesSearch] GOOGLE_MAPS_API_KEY missing from Supabase Edge Function secrets');
      return new Response(
        JSON.stringify({
          ok: false,
          googleKeyConfigured: false,
          status: 'MISSING_SECRET',
          error: 'Location search is not configured.',
          predictions: [],
          message: 'Location search is temporarily unavailable. You can enter the address manually.',
        }),
        {
          headers: { ...corsHeaders, 'Content-Type': 'application/json' },
          status: 200,
        },
      );
    }

    const cleanApiKey = apiKey!.trim();
    const body = await req.json();
    const action = body.action || 'autocomplete';

    if (action === 'autocomplete') {
      const rawInput = body.query || body.input || '';
      const input = String(rawInput).trim();
      const countryCode = body.countryCode;
      const sessionToken = body.sessionToken;
      const types = body.types;

      if (input.length < 2) {
        return new Response(
          JSON.stringify({
            ok: true,
            status: 'ZERO_RESULTS',
            predictions: [],
            googleKeyConfigured: true,
          }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 200,
          },
        );
      }

      if (input.length > 100) {
        return new Response(
          JSON.stringify({
            ok: false,
            error: 'Query exceeds maximum allowed length of 100 characters.',
          }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 400,
          },
        );
      }

      // 4A. Preferred: Places API (New) Autocomplete (timeout covers headers + body)
      try {
        const newApiBody: Record<string, unknown> = { input };
        if (countryCode && String(countryCode).trim().length > 0) {
          newApiBody.includedRegionCodes = [String(countryCode).trim().toLowerCase()];
        }
        if (sessionToken && String(sessionToken).trim().length > 0) {
          newApiBody.sessionToken = String(sessionToken).trim();
        }
        if (types === 'address') {
          newApiBody.includedPrimaryTypes = ['street_address', 'premise', 'route', 'subpremise'];
        }

        const { res: newRes, data: newJson } = await fetchJsonWithTimeout(
          fetchImpl,
          'https://places.googleapis.com/v1/places:autocomplete',
          {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': cleanApiKey,
            },
            body: JSON.stringify(newApiBody),
          },
          getRemainingDeadlineMs(requestDeadlineAt, nowFn),
        );

        if (newRes.ok) {
          const suggestions: any[] = newJson.suggestions || [];
          const predictions = suggestions.slice(0, 5).map((s: any) => {
            const p = s.placePrediction || {};
            const placeId = p.placeId || (p.place ? p.place.replace('places/', '') : '');
            const mainText = p.structuredFormat?.mainText?.text || p.text?.text || '';
            const secondaryText = p.structuredFormat?.secondaryText?.text || '';
            const description = p.text?.text || mainText;
            return {
              placeId,
              place_id: placeId,
              primaryText: mainText,
              mainText,
              main_text: mainText,
              secondaryText,
              secondary_text: secondaryText,
              description,
            };
          });

          return new Response(
            JSON.stringify({
              ok: true,
              status: predictions.length > 0 ? 'OK' : 'ZERO_RESULTS',
              predictions,
              googleKeyConfigured: true,
              apiType: 'places_new',
            }),
            {
              headers: { ...corsHeaders, 'Content-Type': 'application/json' },
              status: 200,
            },
          );
        }

        const newErrorStatus = newJson.error?.status || `HTTP_${newRes.status}`;
        console.warn(`[PlacesSearch] Places API (New) failed (status=${newErrorStatus}). Attempting Legacy fallback.`);

        let legacyUrl = `https://maps.googleapis.com/maps/api/place/autocomplete/json?input=${encodeURIComponent(
          input,
        )}&key=${cleanApiKey}`;
        if (countryCode) {
          legacyUrl += `&components=country:${encodeURIComponent(String(countryCode).toLowerCase())}`;
        }
        if (sessionToken) {
          legacyUrl += `&sessiontoken=${encodeURIComponent(String(sessionToken))}`;
        }
        if (types) {
          legacyUrl += `&types=${encodeURIComponent(String(types))}`;
        }

        const { data: legacyData } = await fetchJsonWithTimeout(
          fetchImpl,
          legacyUrl,
          undefined,
          getRemainingDeadlineMs(requestDeadlineAt, nowFn),
        );

        if (legacyData.status === 'OK' || legacyData.status === 'ZERO_RESULTS') {
          const limitedPredictions = (legacyData.predictions || []).slice(0, 5);
          return new Response(
            JSON.stringify({
              ok: true,
              status: legacyData.status,
              predictions: limitedPredictions.map((p: any) => ({
                placeId: p.place_id,
                place_id: p.place_id,
                primaryText: p.structured_formatting?.main_text || p.description,
                mainText: p.structured_formatting?.main_text || p.description,
                main_text: p.structured_formatting?.main_text || p.description,
                secondaryText: p.structured_formatting?.secondary_text || '',
                secondary_text: p.structured_formatting?.secondary_text || '',
                description: p.description,
              })),
              googleKeyConfigured: true,
              apiType: 'places_legacy',
            }),
            {
              headers: { ...corsHeaders, 'Content-Type': 'application/json' },
              status: 200,
            },
          );
        }

        const finalGoogleStatus = legacyData.status || newErrorStatus;
        console.error(`[PlacesSearch] action=autocomplete googleStatus=${finalGoogleStatus}`);

        return new Response(
          JSON.stringify({
            ok: false,
            status: finalGoogleStatus,
            error: 'Location search provider returned an error.',
            predictions: [],
            googleKeyConfigured: true,
          }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 200,
          },
        );
      } catch (err: unknown) {
        const isTimeout = err instanceof DOMException && err.name === 'AbortError';
        console.error(`[PlacesSearch] action=autocomplete ${isTimeout ? 'timeout' : 'exception'}`);
        return new Response(
          JSON.stringify({
            ok: false,
            status: isTimeout ? 'TIMEOUT' : 'NETWORK_ERROR',
            error: isTimeout
              ? 'Location search request timed out.'
              : 'Error communicating with Google Places API.',
            predictions: [],
            googleKeyConfigured: true,
          }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 200,
          },
        );
      }
    } else if (action === 'details') {
      const rawPlaceId = body.placeId || body.place_id;
      const placeId = rawPlaceId ? String(rawPlaceId).trim() : '';
      const sessionToken = body.sessionToken;

      if (!placeId) {
        return new Response(
          JSON.stringify({ ok: false, error: 'Missing placeId parameter.' }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 400,
          },
        );
      }

      try {
        let newDetailsUrl = `https://places.googleapis.com/v1/places/${encodeURIComponent(placeId)}`;
        if (sessionToken && String(sessionToken).trim().length > 0) {
          newDetailsUrl += `?sessionToken=${encodeURIComponent(String(sessionToken).trim())}`;
        }

        const { res: newRes, data: newJson } = await fetchJsonWithTimeout(
          fetchImpl,
          newDetailsUrl,
          {
            method: 'GET',
            headers: {
              'Content-Type': 'application/json',
              'X-Goog-Api-Key': cleanApiKey,
              'X-Goog-FieldMask':
                'id,displayName,formattedAddress,addressComponents,location,utcOffsetMinutes',
            },
          },
          getRemainingDeadlineMs(requestDeadlineAt, nowFn),
        );

        if (newRes.ok && newJson.id) {
          const components: any[] = newJson.addressComponents || [];
          const getComponent = (type: string, useShort = false) => {
            const item = components.find((c: any) => c.types?.includes(type));
            return item ? (useShort ? item.shortText : item.longText) : '';
          };

          const streetNumber = getComponent('street_number');
          const route = getComponent('route');
          const streetAddress = [streetNumber, route].filter(Boolean).join(' ');
          const city =
            getComponent('locality') ||
            getComponent('sublocality') ||
            getComponent('postal_town') ||
            getComponent('administrative_area_level_2');
          const state = getComponent('administrative_area_level_1');
          const postalCode = getComponent('postal_code');
          const countryCode = getComponent('country', true);
          const countryName = getComponent('country', false);

          const lat = newJson.location?.latitude;
          const lng = newJson.location?.longitude;

          let timezone: string | null = null;
          if (newJson.utcOffsetMinutes != null) {
            const hours = newJson.utcOffsetMinutes / 60;
            const sign = hours >= 0 ? '+' : '';
            timezone = `UTC${sign}${hours}`;
          }

          return new Response(
            JSON.stringify({
              ok: true,
              placeId: newJson.id,
              place_id: newJson.id,
              displayName: newJson.displayName?.text || newJson.formattedAddress || '',
              name: newJson.displayName?.text || newJson.formattedAddress || '',
              formattedAddress: newJson.formattedAddress || '',
              formatted_address: newJson.formattedAddress || '',
              streetAddress,
              street_address: streetAddress,
              city,
              state,
              postalCode,
              postal_code: postalCode,
              countryCode,
              country_code: countryCode,
              countryName,
              country_name: countryName,
              latitude: lat,
              longitude: lng,
              timezone,
              apiType: 'places_new',
            }),
            {
              headers: { ...corsHeaders, 'Content-Type': 'application/json' },
              status: 200,
            },
          );
        }

        const newErrorStatus = newJson.error?.status || `HTTP_${newRes.status}`;
        console.warn(`[PlacesSearch] Places API (New) details failed (status=${newErrorStatus}). Attempting Legacy fallback.`);

        let legacyUrl = `https://maps.googleapis.com/maps/api/place/details/json?place_id=${encodeURIComponent(
          placeId,
        )}&fields=place_id,name,formatted_address,address_components,geometry/location,utc_offset_minutes&key=${cleanApiKey}`;
        if (sessionToken) {
          legacyUrl += `&sessiontoken=${encodeURIComponent(String(sessionToken))}`;
        }

        const { data: legacyData } = await fetchJsonWithTimeout(
          fetchImpl,
          legacyUrl,
          undefined,
          getRemainingDeadlineMs(requestDeadlineAt, nowFn),
        );

        if (legacyData.status === 'OK' && legacyData.result) {
          const res = legacyData.result;
          const components: any[] = res.address_components || [];
          const getComponent = (type: string, useShort = false) => {
            const item = components.find((c: any) => c.types?.includes(type));
            return item ? (useShort ? item.short_name : item.long_name) : '';
          };

          const streetNumber = getComponent('street_number');
          const route = getComponent('route');
          const streetAddress = [streetNumber, route].filter(Boolean).join(' ');
          const city =
            getComponent('locality') ||
            getComponent('sublocality') ||
            getComponent('postal_town') ||
            getComponent('administrative_area_level_2');
          const state = getComponent('administrative_area_level_1');
          const postalCode = getComponent('postal_code');
          const countryCode = getComponent('country', true);
          const countryName = getComponent('country', false);

          const lat = res.geometry?.location?.lat;
          const lng = res.geometry?.location?.lng;

          let timezone: string | null = null;
          if (res.utc_offset_minutes != null) {
            const hours = res.utc_offset_minutes / 60;
            const sign = hours >= 0 ? '+' : '';
            timezone = `UTC${sign}${hours}`;
          }

          return new Response(
            JSON.stringify({
              ok: true,
              placeId: res.place_id,
              place_id: res.place_id,
              displayName: res.name || '',
              name: res.name || '',
              formattedAddress: res.formatted_address || '',
              formatted_address: res.formatted_address || '',
              streetAddress,
              street_address: streetAddress,
              city,
              state,
              postalCode,
              postal_code: postalCode,
              countryCode,
              country_code: countryCode,
              countryName,
              country_name: countryName,
              latitude: lat,
              longitude: lng,
              timezone,
              apiType: 'places_legacy',
            }),
            {
              headers: { ...corsHeaders, 'Content-Type': 'application/json' },
              status: 200,
            },
          );
        }

        const finalStatus = legacyData.status || newErrorStatus;
        console.error(`[PlacesSearch] action=details googleStatus=${finalStatus}`);

        return new Response(
          JSON.stringify({
            ok: false,
            status: finalStatus,
            error: 'Location details provider returned an error.',
            googleKeyConfigured: true,
          }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 200,
          },
        );
      } catch (err: unknown) {
        const isTimeout = err instanceof DOMException && err.name === 'AbortError';
        console.error(`[PlacesSearch] action=details ${isTimeout ? 'timeout' : 'exception'}`);
        return new Response(
          JSON.stringify({
            ok: false,
            status: isTimeout ? 'TIMEOUT' : 'NETWORK_ERROR',
            error: isTimeout
              ? 'Location details request timed out.'
              : 'Error communicating with Google Place Details API.',
            googleKeyConfigured: true,
          }),
          {
            headers: { ...corsHeaders, 'Content-Type': 'application/json' },
            status: 200,
          },
        );
      }
    } else {
      return new Response(
        JSON.stringify({ ok: false, error: 'Unsupported action.' }),
        {
          headers: { ...corsHeaders, 'Content-Type': 'application/json' },
          status: 400,
        },
      );
    }
  } catch (_err: unknown) {
    console.error('[PlacesSearch] Unhandled server error');
    return new Response(
      JSON.stringify({ ok: false, error: 'Location search request failed.' }),
      {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
        status: 500,
      },
    );
  }
}

if (import.meta.main) {
  setInterval(() => {
    const now = Date.now();
    for (const [userId, entry] of rateLimits.entries()) {
      if (now > entry.resetAt) {
        rateLimits.delete(userId);
      }
    }
  }, 60_000);
  serve((req) => handlePlacesSearchRequest(req));
}
