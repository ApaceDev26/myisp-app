import {readFile,readdir,writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {environmentGate} from './phase20_preflight.mjs';

// Offline only. No fetch, subprocess, login, launch or migration path.
export function compileConfigGate(approval, config) {
  const expected=['SUPABASE_PUBLISHABLE_KEY','SUPABASE_URL'];
  if(!config||typeof config!=='object'||Array.isArray(config)||
      JSON.stringify(Object.keys(config).sort())!==JSON.stringify(expected)) {
    return {status:'BLOCKED',reason:'EXACT_PUBLIC_COMPILE_VARIABLES_REQUIRED'};
  }
  const gate=environmentGate(approval,{
    MYISP_STAGING_URL:config.SUPABASE_URL,
    MYISP_STAGING_PUBLISHABLE_KEY:config.SUPABASE_PUBLISHABLE_KEY,
  });
  return gate.status==='BLOCKED'?gate:{status:'LOCAL_CONFIG_VALID',hosted:'UNVERIFIED'};
}
async function main() {
  const root='../web/supabase/migrations/';
  const names=(await readdir(root)).filter(n=>n.endsWith('.sql')).sort();
  const migrations=[];
  const sources=[];
  for(const [index,name] of names.entries()) {
    const bytes=await readFile(root+name);
    migrations.push({order:index+1,name,version:name.split('_')[0],sha256:createHash('sha256').update(bytes).digest('hex'),runAfter:index?names[index-1]:null});
    sources.push(bytes.toString('utf8'));
  }
  if(new Set(migrations.map(m=>m.version)).size!==names.length) throw Error('DUPLICATE_VERSION');
  const prior=JSON.parse(await readFile('docs/phase21b_migration_inventory.json','utf8'));
  const dependencies=[...prior.dependencies,
    ['202610160001','202610090002','finance precision and deterministic paging replacement'],
    ['202610160002','202610140001','login throttle table/function replacement']];
  dependencies.push(
    ['202610160003','202610160001','request-key wrappers around corrected finance saves'],
    ['202610160004','202610160002','serialized first login failure']);
  for(const [child,parent] of dependencies) {
    const c=migrations.findIndex(m=>m.version===child),p=migrations.findIndex(m=>m.version===parent);
    if(c<0||p<0||p>=c) throw Error('DEPENDENCY_NOT_ORDERED');
  }
  const fixture=JSON.parse((await readFile('test/fixtures/phase18_finance_contract.json','utf8')).replace(/^\uFEFF/,''));
  const contracts=fixture.map(f=>{
    let signature,latestMigration;
    for(const [i,sql] of sources.entries()) {
      const match=sql.match(new RegExp(`create\\s+(?:or\\s+replace\\s+)?function\\s+public\\.${f.rpc}\\s*\\(([\\s\\S]*?)\\)\\s*returns\\s+jsonb`,'i'));
      if(match){signature=match[1].replace(/\s+/g,' ').trim();latestMigration=names[i];}
    }
    return {rpc:f.rpc,signature,flutterFixtureSignature:f.signature,latestMigration,
      local:signature===f.signature?'PASS':'FAIL_SIGNATURE_DRIFT',hosted:'BLOCKED'};
  });
  await writeFile('docs/phase22a_migration_inventory.json',JSON.stringify({evidence:'LOCAL_SOURCE_ONLY_NOT_EXECUTED',migrations,dependencies,contracts},null,2)+'\n');
  let configResult;
  try {
    // Never fall back to the populated protected-project configuration.
    const approval=JSON.parse(await readFile('config/phase20.staging.local.json','utf8'));
    const config=JSON.parse(await readFile('config/supabase.staging.local.json','utf8'));
    configResult=compileConfigGate(approval,config);
  } catch {configResult={status:'BLOCKED',reason:'APPROVED_STAGING_CONFIG_UNAVAILABLE'};}
  const drift=contracts.filter(c=>c.local!=='PASS').map(c=>c.rpc);
  await writeFile('docs/phase22a_local_readiness.json',JSON.stringify({config:configResult,hostedRequests:0,phoneLaunch:'NOT_RUN',missingCompileVariables:configResult.status==='BLOCKED'?['SUPABASE_URL','SUPABASE_PUBLISHABLE_KEY']:[],migrationCount:migrations.length,rpcCount:contracts.length,signatureDrift:drift},null,2)+'\n');
  process.stdout.write(`${migrations.length} migrations; ${contracts.length-drift.length}/${contracts.length} signatures match; drift=${drift.join(',')||'none'}; ${configResult.status}; zero hosted requests\n`);
  process.exitCode=drift.length?1:configResult.status==='BLOCKED'?2:0;
}
if(process.argv[1]&&resolve(process.argv[1])===fileURLToPath(import.meta.url)) main().catch(()=>{process.stderr.write('BLOCKED: local input or source audit failed\n');process.exitCode=2;});
