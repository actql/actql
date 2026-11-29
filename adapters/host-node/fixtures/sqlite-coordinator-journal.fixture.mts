import assert from 'node:assert/strict';
import {DatabaseSync} from 'node:sqlite';
import {runtimeCore} from '../../host-common/runtime-core.mjs';
import {openSqliteCoordinatorDispatchJournal} from '../sqlite-coordinator-journal.mjs';

const [mode, root, value, identity, envelope] = process.argv.slice(2);

function retainUnsupportedWal(path: string, mismatch: string): never {
  const database = new DatabaseSync(path);
  database.exec('PRAGMA wal_autocheckpoint = 0');
  if (mismatch === 'wrong-dispatch-history-column') {
    database.exec('ALTER TABLE dispatch_intents RENAME COLUMN observation_history_json TO unsupported_history');
  } else if (mismatch === 'missing-metadata') {
    database.exec('DROP TABLE journal_metadata');
  } else if (mismatch === 'missing-output-table') {
    database.exec('DROP TABLE output_operations');
  } else if (mismatch === 'missing-delivery-table') {
    database.exec('DROP TABLE dispatch_deliveries');
  } else if (mismatch === 'missing-delivery-constraint') {
    database.exec('DROP TABLE dispatch_deliveries');
    database.exec('CREATE TABLE dispatch_deliveries (dispatch_request_cid TEXT PRIMARY KEY NOT NULL, envelope_json TEXT NOT NULL) STRICT');
  } else {
    // Keep every column name but remove types/constraints. Comparing only
    // PRAGMA table_info names would silently accept this different format.
    database.exec('ALTER TABLE output_operations RENAME TO prior_output_operations');
    database.exec('CREATE TABLE output_operations AS SELECT * FROM prior_output_operations');
    database.exec('DROP TABLE prior_output_operations');
  }
  // Leave these committed bytes in WAL, not in a cleanly closed database.
  process.exit(0);
}

if (mode === 'unsupported-wal') retainUnsupportedWal(root, value);

const moon = await import('../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js');
const control = runtimeCore(moon).remoteSiteControl;

function crashAfterDelivery(root: string, requestJson: string, identity: string, envelope: string) {
  const request = control.admitJson(requestJson, identity);
  const store = openSqliteCoordinatorDispatchJournal(root, {coordinatorAuthority: 'coordinator-a'});
  store.accept(control.prepareCoordinatorIntent(control.createCoordinatorJournal('coordinator-a'), request),
    request, control, envelope);
  // Simulate process death immediately after the durable commit.
  process.kill(process.pid, 'SIGKILL');
}

function verifyReplay(root: string, expectedJson: string) {
  const store = openSqliteCoordinatorDispatchJournal(root, {
    coordinatorAuthority: 'coordinator-a',
  });
  const recovered = store.recoverJournal(control.createCoordinatorJournal('coordinator-a'), control);
  assert.equal(recovered.length, 1);
  const [{request: dispatch, record}] = recovered;
  const expected = JSON.parse(expectedJson);
  assert.deepEqual(store.inspectState(dispatch, control), expected);
  const history = control.coordinatorRecordHistoryJson(record);
  assert.deepEqual(JSON.parse(history), [
    ['1', '2', '0', '0', '0', '0', '', '', ''],
    ['3', '2', '0', '0', '0', '0', '', '', ''],
  ]);
  for (const revision of [1, 3]) {
    const transition = control.prepareCoordinatorObservation(record,
      {revision, state: [2, 0, 0, 0, 0]});
    assert.equal(control.coordinatorTransitionIsReplay(transition), true);
    store.advance(transition, record, control);
    assert.deepEqual(store.inspectState(dispatch, control), expected);
    assert.equal(control.coordinatorRecordRevision(record), 2);
    assert.equal(control.coordinatorRecordHistoryJson(record), history);
  }
  assert.throws(() => control.prepareCoordinatorObservation(record,
    {revision: 2, state: [2, 0, 0, 0, 0]}));
  assert.throws(() => control.prepareCoordinatorObservation(record,
    {revision: 1, state: [4, 0, 0, 0, 0]}));
  assert.deepEqual(store.inspectState(dispatch, control), expected);
  store.close();
  console.log('separate-process-replay-verified');
}

switch (mode) {
  case 'delivery-crash':
    crashAfterDelivery(root, value, identity, envelope);
    break;
  case 'replay':
    verifyReplay(root, value);
    break;
  default:
    throw new Error(`Unknown Coordinator fixture mode: ${mode}`);
}
