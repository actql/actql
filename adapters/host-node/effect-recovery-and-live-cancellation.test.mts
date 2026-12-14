import assert from 'node:assert/strict';
import {createHash, generateKeyPairSync, sign} from 'node:crypto';
import {access, mkdir, readFile, writeFile} from 'node:fs/promises';
import {registerHooks} from 'node:module';
import {userInfo} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {reviewBytesMatchCid} from '../../packages/sdk/checkpoints.mjs';
import {canonicalJson} from '../../packages/sdk/host-port.mjs';
import {createOwnedScratch} from '../../scripts/owned-scratch.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

const captureUrl = new URL('../host-common/completed-run-publication.mjs', import.meta.url).href;
const routeUrl = new URL('./installed-row-effect-physical-route.mjs', import.meta.url).href;
const captureProbeUrl = `${import.meta.url}?capture-recovery`;
const routeProbeUrl = `${import.meta.url}?effect-send`;
type RecoverCapture = typeof import('../host-common/completed-run-publication.mjs').admitCompletedEffectfulRecoveryRecord;

// Inject the schema mismatch after write admission, before the private
// holding is sealed. The cold reader opens and authenticates the saved bytes.
// The send probe delays the real dispatch's own final current check.
const probes = new Map([
  [captureUrl, {url: captureProbeUrl, source: `
    import {
      admitCompletedEffectfulRecoveryRecord as recover,
      prepareEffectCaptureRecordHolding as prepare,
    } from ${JSON.stringify(captureUrl)};
    export * from ${JSON.stringify(captureUrl)};
    export const probe = {};
    export function prepareEffectCaptureRecordHolding(...args) {
      if (probe.write !== undefined) args[4] = probe.write(args[4]);
      return prepare(...args);
    }
    export function admitCompletedEffectfulRecoveryRecord(...args) {
      if (args[5] === undefined) return recover(...args);
      probe.read?.(args[0]);
      let result;
      try { result = recover(...args); }
      catch (error) { probe.refuse?.(error); throw error; }
      probe.recovered?.(result, args[1], args[3]);
      return result;
    }
  `}],
  [routeUrl, {url: routeProbeUrl, source: `
    import {createInstalledRowEffectPhysicalRoute as original} from ${JSON.stringify(routeUrl)};
    export * from ${JSON.stringify(routeUrl)};
    export const probe = {};
    export function createInstalledRowEffectPhysicalRoute(...args) {
      const route = original(...args);
      return input => {
        const physical = route(input);
        return {...physical, bindDispatchThrough(dispatch) {
          return physical.bindDispatchThrough(work => dispatch({...work, async send() {
            await probe.beforeSend?.();
            try { return await work.send(); }
            catch (error) { probe.refuse?.(error); throw error; }
          }}));
        }};
      };
    }
  `}],
]);
const hooks = registerHooks({resolve(specifier, context, next) {
  const resolved = next(specifier, context);
  const probe = probes.get(resolved.url);
  return probe && context.parentURL !== probe.url
    ? {...resolved, url: probe.url, shortCircuit: true} : resolved;
}, load(url, context, next) {
  for (const probe of probes.values()) {
    if (probe.url === url) return {format: 'module', shortCircuit: true, source: probe.source};
  }
  return next(url, context);
}});
const {probe: captureProbe} = await import(captureProbeUrl) as {probe: {
  write?(wire: string): string; read?(wire: string): void; refuse?(error: unknown): void;
  recovered?(result: ReturnType<RecoverCapture>, authority: string, control: Parameters<RecoverCapture>[3]): void;
}};
const {probe: sendProbe} = await import(routeProbeUrl) as {probe: {
  beforeSend?(): Promise<void> | void; refuse?(error: unknown): void;
}};
const {connectEmbeddedLocal} = await import('./embedded-local.mjs');
const {approveHeldSet, readComputeEffectInstallation, waitFor} =
  await import('../connectors/salesforce/test/read-compute-effect.fixture.mjs');
hooks.deregister();

const storeProgram = "SELECT size_bytes AS id FROM LIST_FILES(local) WHERE path = 'input.txt' " +
  "|> SERIALIZE FORMAT JSONL ORDER BY id OPTIONS (name = 'one.jsonl') " +
  "|> RESULT answer |> EFFECT STORE local.files SET (path = 'copy.jsonl', content = content)";
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;
const deadline = () => AbortSignal.timeout(15_000);

function heldSource(directory: string) {
  const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const rows = journal.prepare(`SELECT record_key, CAST(body AS TEXT) AS body FROM actql_records
      WHERE namespace = 'effect_source_custody' AND revision = 0 ORDER BY record_key`).all();
    assert.equal(rows.length, 1, 'one original Effect source must be retained');
    return rows[0];
  } finally {journal.close();}
}

function heldReview(directory: string, checkpointCid: string) {
  const journal = new DatabaseSync(join(directory, stateDirectory, journalDatabaseFile), {readOnly: true});
  try {
    const row = journal.prepare(`SELECT body FROM actql_records
      WHERE namespace = 'effect_review_custody' AND record_key = ?`).get(checkpointCid);
    assert.ok(row?.body instanceof Uint8Array, 'the selected Checkpoint owns a stored Review');
    return Buffer.from(row.body);
  } finally {journal.close();}
}

for (const {name, mismatch} of [
  {name: 'Local STORE recovers its saved Preview and source after Host restart', mismatch: undefined},
  {name: 'Local STORE refuses a mismatched saved schema on recovery', mismatch: 'identity'},
  {name: 'Local STORE refuses a saved Source schema body alongside its identity', mismatch: 'body'},
] as const) {
  test(name, {timeout: 60_000}, async t => {
    const scratch = await createOwnedScratch({parent: new URL('../../_build/', import.meta.url).pathname,
      prefix: 'store-capture-restart-', label: t.name});
    const directory = scratch.path, hostDirectory = join(directory, 'host'), data = join(directory, 'data');
    await mkdir(data);
    await writeFile(join(data, 'input.txt'), 'row\n');
    await writeFile(join(directory, 'actql.config.json'), JSON.stringify({version: 'actql-config/0.1',
      connectors: 'connectors.json'}));
    await writeFile(join(directory, 'connectors.json'), JSON.stringify({version: 'actql-connectors/0.1',
      connections: {local: {connector: 'local', root: './data', tables: {}}}}));
    const keys = generateKeyPairSync('ed25519');
    const principal = userInfo().username;
    const authorization = {
      accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
        account_id: 'store-capture-restart', entries: [
          {entry_id: 'effect-review', outcome: 'delegate', principal: {all: true},
            connection: {all: true}, resource: {all: true}, operation: {any_of: ['effect']}, exclusions: []},
          {entry_id: 'read-write', outcome: 'allow', principal: {all: true}, connection: {all: true},
            resource: {all: true}, operation: {any_of: ['read', 'write']}, exclusions: []},
        ]}),
      hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
      reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: principal,
        publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
      reviewReaders: [principal],
    };
    const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local',
      installation: {directory: hostDirectory, authorization}});
    const previous = process.cwd();
    const target = join(data, 'copy.jsonl');
    let client: Awaited<ReturnType<typeof open>> | undefined;
    let savedWire: string | undefined;
    try {
      process.chdir(directory);
      client = await open();
      captureProbe.write = wire => {
        assert.equal(savedWire, undefined, 'one capture is written');
        const saved = JSON.parse(wire);
        const [original] = saved.effect_source_artifacts;
        assert.equal(saved.effect_source_artifacts.length, 1);
        assert.deepEqual(original.schema, {cid: JSON.parse(original.artifact).result_schema_cid});
        assert.equal(saved.result_schemas.length, 1);
        assert.equal(typeof saved.result_schemas[0].wire, 'string');
        if (mismatch === 'identity') original.schema.cid = 'sha256:' + 'f'.repeat(64);
        if (mismatch === 'body') original.schema.wire = '{}';
        savedWire = mismatch === undefined ? wire : JSON.stringify(saved);
        return savedWire;
      };
      const run = await client.startSource(storeProgram, {format: 'sql'});
      const held = await run.wait({signal: deadline()});
      assert.equal(held.status, 'waiting_checkpoint');
      captureProbe.write = undefined;
      assert.ok(savedWire, 'the original capture was saved');
      const [checkpoint] = (await client.checkpoints()).items;
      assert.equal(checkpoint?.kind, 'effect_set');
      const preview = await client.reviewCheckpoint(checkpoint);
      const displayed = JSON.parse(new TextDecoder().decode(preview.bytes));
      assert.equal(preview.checkpointCid, checkpoint.checkpointCid);
      assert.equal(preview.artifactCid, displayed.review_projection_cid);
      assert.equal(await reviewBytesMatchCid(preview.bytes, preview.artifactCid), true);
      assert.notEqual(preview.artifactCid, 'sha256:' + createHash('sha256').update(preview.bytes).digest('hex'));
      const encryptedReview = heldReview(hostDirectory, checkpoint.checkpointCid);
      assert.equal(encryptedReview.includes(Buffer.from(preview.bytes)), false);
      assert.deepEqual(displayed.displayed_scope.effects, [
        {count: 1, effect_id: 'aql_store_effect', kind: 'command', target: 'file_collection'},
      ]);
      assert.equal(displayed.displayed_rows.length, 1);
      const [row] = displayed.displayed_rows;
      const expectedTarget = canonicalJson({
        version: 'actql.collection_resource_identity/0.1',
        provider_namespace: 'local',
        resource_kind: 'file_collection',
        target_ref: 'connector://local/files',
        collection_identity: {root: data},
        boundary_topology: 'connector_connection',
      }, {dataKeys: true});
      assert.equal(row.target_row_identity.identity_cid,
        'sha256:' + createHash('sha256').update(expectedTarget).digest('hex'));
      assert.equal(row.target_row_identity.provider_namespace, 'local');
      assert.equal(row.target_row_identity.resource_kind, 'file_collection');
      assert.equal(row.intended_changes.value.path, 'copy.jsonl');
      const source = heldSource(hostDirectory);
      await client.close(); client = undefined;
      await assert.rejects(access(target), {code: 'ENOENT'});

      client = await open();
      const same = await client.attach(run.ref);
      assert.deepEqual(same.ref, run.ref);
      assert.equal((await same.status()).run_id, held.run_id);
      assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
      assert.deepEqual(await client.reviewCheckpoint(checkpoint), preview);
      assert.deepEqual(heldReview(hostDirectory, checkpoint.checkpointCid), encryptedReview);
      assert.deepEqual(heldSource(hostDirectory), source);
      if (!mismatch) {
        const wireCid = 'sha256:' + createHash('sha256').update(preview.bytes).digest('hex');
        await assert.rejects(client.reviewCheckpoint({...checkpoint, reviewProjectionCid: wireCid}),
          {code: 'ReviewIntegrityFailed'});

        // Remove only the Review artifact from this fixture while keeping the
        // original Checkpoint, Source and continuation available.
        const database = new DatabaseSync(join(hostDirectory, stateDirectory, journalDatabaseFile));
        try {
          const key = checkpoint.checkpointCid;
          const row = database.prepare(`SELECT revision, body FROM actql_records
            WHERE namespace = 'effect_review_custody' AND record_key = ?`).get(key);
          assert.ok(row?.body instanceof Uint8Array);
          assert.equal(database.prepare(`DELETE FROM actql_records
            WHERE namespace = 'effect_review_custody' AND record_key = ?`).run(key).changes, 1);
          try {
            await assert.rejects(client.reviewCheckpoint(checkpoint), {code: 'CheckpointReviewDenied'});
            assert.deepEqual((await client.checkpoints()).items, [checkpoint]);
            assert.deepEqual(heldSource(hostDirectory), source);
          } finally {
            database.prepare(`INSERT INTO actql_records (namespace, record_key, revision, body)
              VALUES ('effect_review_custody', ?, ?, ?)`).run(key, row.revision, row.body);
          }
        } finally {database.close();}
        assert.deepEqual(await client.reviewCheckpoint(checkpoint), preview);
        await assert.rejects(access(target), {code: 'ENOENT'});
      }

      const refused: unknown[] = [];
      let read = 0;
      let recovered = 0;
      if (mismatch) {
        captureProbe.read = wire => {
          assert.equal(wire, savedWire);
          const saved = JSON.parse(wire);
          assert.equal(JSON.parse(saved.run_definition).run_definition_cid, run.ref.runDefinitionCid);
          read++;
        };
        captureProbe.refuse = error => refused.push(error);
      } else {
        captureProbe.recovered = (result, authority, control) => {
          assert.equal(result.sources.length, 1);
          const [member] = result.sources;
          assert.equal(member.memberIndex, 0);
          assert.equal(control.capturedEffectSourceArtifactCid(member.source), member.artifact.identity);
          assert.equal(control.capturedEffectSourceStoreAuthorityCid(member.source), authority);
          assert.equal(control.capturedEffectSourceHoldingCid(member.source), source.record_key);
          assert.throws(() => control.capturedEffectSourceArtifactCid(Object.freeze({...member.source})),
            /Foreign captured Effect source artifact/);
          recovered++;
        };
      }
      const approval = () => client!.resolveCheckpoints([{checkpoint, decision: 'approved'}],
        {signer: {keyId: 'reviewer', reviewerId: 'reviewer', authorityScopeCid: run.ref.authorityScopeCid,
          sign: bytes => sign(null, bytes, keys.privateKey)}});
      assert.equal((await approval()).results[0].status, 'committed');
      const terminal = () => same.wait({until: 'terminal', signal: deadline()});
      if (mismatch) {
        await assert.rejects(terminal, {code: 'ClientHostFailure'});
        assert.ok(read > 0, 'the saved capture must reach the recovery consumer');
        for (const error of refused) assert.ok(hasFailure(error, 'InvalidCompletedEffectSourceSchema'));
        assert.equal(refused.length, read);
        assert.deepEqual(heldSource(hostDirectory), source);
        const current = await same.status();
        assert.equal(current.run_id, held.run_id);
        assert.equal(current.result_available, false);
        await assert.rejects(access(target), {code: 'ENOENT'});
      } else {
        const final = await terminal();
        assert.ok(recovered > 0, 'approval uses the original retained Source owner');
        assert.equal(final.status, 'succeeded');
        assert.equal(final.run_id, held.run_id);
        assert.equal(await readFile(target, 'utf8'), '{"id":4}\n');
        const [row] = await same.result('answer').all();
        assert.equal(row.name, 'one.jsonl');
      }
    } finally {
      captureProbe.write = captureProbe.read = captureProbe.refuse = undefined;
      captureProbe.recovered = undefined;
      try {await client?.close();} finally {process.chdir(previous);}
    }
    scratch.passed();
  });
}

function hasFailure(error: unknown, code: string): boolean {
  for (let current = error; current instanceof Error; current = current.cause) {
    if (('code' in current && current.code === code) || current.message === code) return true;
  }
  return false;
}

test('A live Effect rechecks cancellation before sending the next write', {timeout: 45_000}, async t => {
  const setup = await readComputeEffectInstallation(t);
  const resume = Promise.withResolvers<void>();
  let entered = 0;
  const refused: unknown[] = [];
  sendProbe.beforeSend = () => {
    entered++;
    if (entered === 2) return resume.promise;
  };
  sendProbe.refuse = error => refused.push(error);
  const host = await setup.openHost({authorization: {resumeAfterAnswer: true}});
  try {
    const client = await host.as('owner-token');
    const run = await client.startSource(setup.program(), {format: 'json',
      submissionRef: client.newSubmission({nonce: 'cancel-living-effect'})});
    const held = await run.wait({signal: deadline()});
    assert.equal(held.status, 'waiting_checkpoint');
    await approveHeldSet(host, run);
    await waitFor(() => entered === 2);
    const before = await run.status();
    assert.equal(before.run_id, held.run_id);
    assert.ok(['running', 'resuming'].includes(before.status), JSON.stringify(before));
    assert.equal(setup.writes().length, 1);
    const receipt = await run.cancel();
    assert.equal(receipt.kind, 'accepted');
    assert.deepEqual(receipt.cancellation.ref, run.ref);
    resume.resolve();
    await waitFor(() => refused.length > 0);
    assert.ok(hasFailure(refused[0], 'ClientRunCancellationRequested'), JSON.stringify(refused[0]));
    assert.equal(entered, 2);
    assert.equal((await run.status()).control?.cancellation_requested, true);
    await host.close();
    assert.equal(setup.writes().length, 1);
  } finally {
    resume.resolve();
    sendProbe.beforeSend = sendProbe.refuse = undefined;
  }
});
