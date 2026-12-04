import {readFile,readdir,writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
const root='../web/supabase/migrations/';
const names=(await readdir(root)).filter(n=>n.endsWith('.sql')).sort();
const versions=names.map(n=>n.split('_')[0]);
if(new Set(versions).size!==names.length) throw Error('DUPLICATE_MIGRATION_VERSION');
const migrations=[];
for(const [i,name] of names.entries()) {
  const bytes=await readFile(root+name);
  migrations.push({order:i+1,name,version:versions[i],sha256:createHash('sha256').update(bytes).digest('hex'),runAfter:i?names[i-1]:null});
}
// Conservative execution graph retains the entire chronology, not a minimal
// dependency solver. Explicit finance dependency edges additionally checked.
const dependencies=[
 ['202610020002','202610020001','tenant foundation extends initial business schema'],
 ['202610020003','202610020002','membership and tenant foreign keys'],
 ['202610080004','202610020003','current_tenant_id and tenant_context'],
 ['202610080006','202610080004','staff_actor and reports.view'],
 ['202610090001','202610080004','permission catalog and staff_actor'],
 ['202610090002','202610090001','expense table/functions and permission constraint'],
 ['202610090002','202610080006','require_reports for P&L'],
 ['202610090003','202610080006','require_reports for overview/page'],
];
for(const [child,parent] of dependencies) if(!versions.includes(child)||!versions.includes(parent)||versions.indexOf(parent)>=versions.indexOf(child)) throw Error('MISSING_OR_MISORDERED_DEPENDENCY');
const fixture=JSON.parse((await readFile('test/fixtures/phase18_finance_contract.json','utf8')).replace(/^\uFEFF/,''));
for(const f of fixture) {
 const migration=migrations.find(m=>m.name===f.migration);
 const sql=await readFile(root+f.migration,'utf8');
 const match=sql.match(new RegExp(`create\\s+(?:or\\s+replace\\s+)?function\\s+public\\.${f.rpc}\\s*\\(([\\s\\S]*?)\\)\\s*returns\\s+jsonb`,'i'));
 if(migration.sha256!==f.sha256||match?.[1].replace(/\s+/g,' ').trim()!==f.signature) throw Error('CONTRACT_SOURCE_DRIFT');
}
await writeFile('docs/phase21b_migration_inventory.json',JSON.stringify({status:'LOCAL_STATIC_PASS',hosted:'BLOCKED',limitations:'Chronological graph plus explicit finance edges; not PostgreSQL execution or exhaustive dependency resolution',migrations,dependencies,contracts:fixture.map(f=>({...f,local:'PASS',hosted:'BLOCKED'}))},null,2)+'\n');
process.stdout.write(`${names.length} unique ordered versions; ${dependencies.length} finance dependency edges; ${fixture.length} contracts matched\n`);
