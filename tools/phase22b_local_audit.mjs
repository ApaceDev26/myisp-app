// Offline evidence only: no network, SQL execution, login or device launch.
import {readFile, readdir, writeFile} from 'node:fs/promises';
import {createHash} from 'node:crypto';

const root = '../web/supabase/migrations/';
const previous = JSON.parse(await readFile('docs/phase22a_migration_inventory.json', 'utf8'));
const fixture = JSON.parse((await readFile('test/fixtures/phase18_finance_contract.json', 'utf8')).replace(/^\uFEFF/, ''));
const names = (await readdir(root)).filter(n => n.endsWith('.sql')).sort();
const sources = [];
const migrations = [];
for (const name of names) {
  const bytes = await readFile(root + name);
  const sha256 = createHash('sha256').update(bytes).digest('hex');
  const old = previous.migrations.find(m => m.name === name);
  migrations.push({name, version: name.split('_')[0], sha256,
    phase22aComparison: !old ? 'ADDED' : old.sha256 === sha256 ? 'UNCHANGED' : 'CHANGED',
    hosted: 'BLOCKED_NO_AUTHORIZED_CATALOG'});
  sources.push(bytes.toString('utf8'));
}
const contracts = fixture.map(f => {
  let signature, latestMigration;
  for (const [i, sql] of sources.entries()) {
    const matches = [...sql.matchAll(new RegExp(`create\\s+(?:or\\s+replace\\s+)?function\\s+public\\.${f.rpc}\\s*\\(([\\s\\S]*?)\\)\\s*returns\\s+jsonb`, 'gi'))];
    for (const match of matches) {
      signature = match[1].replace(/\s+/g, ' ').trim();
      latestMigration = names[i];
    }
  }
  return {rpc: f.rpc, signature, latestMigration, local: signature === f.signature ? 'MATCH' : 'FAIL_SIGNATURE_DRIFT', hosted: 'BLOCKED'};
});
const removed = previous.migrations.filter(m => !names.includes(m.name)).map(m => m.name);
const uniqueVersions = new Set(migrations.map(m => m.version)).size === migrations.length;
await writeFile('docs/phase22b_local_inventory.json', JSON.stringify({
  evidence: 'LOCAL_SOURCE_ONLY_NOT_EXECUTED', capturedAt: new Date().toISOString(),
  project: {reference: 'fcwiqwrwftgssifrkibk', name: 'My ISP project', organization: 'Apace DEV', region: 'Tokyo, Japan', source: 'USER_CONFIRMED_NOT_INDEPENDENTLY_VERIFIED'},
  hostedRequests: 0, uniqueVersions, removedSincePhase22a: removed, migrations, contracts,
}, null, 2) + '\n');
const drift = contracts.filter(c => c.local !== 'MATCH');
console.log(`${migrations.length} local migrations; ${migrations.filter(m => m.phase22aComparison === 'ADDED').length} added; ${migrations.filter(m => m.phase22aComparison === 'CHANGED').length} changed; ${removed.length} removed since Phase 22A; ${contracts.length - drift.length}/13 signatures match; zero hosted requests`);
process.exitCode = drift.length || !uniqueVersions || removed.length ? 1 : 0;
