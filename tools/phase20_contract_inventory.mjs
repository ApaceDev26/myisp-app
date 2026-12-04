import {readFile, readdir, writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';
import {resolve} from 'node:path';

// Local source evidence only. No network, SQL execution, or writes to Web.
const source = resolve('../web/supabase/migrations');
const sha = text => createHash('sha256').update(text).digest('hex');
const fixtures = JSON.parse((await readFile('test/fixtures/phase18_finance_contract.json','utf8')).replace(/^\uFEFF/,''));
const reads = new Set(['tenant_finance_context','tenant_finance_accounts','tenant_income_categories','tenant_income_list','tenant_pnl_report','tenant_reports_overview','tenant_collection_report_page']);
const migrations = await Promise.all((await readdir(source)).filter(n=>n.endsWith('.sql')).sort().map(async name=>({name, version:name.split('_')[0], sha256:sha(await readFile(resolve(source,name)))})));
const contracts = [];
for (const fixture of fixtures) {
  const bytes = await readFile(resolve(source,fixture.migration));
  const sql = bytes.toString('utf8');
  const match = sql.match(new RegExp(`create\\s+(?:or\\s+replace\\s+)?function\\s+public\\.${fixture.rpc}\\s*\\(([\\s\\S]*?)\\)\\s*returns\\s+jsonb`, 'i'));
  const signature = match?.[1].replace(/\s+/g,' ').trim();
  if (sha(bytes)!==fixture.sha256 || signature!==fixture.signature) throw Error(`LOCAL_SOURCE_DRIFT: ${fixture.rpc}`);
  contracts.push({...fixture, localSignature:'PASS', mode:reads.has(fixture.rpc)?'READ_CANDIDATE_REQUIRES_DEPLOYED_REVIEW':'MUTATION_NEVER_INVOKE', hosted:'BLOCKED'});
}
await writeFile('docs/phase20_contract_inventory.json',JSON.stringify({evidence:'LOCAL_SOURCE_ONLY',migrationCount:migrations.length,migrations,contracts},null,2)+'\n');
process.stdout.write(`${migrations.length} local migrations; ${contracts.length} exact signatures/hashes match; hosted BLOCKED\n`);

