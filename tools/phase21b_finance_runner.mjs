import {readFile, writeFile} from 'node:fs/promises';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {isDeepStrictEqual} from 'node:util';
import {environmentGate, preflight} from './phase20_preflight.mjs';

export const readRPCs = Object.freeze(['tenant_finance_context','tenant_finance_accounts','tenant_income_categories','tenant_income_list','tenant_pnl_report','tenant_reports_overview','tenant_collection_report_page']);
const arrayField = {tenant_finance_accounts:'accounts',tenant_income_categories:'categories',tenant_income_list:'rows',tenant_collection_report_page:'rows'};
const numbers = {tenant_income_list:['total','offset','limit'],tenant_collection_report_page:['total','count','rows_total','limit','offset'],tenant_pnl_report:['income','expense','net','pending','rejected','income_count','expense_count','pending_count'],tenant_reports_overview:['collection_total','collection_total_count','collection_today','collection_month','total_due','overdue_amount','paid_customers','unpaid_customers','active_customers','expired_customers','customers_total','range_collected','range_collected_count','range_failed','range_failed_count']};
export function validShape(rpc, body) {
  if (!body || typeof body!=='object' || Array.isArray(body)) return false;
  if (!['tenant_reports_overview','tenant_collection_report_page'].includes(rpc) && body.ok!==true) return false;
  if (arrayField[rpc] && !Array.isArray(body[arrayField[rpc]])) return false;
  if ((numbers[rpc]??[]).some(k=>typeof body[k]!=='number'||!Number.isFinite(body[k]))) return false;
  if (rpc==='tenant_finance_context' && (!Array.isArray(body.permissions)||typeof body.read_only!=='boolean'||typeof body.approval_required!=='boolean')) return false;
  if (rpc==='tenant_reports_overview' && body.collection_success_rate!==null && typeof body.collection_success_rate!=='number') return false;
  return true;
}
const blocked = reason => ({status:'BLOCKED',reason});
export function planGate(plan, contracts) {
  if (plan?.approved!==true || plan.fixturesApproved!==true || plan.deployedReadBodiesAndDependenciesReviewed!==true || !plan.reviewReference?.trim()) return blocked('APPROVED_FIXTURES_AND_DEPLOYED_REVIEW_REQUIRED');
  if (!Object.hasOwn(plan,'expectedTenantId') || (plan.expectedTenantId!==null && !/^[0-9a-f-]{36}$/i.test(plan.expectedTenantId))) return blocked('EXPECTED_TENANT_REQUIRED');
  if (!Array.isArray(plan.cases)||plan.cases.length<1||plan.cases.length>40) return blocked('BOUNDED_CASES_REQUIRED');
  for(const c of plan.cases) {
    const contract=contracts.find(x=>x.rpc===c.rpc);
    if (!readRPCs.includes(c.rpc)||!contract) return blocked('RPC_NOT_READ_ALLOWLISTED');
    if (!c.params || Array.isArray(c.params) || Object.entries(c.params).some(([k,v])=>!contract.parameters.includes(k)||!['string','number','boolean'].includes(typeof v))) return blocked('INVALID_PARAMETERS');
    if (Object.keys(c.params).some(k=>['p_limit','p_offset'].includes(k) && (!Number.isInteger(c.params[k])||c.params[k]<0||c.params[k]>200))) return blocked('UNBOUNDED_PAGE');
    if (['tenant_income_list','tenant_collection_report_page'].includes(c.rpc) && (!c.params.p_limit || c.params.p_limit>20)) return blocked('EXPLICIT_SMALL_PAGE_REQUIRED');
    if (!['allow','deny'].includes(c.expect)) return blocked('EXPECTED_OUTCOME_REQUIRED');
    if (c.expect==='allow' && (!c.equals || typeof c.equals!=='object' || !Object.keys(c.equals).length)) return blocked('EXACT_FIXTURE_ASSERTIONS_REQUIRED');
  }
  return {status:'PLAN_READY'};
}
export async function run(config,env,plan,contracts,{execute=false,fetcher=fetch}={}) {
  const identity=environmentGate(config,env);
  if(identity.status==='BLOCKED') return {...identity,hostedRequests:0};
  const gate=planGate(plan,contracts);
  if(gate.status==='BLOCKED') return {...gate,hostedRequests:0};
  if(!execute) return {status:'UNVERIFIED',reason:'OFFLINE_PLAN_ONLY',hostedRequests:0};
  let requests=0;
  const countedFetch=async(...args)=>{requests++; return fetcher(...args);};
  const auth=await preflight(config,env,{verifySession:true,fetcher:countedFetch});
  if(auth.status!=='SESSION_AUTHENTICATED') return {...auth,hostedRequests:requests};
  const get=async(rpc,params)=>{
    const url=new URL(`${identity.origin}/rest/v1/rpc/${rpc}`);
    for(const [k,v] of Object.entries(params)) url.searchParams.set(k,String(v));
    const response=await countedFetch(url.href,{method:'GET',redirect:'error',signal:AbortSignal.timeout(15000),headers:{apikey:env.MYISP_STAGING_PUBLISHABLE_KEY,Authorization:`Bearer ${env.MYISP_STAGING_ACCESS_TOKEN}`}});
    return {status:response.status,body:await response.json()};
  };
  const results=[];
  try {
    // This extra read and its dependencies also require the deployed review.
    const tenant=await get('current_tenant_id',{});
    if(tenant.status!==200) return {...blocked('TENANT_CONTEXT_UNAVAILABLE'),hostedRequests:requests};
    if(tenant.body!==plan.expectedTenantId) return {status:'FAIL',reason:'TENANT_CONTEXT_MISMATCH',hostedRequests:requests};
    for(const [index,c] of plan.cases.entries()) {
      const response=await get(c.rpc,c.params);
      let status='FAIL';
      if(response.status===404) status='BLOCKED';
      else if(response.status===401 || response.status>=500 || response.status===429) status='BLOCKED';
      else if(c.expect==='deny') status=response.status===403&&response.body?.code==='42501'?'PASS':'FAIL';
      else if(response.status===200 && validShape(c.rpc,response.body) && Object.entries(c.equals).every(([k,v])=>Object.hasOwn(response.body,k)&&isDeepStrictEqual(response.body[k],v))) status='PASS';
      results.push({case:index+1,rpc:c.rpc,status,httpStatus:response.status,authenticatedSession:true});
      if(status!=='PASS') break;
    }
    return {status:results.some(r=>r.status==='FAIL')?'FAIL':results.some(r=>r.status==='BLOCKED')?'BLOCKED':'PASS',scope:'ONLY_EXECUTED_CASES_NOT_FULL_ROLE_OR_RLS_ACCEPTANCE',hostedRequests:requests,results};
  } catch {return {...blocked('SERVICE_OR_RESPONSE_UNAVAILABLE'),hostedRequests:requests,results};}
}
async function main() {
  if(process.argv.slice(2).some(x=>x!=='--execute')) throw 0;
  let config,plan;
  try {
    config=JSON.parse(await readFile('config/phase20.staging.local.json','utf8'));
    plan=JSON.parse(await readFile('config/phase21b.plan.local.json','utf8'));
  } catch {
    await writeFile('docs/phase21b_hosted_verification.json',JSON.stringify({...blocked('APPROVED_STAGING_CONFIG_OR_PLAN_MISSING'),hostedRequests:0},null,2)+'\n');
    process.stdout.write('BLOCKED: approved staging config/plan unavailable\n'); process.exitCode=2; return;
  }
  const contracts=JSON.parse((await readFile('test/fixtures/phase18_finance_contract.json','utf8')).replace(/^\uFEFF/,''));
  const result=await run(config,process.env,plan,contracts,{execute:process.argv.includes('--execute')});
  await writeFile('docs/phase21b_hosted_verification.json',JSON.stringify(result,null,2)+'\n');
  process.stdout.write(result.status+'\n'); process.exitCode=result.status==='FAIL'?1:result.status==='PASS'?0:2;
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)) main().catch(()=>{process.stderr.write('BLOCKED: input or IO failure\n');process.exitCode=2;});
