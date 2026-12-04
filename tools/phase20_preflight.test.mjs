import test from 'node:test';
import assert from 'node:assert/strict';
import {environmentGate, sessionGate, preflight, protectedHosts} from './phase20_preflight.mjs';

// Deliberately unsigned, synthetic fixtures. Never usable as QA credentials.
const origin = 'https://abcdefghijklmnopqrst.supabase.co';
const uid = '00000000-0000-4000-8000-000000000001';
const config = {environment:'staging', approved:true, approvalReference:'unit-test-only', projectUrl:origin, allowedHosts:[new URL(origin).host]};
const claims = {sub:uid, iss:`${origin}/auth/v1`, role:'authenticated', aud:'authenticated', exp:4102444800};
const token = c => `fixture.${Buffer.from(JSON.stringify(c)).toString('base64url')}.invalidsignature`;
const env = {MYISP_STAGING_URL:origin, MYISP_STAGING_PUBLISHABLE_KEY:'sb_publishable_fixture', MYISP_STAGING_EXPECTED_USER_ID:uid, MYISP_STAGING_ACCESS_TOKEN:token(claims)};

for (const [name, c, e] of [
  ['missing approval', {...config, approved:false}, env],
  ['missing approval reference', {...config, approvalReference:''}, env],
  ['missing allowlist', {...config, allowedHosts:[]}, env],
  ['malformed denylist', {...config, additionalDeniedHosts:{}}, env],
  ['missing URL', config, {...env, MYISP_STAGING_URL:undefined}],
  ['wrong project', config, {...env, MYISP_STAGING_URL:'https://tsrqponmlkjihgfedcba.supabase.co'}],
  ['HTTP', config, {...env, MYISP_STAGING_URL:origin.replace('https:', 'http:')}],
  ['userinfo', config, {...env, MYISP_STAGING_URL:origin.replace('https://', 'https://user@')}],
  ['URL suffix', config, {...env, MYISP_STAGING_URL:origin+'/rest/v1'}],
  ['service key', config, {...env, MYISP_STAGING_PUBLISHABLE_KEY:'sb_secret_fixture'}],
  ['protected host overrides allowlist', {...config, projectUrl:`https://${protectedHosts[0]}`, allowedHosts:protectedHosts}, {...env, MYISP_STAGING_URL:`https://${protectedHosts[0]}`}],
]) test(name+' blocks before network', async () => {
  let calls=0;
  const result=await preflight(c,e,{verifySession:true,fetcher:async()=>{calls++; throw Error();}});
  assert.equal(result.status,'BLOCKED'); assert.equal(calls,0);
});

for (const [name, change] of [
  ['expired',{exp:1}], ['wrong issuer',{iss:'https://other.invalid/auth/v1'}],
  ['wrong subject',{sub:'00000000-0000-4000-8000-000000000002'}],
  ['privileged role',{role:'service_role'}], ['wrong audience',{aud:'other'}],
  ['future not-before',{nbf:4102444800}], ['malformed not-before',{nbf:'invalid'}],
]) test(name+' session blocks before network',async()=>{
  let calls=0;
  const result=await preflight(config,{...env,MYISP_STAGING_ACCESS_TOKEN:token({...claims,...change})},{verifySession:true,fetcher:async()=>{calls++;}});
  assert.equal(result.status,'BLOCKED'); assert.equal(calls,0);
});
test('missing session fails closed',()=>assert.equal(sessionGate(origin,{}).status,'BLOCKED'));
test('valid input is not authenticated evidence',async()=>{
  assert.equal(environmentGate(config,env).status,'ENVIRONMENT_INPUTS_READY');
  const result=await preflight(config,env,{fetcher:()=>assert.fail('unexpected network')});
  assert.equal(result.status,'INPUTS_READY_AUTHENTICATION_UNVERIFIED');
});
test('only fixed Auth GET, no redirects or finance calls',async()=>{
  let calls=0;
  const result=await preflight(config,env,{verifySession:true,fetcher:async(url,options)=>{
    calls++; assert.equal(url,`${origin}/auth/v1/user`); assert.equal(options.method,'GET'); assert.equal(options.redirect,'error');
    return {status:200,json:async()=>({id:uid})};
  }});
  assert.equal(calls,1); assert.equal(result.status,'SESSION_AUTHENTICATED');
  assert.equal(result.finance,'BLOCKED_PENDING_CATALOG_AND_ROLE_FIXTURES');
  assert.equal(JSON.stringify(result).includes(env.MYISP_STAGING_ACCESS_TOKEN),false);
});
test('wrong authenticated identity fails',async()=>{
  assert.equal((await preflight(config,env,{verifySession:true,fetcher:async()=>({status:200,json:async()=>({id:'other'})})})).status,'FAIL');
});
test('Auth denial is blocked, not finance authorization proof',async()=>{
  assert.equal((await preflight(config,env,{verifySession:true,fetcher:async()=>({status:401})})).status,'BLOCKED');
});
test('network or redirect errors do not leak response details',async()=>{
  const result=await preflight(config,env,{verifySession:true,fetcher:async()=>{throw Error('sensitive response');}});
  assert.equal(result.status,'BLOCKED'); assert.equal(JSON.stringify(result).includes('sensitive'),false);
});
