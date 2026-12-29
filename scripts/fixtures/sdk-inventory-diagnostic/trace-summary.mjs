import {readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';

const output = process.argv[2];
const results = [];
for (const entry of ['cli', 'sdk']) {
  for (const size of [82, 101]) {
    const path = entry === 'cli' ? `cli/cli-${size}.json` : `sdk/trial-1/sdk-${size}.json`;
    try {
      const original = JSON.parse(readFileSync(join(output, path), 'utf8'));
      const label = entry === 'cli' ? 'run' : 'submit';
      const attempt = original.report.find(item => item.label === label && item.pid > 0);
      const prefix = entry === 'cli' ? 'ACTQL_TABLE111_NATIVE ' : 'ACTQL_TABLE111_SDK ';
      const trace = (attempt?.stderr ?? '').split('\n').filter(line => line.startsWith(prefix))
        .map(line => JSON.parse(line.slice(prefix.length)));
      const failure = trace.find(item => item.originalTag !== undefined || item.closedTags !== undefined);
      results.push({entry, size, path, label, pid: attempt?.pid, outcome: original.outcome,
        publicType: original.firstType ?? 'See the preserved SDK response and saved Run',
        failure, trace, physical: original.physical, coldObservation: original.coldObservation});
    } catch (error) {
      results.push({entry, size, path, observationError: String(error)});
    }
  }
}
writeFileSync(join(output, 'first-closed-type.json'), JSON.stringify(results, null, 2) + '\n', {flag: 'wx'});
for (const {entry, size, failure} of results) console.log(entry, size, failure ?? 'closed type not observed');
if (results.some(result => !result.failure)) process.exitCode = 1;
