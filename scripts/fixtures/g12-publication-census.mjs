import {existsSync, readdirSync} from 'node:fs';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';

const scratch = process.argv[2];
const databases = readdirSync(scratch, {withFileTypes: true})
  .filter(entry => entry.isDirectory() && /^actql-calendar-adopted-[A-Za-z0-9]+$/u.test(entry.name))
  .map(entry => join(scratch, entry.name, 'public-host', 'state', 'client.sqlite3'))
  .filter(path => existsSync(path));
const namespaces = ['client_runs', 'client_submitted_intents', 'client_model_call_originals',
  'client_model_call_settlements', 'client_run_execution_decisions', 'client_checkpoint_id_index',
  'committed_result', 'public_index'];
const records = databases.map(path => {
  const database = new DatabaseSync(path, {readOnly: true});
  try {
    const revisions = database.prepare('SELECT revision FROM actql_records WHERE namespace = ? ORDER BY revision');
    const read = database.prepare('SELECT body FROM actql_records WHERE namespace = ?');
    const [run] = read.all('client_runs');
    const [intent] = read.all('client_submitted_intents');
    const submission = intent && JSON.parse(Buffer.from(intent.body));
    const state = run && JSON.parse(Buffer.from(run.body));
    return {revisions: Object.fromEntries(namespaces.map(namespace => [namespace,
      revisions.all(namespace).map(row => row.revision)])),
    admission: typeof submission?.phase === 'string' && ['ready', 'preparing', 'preparation_failed'].includes(submission.phase)
      ? submission.phase : undefined,
    publicStateSaved: submission && Object.hasOwn(submission, 'run_state_original'),
    startClaimed: state?.physical_start_claimed === true};
  } finally {
    database.close();
  }
});
console.log(JSON.stringify({savedDatabases: records.length, records}));
