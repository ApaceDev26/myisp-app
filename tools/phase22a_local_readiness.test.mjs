import test from 'node:test';
import assert from 'node:assert/strict';
import {compileConfigGate} from './phase22a_local_readiness.mjs';
const host='abcdefghijklmnopqrst.supabase.co';
const approval={environment:'staging',approved:true,approvalReference:'unit-test-only',projectUrl:'https://'+host,allowedHosts:[host]};
const config={SUPABASE_URL:'https://'+host,SUPABASE_PUBLISHABLE_KEY:'sb_publishable_invalid_fixture'};
test('valid input is only local readiness, not hosted evidence',()=>assert.deepEqual(compileConfigGate(approval,config),{status:'LOCAL_CONFIG_VALID',hosted:'UNVERIFIED'}));
for(const [name,input] of [
  ['missing URL',{SUPABASE_PUBLISHABLE_KEY:config.SUPABASE_PUBLISHABLE_KEY}],
  ['wrong variable',{SUPABASE_URL:config.SUPABASE_URL,SUPABASE_ANON_KEY:'fixture'}],
  ['extra token',{...config,ACCESS_TOKEN:'not-a-token'}],
  ['demo bypass',{...config,DEMO_MODE:true}],
  ['secret key',{...config,SUPABASE_PUBLISHABLE_KEY:'sb_secret_fixture'}],
  ['wrong target',{...config,SUPABASE_URL:'https://tsrqponmlkjihgfedcba.supabase.co'}],
]) test(name+' blocked',()=>assert.equal(compileConfigGate(approval,input).status,'BLOCKED'));
test('protected project blocked even if allowlisted',()=>{
  const protectedHost='fcwiqwrwftgssifrkibk.supabase.co';
  assert.equal(compileConfigGate({...approval,projectUrl:'https://'+protectedHost,allowedHosts:[protectedHost]},{...config,SUPABASE_URL:'https://'+protectedHost}).reason,'PROTECTED_HOST');
});
test('missing owner approval blocked',()=>assert.equal(compileConfigGate({...approval,approved:false},config).status,'BLOCKED'));
