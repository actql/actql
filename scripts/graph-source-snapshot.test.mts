import assert from 'node:assert/strict';
import {mkdir, mkdtemp, readFile, realpath} from 'node:fs/promises';
import {createServer} from 'node:https';
import {join} from 'node:path';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import type {AddressInfo} from 'node:net';
import type {Client} from '@actql/node';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';
import {observeGraphSnapshotFiles} from './fixtures/graph-snapshot-observation.mjs';

const packed = process.env.ACTQL_GRAPH_PACKED === '1';
const scratch = new URL(packed ? './source-snapshot-state/'
  : '../_build/graph-source-snapshot/', import.meta.url);
await mkdir(scratch, {recursive: true});

// Authored source and oracle: two independently keyed self-loops allow exactly
// two ordered TRAIL paths of length two. Neither parser output nor a product
// snapshot encoder is used to construct this expectation.
const source = `
WITH n AS (SELECT 1 AS id)
, e AS (SELECT 10 AS key, 1 AS src, 1 AS dst
  UNION ALL SELECT 11 AS key, 1 AS src, 1 AS dst)
, g AS (GRAPH (
  NODE TABLES (n AS N KEY (id) LABEL Node NO PROPERTIES)
  EDGE TABLES (e AS E KEY (key)
    SOURCE KEY (src) REFERENCES N DESTINATION KEY (dst) REFERENCES N
    LABEL R NO PROPERTIES)
))
FROM GRAPH g |> MATCH p = TRAIL (:Node)-[:R]->(:Node)-[:R]->(:Node)
  |> SELECT PATH_LENGTH(p) AS depth |> RESULT paths
`;
const expectedRows = [{depth: 2}, {depth: 2}];
const expectedColumns = [{name: 'depth', contract: {type: 'number', nullable: false}}];

for (const mode of ['local', 'remote'] as const) {
  test(`authored Graph source preserves parallel edges through snapshot and ${mode} Result`,
    {timeout: 60_000}, async t => {
      const starts: string[] = [];
      const observe: NonNullable<Parameters<typeof openInstalledRemoteHttpHost>[0]['authorization']['observe']> =
        (operation, detail) => {
          if (operation === 'physical_start_reserved') starts.push(detail.ref.runDefinitionCid);
        };
      const directory = packed ? fileURLToPath(new URL(mode, scratch)) : join(
        await mkdtemp(fileURLToPath(new URL(`${mode}-`, scratch))), 'adopted');
      if (!packed) {
        const {adoptNativeGraphResultFixture} = await import('./fixtures/native-graph-source-host.mjs');
        await adoptNativeGraphResultFixture(fileURLToPath(new URL('../', import.meta.url)), directory, 'paths');
      }
      const snapshotFiles = observeGraphSnapshotFiles(
        t.mock, await realpath(join(directory, 'results')), join(directory, 'state', 'client.sqlite3'));
      t.after(snapshotFiles.close);
      let client: Client;
      if (mode === 'local') {
        client = await connect({mode, owner: 'local', installation: {directory, authorization: {observe}}});
      } else {
        const account = await readFile(join(directory, 'source', 'account.json'));
        const host = await openInstalledRemoteHttpHost({directory, authorization: {
          principal: 'operator', connection: 'cli', realization: 'source-free-values',
          currentAccount: subject => subject === 'operator' ? account : undefined, observe,
        }, authenticate: header => header === 'Bearer fixture-token' ? 'operator' : undefined});
        t.after(() => host.close());
        let material;
        if (packed) {
          const read = (name: string) => readFile(new URL(`./tls/${name}`, import.meta.url));
          material = {ca: await read('ca.crt'), siteKey: await read('site.key'),
            siteCertificate: await read('site.crt')};
        } else {
          const {certificates} = await import('../adapters/site-node/https-test-certificates.mjs');
          material = await certificates(await mkdtemp(fileURLToPath(new URL('tls-', scratch))));
        }
        const previousCAs = getCACertificates('default');
        setDefaultCACertificates([...previousCAs, material.ca.toString('utf8')]);
        t.after(() => setDefaultCACertificates(previousCAs));
        const server = createServer({key: material.siteKey, cert: material.siteCertificate}, host.handler);
        await new Promise<void>((resolve, reject) => {
          server.once('error', reject);
          server.listen(0, '127.0.0.1', resolve);
        });
        t.after(async () => {
          server.closeAllConnections();
          await new Promise<Error | undefined>(resolve => server.close(resolve));
        });
        client = await connect({mode, endpoint: `https://127.0.0.1:${(server.address() as AddressInfo).port}/`,
          token: 'fixture-token'});
      }
      t.after(() => client.close());
      const submissionRef = client.newSubmission({nonce: `source-snapshot-${mode}`});
      const options = {format: 'aql-text' as const, submissionRef};
      const run = await client.startSource(source, options);
      const state = await run.wait();
      assert.equal(state.status, 'succeeded', JSON.stringify(state));
      assert.deepEqual(await run.result('paths').all(), expectedRows);
      assert.deepEqual((await run.result('paths').describe()).columns, expectedColumns);
      const snapshots = snapshotFiles();
      const graphs = snapshots.filter(snapshot => snapshot.rowCount === undefined);
      assert.equal(graphs.length, 1, 'one constructed Graph is saved and restored by the existing owner');
      assert.equal(snapshots.length - graphs.length, 4, 'the four Relation handoffs also use the fixed Store');
      for (const snapshot of snapshots) {
        assert.equal(snapshot.original?.run, run.ref.runDefinitionCid);
        assert.match(snapshot.cid, /^sha256:[0-9a-f]{64}$/u);
        assert.ok(snapshot.bytes > 0);
        assert.equal(snapshot.verifiedReadBytes, snapshot.bytes);
        assert.equal(snapshot.reclaimed, true, 'the exact file and its allocation have been reclaimed');
      }
      assert.deepEqual(starts, [run.ref.runDefinitionCid]);
      assert.deepEqual(await (await client.attach(run.ref)).result('paths').all(), expectedRows);
      assert.deepEqual((await client.startSource(source, options)).ref, run.ref);
      assert.deepEqual(starts, [run.ref.runDefinitionCid], 'read/attach/request reuse dispatches no new work');
      assert.deepEqual(snapshotFiles(), snapshots);
      t.diagnostic('Authored source → ordinary Host → saved/restored Graph → TRAIL Named Result; no independent exact snapshot CID claim');
    });
}
