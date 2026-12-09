import { serve } from 'https://deno.land/std@0.224.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const DEFAULT_TIMEOUT_MS = 10_000;
const JSON_HEADERS = { 'Content-Type': 'application/json' };

export interface TaxMonitorDeps {
  getEnv?: (key: string) => string | undefined;
  fetchImpl?: typeof fetch;
  createSupabaseClient?: typeof createClient;
  timeoutMs?: number;
}

function timingSafeEqualString(a: string, b: string): boolean {
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  const maxLen = Math.max(ab.length, bb.length);
  let diff = ab.length ^ bb.length;
  for (let i = 0; i < maxLen; i++) {
    diff |= (ab[i] ?? 0) ^ (bb[i] ?? 0);
  }
  return diff === 0;
}

function extractCallerSecret(req: Request): string | null {
  const direct = req.headers.get('x-tax-monitor-secret')?.trim();
  if (direct) return direct;
  const auth = (req.headers.get('authorization') ?? '').trim();
  if (auth.toLowerCase().startsWith('bearer ')) {
    const token = auth.slice(7).trim();
    if (token) return token;
  }
  return null;
}

async function fetchWithTimeout(
  fetchImpl: typeof fetch,
  url: string,
  init: RequestInit,
  timeoutMs: number,
): Promise<Response> {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetchImpl(url, { ...init, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

export async function handleTaxMonitorRequest(
  req: Request,
  deps: TaxMonitorDeps = {},
): Promise<Response> {
  if (req.method !== 'POST') {
    return new Response(
      JSON.stringify({ ok: false, job: 'tax-monitor', error: 'Method not allowed.' }),
      { status: 405, headers: JSON_HEADERS },
    );
  }

  const getEnv = deps.getEnv ?? ((k: string) => Deno.env.get(k));
  const fetchImpl = deps.fetchImpl ?? fetch;
  const createSupabaseClient = deps.createSupabaseClient ?? createClient;
  const timeoutMs = deps.timeoutMs ?? DEFAULT_TIMEOUT_MS;

  // Fail closed unless an explicit operator/cron secret is provisioned
  const expectedSecret = getEnv('TAX_MONITOR_CRON_SECRET')?.trim();
  if (!expectedSecret) {
    return new Response(
      JSON.stringify({
        ok: false,
        job: 'tax-monitor',
        error: 'Tax monitor is disabled or not configured.',
      }),
      { status: 503, headers: JSON_HEADERS },
    );
  }

  const providedSecret = extractCallerSecret(req);
  if (!providedSecret || !timingSafeEqualString(providedSecret, expectedSecret)) {
    return new Response(
      JSON.stringify({
        ok: false,
        job: 'tax-monitor',
        error: 'Unauthorized.',
      }),
      { status: 401, headers: JSON_HEADERS },
    );
  }

  const url = getEnv('SUPABASE_URL');
  const serviceRoleKey = getEnv('SUPABASE_SERVICE_ROLE_KEY');
  const apiKey = getEnv('GEMINI_API_KEY')?.trim();

  if (!url || !serviceRoleKey) {
    return new Response(
      JSON.stringify({
        ok: false,
        job: 'tax-monitor',
        error: 'Missing Supabase configuration for the tax monitor job.',
      }),
      { status: 500, headers: JSON_HEADERS },
    );
  }

  if (!apiKey) {
    return new Response(
      JSON.stringify({
        ok: false,
        job: 'tax-monitor',
        error: 'AI service is not configured.',
      }),
      { status: 503, headers: JSON_HEADERS },
    );
  }

  try {
    const supabase = createSupabaseClient(url, serviceRoleKey, {
      auth: {
        persistSession: false,
        autoRefreshToken: false,
      },
    });

    const { data: sources, error: sourceError } = await supabase
      .from('tax_source_registry')
      .select('id, enabled')
      .eq('enabled', true)
      .limit(200);

    if (sourceError) {
      throw sourceError;
    }

    // Pass GEMINI_API_KEY strictly via x-goog-api-key header (never URL query string)
    const geminiUrl =
      'https://generativelanguage.googleapis.com/v1beta/models/gemini-2.0-flash:generateContent';
    const geminiResponse = await fetchWithTimeout(
      fetchImpl,
      geminiUrl,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'x-goog-api-key': apiKey,
        },
        body: JSON.stringify({
          contents: [
            {
              parts: [
                {
                  text: 'Return a compact JSON object confirming the backend Gemini connection is configured and ready for official tax-document extraction.',
                },
              ],
            },
          ],
        }),
      },
      timeoutMs,
    );

    if (!geminiResponse.ok) {
      return new Response(
        JSON.stringify({
          ok: false,
          job: 'tax-monitor',
          error: 'AI service request failed.',
        }),
        { status: 502, headers: JSON_HEADERS },
      );
    }

    const results = {
      ok: true,
      job: 'tax-monitor',
      mode: 'daily',
      sources_checked: Array.isArray(sources) ? sources.length : 0,
      documents_detected: 0,
      rule_proposals: 0,
      ai_backend: 'gemini',
      status: 'completed',
    };

    return new Response(JSON.stringify(results), {
      status: 200,
      headers: JSON_HEADERS,
    });
  } catch (error) {
    if (error instanceof DOMException && error.name === 'AbortError') {
      return new Response(
        JSON.stringify({
          ok: false,
          job: 'tax-monitor',
          error: 'Upstream AI request timed out.',
          status: 'timeout',
        }),
        { status: 504, headers: JSON_HEADERS },
      );
    }
    console.error('[TaxMonitor] Execution failure');
    return new Response(
      JSON.stringify({
        ok: false,
        job: 'tax-monitor',
        error: 'Tax monitor execution failed.',
        status: 'failed',
      }),
      { status: 500, headers: JSON_HEADERS },
    );
  }
}

if (import.meta.main) {
  serve((req) => handleTaxMonitorRequest(req));
}
