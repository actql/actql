import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {setDefaultCACertificates, getCACertificates} from 'node:tls';
import {stopAfterCommittedModelSettlement} from '../../../scripts/fixtures/committed-model-settlement.fixture.mjs';

const [root, boundary] = process.argv.slice(2);
const {directory, signed, ref} = JSON.parse(await readFile(join(root, 'answer.json'), 'utf8'));
const {resolution_cid: resolutionCid} = JSON.parse(signed.resolutionWire);
setDefaultCACertificates([...getCACertificates('default'), await readFile(join(root, 'host.crt'), 'utf8')]);
const inputs = process.env.ACTQL_INFER_EVIDENCE_ACCEPTANCE_INPUTS;
const {connect} = await import(inputs ? JSON.parse(await readFile(inputs, 'utf8')).client : '../../../packages/node/index.mjs');
const client = await connect({mode: 'local', owner: 'local', durability: 'durable', installation: {directory}});
const run = await client.attach(ref);
assert.deepEqual(run.ref, ref);
assert.equal((await run.status()).status, 'waiting_checkpoint');
if (boundary === 'settlement') {
  stopAfterCommittedModelSettlement({stop(_, detail) {
    assert.equal(detail.runDefinitionCid, ref.runDefinitionCid);
    process.exit(73);
  }});
} else {
  assert.equal(boundary, 'retry');
  const execute = DatabaseSync.prototype.exec;
  DatabaseSync.prototype.exec = function(sql) {
    const committed = execute.call(this, sql);
    if (sql === 'COMMIT' && this.prepare("SELECT 1 FROM sqlite_schema WHERE name = 'actql_records'").get()) {
      const row = this.prepare(`SELECT json_extract(CAST(body AS TEXT), '$.checkpoint') AS checkpoint
        FROM actql_records WHERE namespace = 'client_runs'
        AND json_extract(json_extract(CAST(body AS TEXT), '$.run_definition'), '$.run_definition_cid') = ?`)
        .get(ref.runDefinitionCid);
      if (row?.checkpoint && JSON.parse(row.checkpoint).resolution_cid === resolutionCid) process.exit(72);
    }
    return committed;
  };
}
const receipt = await client.resolveCheckpoints([signed]);
assert.equal(receipt.results[0].status, 'committed');
await run.wait({until: 'terminal'});
assert.fail('The signed answer must reach the selected durable boundary');
