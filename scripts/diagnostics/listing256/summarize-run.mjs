import assert from 'node:assert/strict';
import {existsSync, readFileSync, readdirSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';
const [root, exitText] = process.argv.slice(2);
const status = Number(exitText);
const log = readFileSync(join(root, 'private-result.log'), 'utf8');
const titles = Array.from(log.matchAll(/^(?:ok|not ok) \d+ - (.*)$/gmu), ([, title]) => title);
const required = 'public Source and Model local: signed INFER resumes from 256 LIST_FILES reports in another process';
const counts = Object.fromEntries(Array.from(log.matchAll(/^# (tests|pass|fail|skipped|todo|cancelled) (\d+)$/gmu),
  ([, field, count]) => [field, Number(count)]));
const traces = Array.from(log.matchAll(/^    LISTING256_GUARDS (\{[^\r\n]*\})$/gmu), ([, text]) => JSON.parse(text));
const namePattern = /^[a-z][a-z-]{0,63}$/u;
const tag = value => value === null || Number.isSafeInteger(value) && value >= 0 && value <= 65535;
const safeTraces = status === 0 ? [] : traces.map(({attached, observations}) => {
  assert(Array.isArray(attached) && attached.length <= 10 && attached.every(name => namePattern.test(name)));
  assert(Array.isArray(observations) && observations.length <= 10);
  return {attached, observations: observations.map(({name, fact}) => {
    assert(namePattern.test(name));
    if (name === 'model-result-join') {
      assert(Array.isArray(fact) && fact.length === 18 && fact.every(tag));
      return {
        name,
        driven: fact.slice(0, 6),
        published: fact.slice(6, 12),
        closed: fact.slice(12),
      };
    }
    assert(fact === true || Array.isArray(fact) && fact.length === 6 && fact.every(tag));
    return {name, fact};
  })};
});
const phases = readdirSync('scratch').filter(name => name.startsWith('actql-public-model-resume-')).flatMap(directory =>
  ['project-listing-policy', 'wait', 'approve', 'resume'].flatMap(phase => {
    const report = join('scratch', directory, phase + '-result.json');
    if (!existsSync(report)) return [];
    const value = JSON.parse(readFileSync(report, 'utf8'));
    return [{phase, error: typeof value.error?.code === 'string' && /^[A-Za-z][A-Za-z0-9_]{0,95}$/u.test(value.error.code)
      ? value.error.code : undefined, revision: value.state?.revision,
      physicalStop: value.state?.control?.physical_stop, calls: value.calls, sourceReadSessions: value.source?.sourceReadSessions}];
  }));
const selected = titles.length === 1 && titles[0] === required;
const failureType = /^  failureType: '([a-zA-Z]+)'$/mu.exec(log)?.[1];
const failureCode = /^  code: '([A-Z_0-9]+)'$/mu.exec(log)?.[1];
const evidence = {status, selected, counts, traces: safeTraces, phases,
  failure: status === 0 ? undefined : {failureType, failureCode}};
writeFileSync(join(root, 'evidence', 'summary.json'), JSON.stringify(evidence, null, 2) + '\n');
console.log(JSON.stringify(evidence));
if (status === 0) assert(selected && counts.tests === 1 && counts.pass === 1 && counts.skipped === 0);
