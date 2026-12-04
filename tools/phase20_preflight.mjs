import {readFile, writeFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {resolve} from 'node:path';

// Protected configured project: never infer that the existing app endpoint
// is staging. This denylist cannot be removed through local config.
export const protectedHosts = Object.freeze(['fcwiqwrwftgssifrkibk.supabase.co']);
export function projectIdentity(raw) {
  if (typeof raw !== 'string' || !/^https:\/\/[a-z0-9]{20}\.supabase\.co\/?$/.test(raw)) {
    throw new Error('INVALID_PROJECT_URL');
  }
  const url = new URL(raw);
  return {host: url.hostname, origin: url.origin};
}

// Pure, locally testable boundary. It never logs or returns credential values.
export function environmentGate(config, env = process.env) {
  const blocked = reason => ({status: 'BLOCKED', reason});
  if (config?.environment !== 'staging' || config.approved !== true ||
      typeof config.approvalReference !== 'string' || !config.approvalReference.trim()) {
    return blocked('OWNER_APPROVED_STAGING_IDENTITY_REQUIRED');
  }
  let declared, supplied;
  try {
    declared = projectIdentity(config.projectUrl);
    supplied = projectIdentity(env.MYISP_STAGING_URL);
  } catch { return blocked('INVALID_OR_MISSING_STAGING_URL'); }
  if (config.additionalDeniedHosts != null && !Array.isArray(config.additionalDeniedHosts)) return blocked('INVALID_DENYLIST');
  const denied = [...protectedHosts, ...(config.additionalDeniedHosts ?? [])];
  if (denied.includes(supplied.host) || denied.includes(declared.host)) return blocked('PROTECTED_HOST');
  if (declared.origin !== supplied.origin) return blocked('PROJECT_IDENTITY_MISMATCH');
  if (!Array.isArray(config.allowedHosts) || !config.allowedHosts.includes(supplied.host)) {
    return blocked('HOST_NOT_EXPLICITLY_ALLOWED');
  }
  if (!/^sb_publishable_[A-Za-z0-9_-]+$/.test(env.MYISP_STAGING_PUBLISHABLE_KEY ?? '')) {
    return blocked('STAGING_PUBLISHABLE_KEY_REQUIRED');
  }
  return {status: 'ENVIRONMENT_INPUTS_READY', host: supplied.host, origin: supplied.origin};
}

export function sessionGate(origin, env = process.env, now = Date.now()) {
  // Decoding is only an early consistency check, never signature validation.
  try {
    const token = env.MYISP_STAGING_ACCESS_TOKEN;
    if (typeof token !== 'string' || !/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(token)) throw 0;
    const claims = JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString());
    const expected = env.MYISP_STAGING_EXPECTED_USER_ID;
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(expected ?? '') || claims.sub !== expected ||
        claims.iss !== `${origin}/auth/v1` || claims.role !== 'authenticated' ||
        claims.aud !== 'authenticated' || typeof claims.exp !== 'number' ||
        claims.exp * 1000 <= now || (claims.nbf != null && (typeof claims.nbf !== 'number' || claims.nbf * 1000 > now))) throw 0;
    return {status: 'SESSION_INPUTS_READY'};
  } catch { return {status: 'BLOCKED', reason: 'EXISTING_SESSION_IDENTITY_OR_EXPIRY_INVALID'}; }
}

export async function preflight(config, env, {verifySession = false, fetcher = fetch} = {}) {
  const identity = environmentGate(config, env);
  if (identity.status === 'BLOCKED') return identity;
  const session = sessionGate(identity.origin, env);
  if (session.status === 'BLOCKED') return {...session, environment: identity.status};
  if (!verifySession) return {status: 'INPUTS_READY_AUTHENTICATION_UNVERIFIED', hosted: 'NOT_RUN'};
  // Only GoTrue's existing-user GET is permitted by this utility. No login,
  // refresh, SQL, financial RPC, table read, or arbitrary URL is accepted.
  try {
    const response = await fetcher(`${identity.origin}/auth/v1/user`, {
      method: 'GET', redirect: 'error', signal: AbortSignal.timeout(15000),
      headers: {apikey: env.MYISP_STAGING_PUBLISHABLE_KEY,
        Authorization: `Bearer ${env.MYISP_STAGING_ACCESS_TOKEN}`},
    });
    if (response.status !== 200) return {status: 'BLOCKED', reason: 'EXISTING_SESSION_NOT_AUTHENTICATED', httpStatus: response.status};
    const user = await response.json();
    if (user?.id !== env.MYISP_STAGING_EXPECTED_USER_ID) return {status: 'FAIL', reason: 'AUTHENTICATED_USER_MISMATCH'};
    return {status: 'SESSION_AUTHENTICATED', finance: 'BLOCKED_PENDING_CATALOG_AND_ROLE_FIXTURES'};
  } catch { return {status: 'BLOCKED', reason: 'AUTH_SERVICE_UNAVAILABLE_OR_REDIRECT_REJECTED'}; }
}

async function main() {
  const args = process.argv.slice(2);
  const allowed = new Set(['--verify-session']);
  if (args.some(arg => !allowed.has(arg))) throw new Error('UNSUPPORTED_ARGUMENT');
  let config;
  try { config = JSON.parse(await readFile('config/phase20.staging.local.json', 'utf8')); }
  catch {
    const receipt = {status: 'BLOCKED', reason: 'APPROVED_LOCAL_STAGING_CONFIG_MISSING', hostedRequests: 0};
    await writeFile('docs/phase20_preflight.json', JSON.stringify(receipt, null, 2) + '\n');
    process.stdout.write('BLOCKED: APPROVED_LOCAL_STAGING_CONFIG_MISSING\n');
    process.exitCode = 2;
    return;
  }
  const result = await preflight(config, process.env, {verifySession: args.includes('--verify-session')});
  await writeFile('docs/phase20_preflight.json', JSON.stringify({checkedAtUtc: new Date().toISOString(), ...result}, null, 2) + '\n');
  process.stdout.write(`${result.status}\n`);
  process.exitCode = result.status === 'FAIL' ? 1 : result.status.startsWith('BLOCKED') ? 2 : 0;
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch(() => { process.stderr.write('BLOCKED: PREFLIGHT_INPUT_OR_IO_FAILURE\n'); process.exitCode = 2; });
}
