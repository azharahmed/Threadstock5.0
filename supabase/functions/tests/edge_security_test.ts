import { assertEquals } from 'https://deno.land/std@0.224.0/assert/mod.ts';
import { handleTaxMonitorRequest } from '../tax-monitor/index.ts';
import {
  DEFAULT_REQUEST_DEADLINE_MS,
  handlePlacesSearchRequest,
  resetRateLimitsForTesting,
} from '../places-search/index.ts';

function makeEnv(map: Record<string, string | undefined>) {
  return (key: string) => map[key];
}

/**
 * Returns a Response whose HTTP 200 headers arrive immediately, but whose
 * ReadableStream body stalls indefinitely until cancelled/aborted — proving
 * timeout enforcement remains active through response-body consumption.
 */
function makeStalledBodyResponse(signal?: AbortSignal | null): Response {
  const stream = new ReadableStream<Uint8Array>({
    start(controller) {
      signal?.addEventListener('abort', () => {
        try {
          controller.error(new DOMException('Aborted', 'AbortError'));
        } catch {
          // already closed/errored
        }
      });
    },
  });
  return new Response(stream, {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
}

function makeAuthedPlacesDeps(fetchImpl: typeof fetch, timeoutMs = 40) {
  return {
    timeoutMs,
    getEnv: makeEnv({
      SUPABASE_URL: 'http://127.0.0.1:55321',
      SUPABASE_ANON_KEY: 'anon-placeholder',
      GOOGLE_MAPS_API_KEY: 'gmaps-key-test',
    }),
    createSupabaseClient: (() => ({
      auth: { getUser: async () => ({ data: { user: { id: 'user-places-test' } }, error: null }) },
    })) as any,
    fetchImpl,
  };
}

// ============================================================================
// U1: tax-monitor fail-closed authentication, header API key, timeout, redaction
// ============================================================================
Deno.test('U1 tax-monitor: rejects non-POST with 405', async () => {
  const res = await handleTaxMonitorRequest(new Request('http://local/tax-monitor', { method: 'GET' }), {
    getEnv: makeEnv({ TAX_MONITOR_CRON_SECRET: 'super-secret' }),
  });
  assertEquals(res.status, 405);
});

Deno.test('U1 tax-monitor: fails closed (503) when TAX_MONITOR_CRON_SECRET is unset', async () => {
  let dbTouched = false;
  const res = await handleTaxMonitorRequest(
    new Request('http://local/tax-monitor', { method: 'POST' }),
    {
      getEnv: makeEnv({
        SUPABASE_URL: 'http://127.0.0.1:55321',
        SUPABASE_SERVICE_ROLE_KEY: 'svc-key',
        GEMINI_API_KEY: 'gem-key',
      }),
      createSupabaseClient: (() => {
        dbTouched = true;
        throw new Error('must not touch DB');
      }) as any,
    },
  );
  assertEquals(res.status, 503);
  assertEquals(dbTouched, false);
});

Deno.test('U1 tax-monitor: rejects missing or wrong secret (401) before touching service_role or Gemini', async () => {
  let dbTouched = false;
  let fetchTouched = false;
  const deps = {
    getEnv: makeEnv({
      TAX_MONITOR_CRON_SECRET: 'expected-cron-secret-123',
      SUPABASE_URL: 'http://127.0.0.1:55321',
      SUPABASE_SERVICE_ROLE_KEY: 'svc-key',
      GEMINI_API_KEY: 'gem-key',
    }),
    createSupabaseClient: (() => {
      dbTouched = true;
      throw new Error('must not touch DB');
    }) as any,
    fetchImpl: (async () => {
      fetchTouched = true;
      return new Response('{}');
    }) as typeof fetch,
  };

  const r1 = await handleTaxMonitorRequest(new Request('http://local/tax-monitor', { method: 'POST' }), deps);
  assertEquals(r1.status, 401);

  const r2 = await handleTaxMonitorRequest(
    new Request('http://local/tax-monitor', {
      method: 'POST',
      headers: { 'x-tax-monitor-secret': 'wrong-secret' },
    }),
    deps,
  );
  assertEquals(r2.status, 401);
  assertEquals(dbTouched, false);
  assertEquals(fetchTouched, false);
});

Deno.test('U1 tax-monitor: valid secret passes GEMINI_API_KEY via x-goog-api-key header (never URL query)', async () => {
  let capturedUrl = '';
  let capturedApiKeyHeader: string | null = null;
  const res = await handleTaxMonitorRequest(
    new Request('http://local/tax-monitor', {
      method: 'POST',
      headers: { 'x-tax-monitor-secret': 'expected-cron-secret-123' },
    }),
    {
      getEnv: makeEnv({
        TAX_MONITOR_CRON_SECRET: 'expected-cron-secret-123',
        SUPABASE_URL: 'http://127.0.0.1:55321',
        SUPABASE_SERVICE_ROLE_KEY: 'svc-key',
        GEMINI_API_KEY: 'secret-gemini-key-xyz',
      }),
      createSupabaseClient: (() => ({
        from: () => ({
          select: () => ({
            eq: () => ({
              limit: async () => ({ data: [{ id: 'src-1', enabled: true }], error: null }),
            }),
          }),
        }),
      })) as any,
      fetchImpl: (async (input: string | URL | Request, init?: RequestInit) => {
        capturedUrl = String(input);
        const h = new Headers(init?.headers);
        capturedApiKeyHeader = h.get('x-goog-api-key');
        return new Response(JSON.stringify({ ok: true }), { status: 200 });
      }) as typeof fetch,
    },
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, true);
  assertEquals(body.sources_checked, 1);
  assertEquals(capturedUrl.includes('key='), false);
  assertEquals(capturedUrl.includes('secret-gemini-key-xyz'), false);
  assertEquals(capturedApiKeyHeader, 'secret-gemini-key-xyz');
});

Deno.test('U1 tax-monitor: aborts hung Gemini request with 504 timeout', async () => {
  const res = await handleTaxMonitorRequest(
    new Request('http://local/tax-monitor', {
      method: 'POST',
      headers: { Authorization: 'Bearer expected-cron-secret-123' },
    }),
    {
      timeoutMs: 30,
      getEnv: makeEnv({
        TAX_MONITOR_CRON_SECRET: 'expected-cron-secret-123',
        SUPABASE_URL: 'http://127.0.0.1:55321',
        SUPABASE_SERVICE_ROLE_KEY: 'svc-key',
        GEMINI_API_KEY: 'secret-gemini-key-xyz',
      }),
      createSupabaseClient: (() => ({
        from: () => ({
          select: () => ({
            eq: () => ({
              limit: async () => ({ data: [], error: null }),
            }),
          }),
        }),
      })) as any,
      fetchImpl: ((_url: string | URL | Request, init?: RequestInit) =>
        new Promise((_resolve, reject) => {
          init?.signal?.addEventListener('abort', () => {
            reject(new DOMException('Aborted', 'AbortError'));
          });
        })) as typeof fetch,
    },
  );
  assertEquals(res.status, 504);
  const body = await res.json();
  assertEquals(body.status, 'timeout');
});

// ============================================================================
// H3: places-search CORS, auth, controls, AND headers-prompt/body-stalled timeouts
// ============================================================================
Deno.test('H3 places-search: rejects unallowlisted browser Origin (403) and omits wildcard *', async () => {
  resetRateLimitsForTesting();
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Origin: 'https://evil.example' },
    }),
    { getEnv: makeEnv({ PLACES_ALLOWED_ORIGINS: 'https://app.threadstock.example' }) },
  );
  assertEquals(res.status, 403);
  assertEquals(res.headers.get('Access-Control-Allow-Origin'), null);
});

Deno.test('H3 places-search: desktop client requires auth (401) and preserves autocomplete & details contracts', async () => {
  resetRateLimitsForTesting();
  const unauth = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      body: JSON.stringify({ action: 'autocomplete', query: 'London' }),
    }),
    { getEnv: makeEnv({}) },
  );
  assertEquals(unauth.status, 401);

  const okAuto = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'London', countryCode: 'GB' }),
    }),
    makeAuthedPlacesDeps(async (_url, init) => {
      const h = new Headers(init?.headers);
      assertEquals(h.get('X-Goog-Api-Key'), 'gmaps-key-test');
      return new Response(
        JSON.stringify({
          suggestions: [
            {
              placePrediction: {
                placeId: 'ChIJdd4hrwug2EcRmSrV3Vo6llI',
                text: { text: 'London, UK' },
                structuredFormat: { mainText: { text: 'London' }, secondaryText: { text: 'UK' } },
              },
            },
          ],
        }),
        { status: 200 },
      );
    }, 2000),
  );
  assertEquals(okAuto.status, 200);
  const autoBody = await okAuto.json();
  assertEquals(autoBody.ok, true);
  assertEquals(autoBody.apiType, 'places_new');
  assertEquals(autoBody.predictions[0].placeId, 'ChIJdd4hrwug2EcRmSrV3Vo6llI');

  const okDetails = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'details', placeId: 'ChIJdd4hrwug2EcRmSrV3Vo6llI' }),
    }),
    makeAuthedPlacesDeps(async () =>
      new Response(
        JSON.stringify({
          id: 'ChIJdd4hrwug2EcRmSrV3Vo6llI',
          displayName: { text: 'London' },
          formattedAddress: 'London, UK',
          addressComponents: [{ types: ['locality'], longText: 'London', shortText: 'London' }],
          location: { latitude: 51.5072, longitude: -0.1276 },
          utcOffsetMinutes: 0,
        }),
        { status: 200 },
      ), 2000),
  );
  assertEquals(okDetails.status, 200);
  const detBody = await okDetails.json();
  assertEquals(detBody.ok, true);
  assertEquals(detBody.city, 'London');
  assertEquals(detBody.apiType, 'places_new');
});

Deno.test('H3 places-search (New Autocomplete): timeout stays active when headers arrive promptly but body stalls', async () => {
  resetRateLimitsForTesting();
  let signalAborted = false;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'Oxford Street' }),
    }),
    makeAuthedPlacesDeps(async (_url, init) => {
      init?.signal?.addEventListener('abort', () => {
        signalAborted = true;
      });
      return makeStalledBodyResponse(init?.signal);
    }, 40),
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.predictions, []);
  assertEquals(body.googleKeyConfigured, true);
  assertEquals(signalAborted, true);
});

Deno.test('H3 places-search (Legacy Autocomplete fallback): timeout stays active when headers arrive promptly but body stalls', async () => {
  resetRateLimitsForTesting();
  let callCount = 0;
  let legacySignalAborted = false;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'Baker Street' }),
    }),
    makeAuthedPlacesDeps(async (url, init) => {
      callCount++;
      if (String(url).includes('places.googleapis.com')) {
        return new Response(JSON.stringify({ error: { status: 'PERMISSION_DENIED' } }), { status: 403 });
      }
      init?.signal?.addEventListener('abort', () => {
        legacySignalAborted = true;
      });
      return makeStalledBodyResponse(init?.signal);
    }, 40),
  );
  assertEquals(callCount, 2);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.predictions, []);
  assertEquals(body.googleKeyConfigured, true);
  assertEquals(legacySignalAborted, true);
});

Deno.test('H3 places-search (New Details): timeout stays active when headers arrive promptly but body stalls', async () => {
  resetRateLimitsForTesting();
  let signalAborted = false;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'details', placeId: 'ChIJ_stalled_new' }),
    }),
    makeAuthedPlacesDeps(async (_url, init) => {
      init?.signal?.addEventListener('abort', () => {
        signalAborted = true;
      });
      return makeStalledBodyResponse(init?.signal);
    }, 40),
  );
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.googleKeyConfigured, true);
  assertEquals(signalAborted, true);
});

Deno.test('H3 places-search (Legacy Details fallback): timeout stays active when headers arrive promptly but body stalls', async () => {
  resetRateLimitsForTesting();
  let callCount = 0;
  let legacySignalAborted = false;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'details', placeId: 'ChIJ_stalled_legacy' }),
    }),
    makeAuthedPlacesDeps(async (url, init) => {
      callCount++;
      if (String(url).includes('places.googleapis.com')) {
        return new Response(JSON.stringify({ error: { status: 'PERMISSION_DENIED' } }), { status: 403 });
      }
      init?.signal?.addEventListener('abort', () => {
        legacySignalAborted = true;
      });
      return makeStalledBodyResponse(init?.signal);
    }, 40),
  );
  assertEquals(callCount, 2);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.googleKeyConfigured, true);
  assertEquals(legacySignalAborted, true);
});

Deno.test('H3 places-search: enforces >100-char rejection (400) and redacts unhandled errors (500)', async () => {
  resetRateLimitsForTesting();
  const baseDeps = makeAuthedPlacesDeps(async () => new Response('{}'), 2000);

  const tooLong = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'a'.repeat(101) }),
    }),
    baseDeps,
  );
  assertEquals(tooLong.status, 400);

  const badJson = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: 'not-valid-json{',
    }),
    baseDeps,
  );
  assertEquals(badJson.status, 500);
  const badBody = await badJson.json();
  assertEquals(badBody.error, 'Location search request failed.');
});

// ============================================================================
// AC7: Overall request deadline compatibility with Flutter 8s client timeout
// ============================================================================
Deno.test('AC7 places-search: default overall request deadline fits inside Flutter 8s client timeout with RTT headroom', () => {
  const FLUTTER_CLIENT_TIMEOUT_MS = 8_000;
  assertEquals(DEFAULT_REQUEST_DEADLINE_MS < FLUTTER_CLIENT_TIMEOUT_MS, true);
  assertEquals(DEFAULT_REQUEST_DEADLINE_MS, 6_500);
});

Deno.test('AC7 places-search (Autocomplete): New + Legacy fallback share one overall request deadline', async () => {
  resetRateLimitsForTesting();
  let callCount = 0;
  let legacySignalAborted = false;
  const startedAt = Date.now();
  const overallBudgetMs = 80;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'Regent Street' }),
    }),
    makeAuthedPlacesDeps(async (url, init) => {
      callCount++;
      if (String(url).includes('places.googleapis.com')) {
        // Consume 50ms of the 80ms overall budget before failing to legacy fallback
        await new Promise((r) => setTimeout(r, 50));
        return new Response(JSON.stringify({ error: { status: 'PERMISSION_DENIED' } }), { status: 403 });
      }
      init?.signal?.addEventListener('abort', () => {
        legacySignalAborted = true;
      });
      return makeStalledBodyResponse(init?.signal);
    }, overallBudgetMs),
  );
  const elapsedMs = Date.now() - startedAt;
  assertEquals(callCount, 2);
  assertEquals(legacySignalAborted, true);
  // Must abort inside the shared overall deadline, well below 2x per-call timeout (160ms)
  assertEquals(elapsedMs < 145, true);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.predictions, []);
  assertEquals(body.googleKeyConfigured, true);
});

Deno.test('AC7 places-search (Autocomplete): skips Legacy fallback when overall deadline already exhausted', async () => {
  resetRateLimitsForTesting();
  let callCount = 0;
  let fakeNow = 1_000;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'Fleet Street' }),
    }),
    {
      ...makeAuthedPlacesDeps(async () => {
        callCount++;
        // Advance clock past the 60ms overall deadline while New Places responds with 403
        fakeNow += 65;
        return new Response(JSON.stringify({ error: { status: 'PERMISSION_DENIED' } }), { status: 403 });
      }, 60),
      now: () => fakeNow,
    },
  );
  assertEquals(callCount, 1);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.predictions, []);
});

Deno.test('AC7 places-search (Details): New + Legacy fallback share one overall request deadline', async () => {
  resetRateLimitsForTesting();
  let callCount = 0;
  let legacySignalAborted = false;
  const startedAt = Date.now();
  const overallBudgetMs = 80;
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'details', placeId: 'ChIJ_ac7_details' }),
    }),
    makeAuthedPlacesDeps(async (url, init) => {
      callCount++;
      if (String(url).includes('places.googleapis.com')) {
        await new Promise((r) => setTimeout(r, 50));
        return new Response(JSON.stringify({ error: { status: 'PERMISSION_DENIED' } }), { status: 403 });
      }
      init?.signal?.addEventListener('abort', () => {
        legacySignalAborted = true;
      });
      return makeStalledBodyResponse(init?.signal);
    }, overallBudgetMs),
  );
  const elapsedMs = Date.now() - startedAt;
  assertEquals(callCount, 2);
  assertEquals(legacySignalAborted, true);
  assertEquals(elapsedMs < 145, true);
  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, false);
  assertEquals(body.status, 'TIMEOUT');
  assertEquals(body.googleKeyConfigured, true);
});

// ============================================================================
// Migration 088: PostgreSQL-backed Edge Function rate limiting (SEC-6)
// ============================================================================
Deno.test('SEC-6 places-search: enforces PostgreSQL check_and_increment_edge_rate_limit 429 with Retry-After', async () => {
  resetRateLimitsForTesting();
  let rpcName = '';
  let rpcArgs: Record<string, unknown> = {};
  let googleCalled = false;

  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'Oxford Street' }),
    }),
    {
      getEnv: makeEnv({
        SUPABASE_URL: 'http://127.0.0.1:55321',
        SUPABASE_ANON_KEY: 'anon-placeholder',
        GOOGLE_MAPS_API_KEY: 'gmaps-key-test',
      }),
      createSupabaseClient: (() => ({
        auth: { getUser: async () => ({ data: { user: { id: 'user-rate-limited' } }, error: null }) },
        rpc: async (fn: string, params: Record<string, unknown>) => {
          rpcName = fn;
          rpcArgs = params;
          return {
            data: { allowed: false, count: 61, limit: 60, remaining: 0, retry_after_seconds: 42 },
            error: null,
          };
        },
      })) as any,
      fetchImpl: (async () => {
        googleCalled = true;
        return new Response('{}', { status: 200 });
      }) as typeof fetch,
    },
  );

  assertEquals(rpcName, 'check_and_increment_edge_rate_limit');
  assertEquals(rpcArgs.p_endpoint, 'places-search');
  assertEquals(res.status, 429);
  assertEquals(res.headers.get('Retry-After'), '42');
  assertEquals(googleCalled, false);
});

Deno.test('SEC-6 places-search: falls back gracefully to in-memory limiter when rate-limit RPC fails', async () => {
  resetRateLimitsForTesting();
  const res = await handlePlacesSearchRequest(
    new Request('http://local/places-search', {
      method: 'POST',
      headers: { Authorization: 'Bearer valid-jwt', 'Content-Type': 'application/json' },
      body: JSON.stringify({ action: 'autocomplete', query: 'London' }),
    }),
    {
      getEnv: makeEnv({
        SUPABASE_URL: 'http://127.0.0.1:55321',
        SUPABASE_ANON_KEY: 'anon-placeholder',
        GOOGLE_MAPS_API_KEY: 'gmaps-key-test',
      }),
      createSupabaseClient: (() => ({
        auth: { getUser: async () => ({ data: { user: { id: 'user-rpc-fallback' } }, error: null }) },
        rpc: async () => {
          throw new Error('transient rpc error');
        },
      })) as any,
      fetchImpl: (async () =>
        new Response(JSON.stringify({ suggestions: [] }), { status: 200 })) as typeof fetch,
    },
  );

  assertEquals(res.status, 200);
  const body = await res.json();
  assertEquals(body.ok, true);
  assertEquals(body.status, 'ZERO_RESULTS');
});
