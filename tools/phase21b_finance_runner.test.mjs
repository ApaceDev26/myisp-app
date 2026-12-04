import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {run,planGate,validShape,readRPCs} from './phase21b_finance_runner.mjs';
const contracts=JSON.parse((await readFile('test/fixtures/phase18_finance_contract.json','utf8')).replace(/^\uFEFF/,''));
const origin='https://abcdefghijklmnopqrst.supabase.co';
const uid='00000000-0000-4000-8000-000000000001';
const tenant='00000000-0000-4000-8000-000000000002';
const config={environment:'staging',approved:true,approvalReference:'unit-only',projectUrl:origin,allowedHosts:['abcdefghijklmnopqrst.supabase.co']};
// Invalid unsigned test fixture, not a usable session or generated credential.
const token='fixture.'+Buffer.from(JSON.stringify({sub:uid,iss:origin+'/auth/v1',aud:'authenticated',role:'authenticated',exp:4102444800})).toString('base64url')+'.invalid';
const env={MYISP_STAGING_URL:origin,MYISP_STAGING_PUBLISHABLE_KEY:'sb_publishable_fixture',MYISP_STAGING_ACCESS_TOKEN:token,MYISP_STAGING_EXPECTED_USER_ID:uid};
const plan={approved:true,fixturesApproved:true,deployedReadBodiesAndDependenciesReviewed:true,reviewReference:'mock-only',expectedTenantId:tenant,cases:[{rpc:'tenant_finance_accounts',params:{p_include_archived:false},expect:'allow',equals:{accounts:[]}}]};
const response=(status,body)=>({status,json:async()=>body});
function transport(last,tenantValue=tenant){let count=0;return async(url,options)=>{assert.equal(options.method,'GET');assert.equal(options.redirect,'error');count++; if(count===1){assert.equal(url,origin+'/auth/v1/user');return response(200,{id:uid});} if(count===2){assert.equal(url,origin+'/rest/v1/rpc/current_tenant_id');return response(200,tenantValue);} assert.equal(new URL(url).pathname,'/rest/v1/rpc/tenant_finance_accounts');return last;};}
for(const c of contracts.filter(c=>!readRPCs.includes(c.rpc))) test(c.rpc+' never sent, including denial test',async()=>{
  const result=await run(config,env,{...plan,cases:[{rpc:c.rpc,params:{},expect:'deny'}]},contracts,{execute:true,fetcher:()=>assert.fail('network forbidden')});
  assert.equal(result.status,'BLOCKED');assert.equal(result.hostedRequests,0);
});
for(const field of ['approved','fixturesApproved','deployedReadBodiesAndDependenciesReviewed']) test(field+' required before Auth',async()=>{
  assert.equal((await run(config,env,{...plan,[field]:false},contracts,{execute:true,fetcher:()=>assert.fail('network forbidden')})).status,'BLOCKED');
});
test('offline default never contacts server',async()=>assert.equal((await run(config,env,plan,contracts,{fetcher:()=>assert.fail('network')})).hostedRequests,0));
test('production protection precedes any request',async()=>{
  const host='fcwiqwrwftgssifrkibk.supabase.co';
  assert.equal((await run({...config,projectUrl:'https://'+host,allowedHosts:[host]},{...env,MYISP_STAGING_URL:'https://'+host},plan,contracts,{execute:true,fetcher:()=>assert.fail('network')})).status,'BLOCKED');
});
test('unknown parameter and excessive page rejected',()=>{
  assert.equal(planGate({...plan,cases:[{...plan.cases[0],params:{p_tenant_id:tenant}}]},contracts).status,'BLOCKED');
  assert.equal(planGate({...plan,cases:[{rpc:'tenant_income_list',params:{p_limit:1000},expect:'deny'}]},contracts).status,'BLOCKED');
});
test('tenant mismatch stops before finance',async()=>{
  const r=await run(config,env,plan,contracts,{execute:true,fetcher:transport(null,uid)});assert.equal(r.status,'FAIL');assert.equal(r.hostedRequests,2);
});
test('exact synthetic fixture success is narrowly scoped',async()=>{
  const r=await run(config,env,plan,contracts,{execute:true,fetcher:transport(response(200,{ok:true,accounts:[]}))});assert.equal(r.status,'PASS');assert.equal(r.hostedRequests,3);assert.equal(JSON.stringify(r).includes(token),false);assert.equal(JSON.stringify(r).includes(tenant),false);
});
for(const code of [401,404,429,503]) test('HTTP '+code+' is blocked not authorization PASS',async()=>{
  const r=await run(config,env,{...plan,cases:[{...plan.cases[0],expect:'deny'}]},contracts,{execute:true,fetcher:transport(response(code,{code:'PGRST202'}))});assert.equal(r.status,'BLOCKED');
});
test('authenticated SQL permission denial is distinct from masked empty success',async()=>{
  const denied={...plan,cases:[{...plan.cases[0],expect:'deny'}]};
  assert.equal((await run(config,env,denied,contracts,{execute:true,fetcher:transport(response(403,{code:'42501'}))})).status,'PASS');
  assert.equal((await run(config,env,denied,contracts,{execute:true,fetcher:transport(response(200,{ok:true,accounts:[]}))})).status,'FAIL');
});
test('fixture mismatch fails without retaining bodies',async()=>{
  const r=await run(config,env,plan,contracts,{execute:true,fetcher:transport(response(200,{ok:true,accounts:[{id:'foreign-sensitive'}]}))});assert.equal(r.status,'FAIL');assert.equal(JSON.stringify(r).includes('foreign-sensitive'),false);
});
test('network exceptions sanitized',async()=>{
  const r=await run(config,env,plan,contracts,{execute:true,fetcher:async()=>{throw Error(token);}});assert.equal(r.status,'BLOCKED');assert.equal(JSON.stringify(r).includes(token),false);
});
test('malformed financial payload fails shape checks',()=>{
  assert.equal(validShape('tenant_income_list',{ok:true,rows:[],total:'0',limit:2,offset:0}),false);
  assert.equal(validShape('tenant_collection_report_page',{rows:[]}),false);
});
