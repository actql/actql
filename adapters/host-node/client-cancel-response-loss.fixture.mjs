import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdir, mkdtemp, readFile, realpath, rm} from 'node:fs/promises';
import {createServer} from 'node:https';
import {getCACertificates, setDefaultCACertificates} from 'node:tls';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import {connect} from '../../packages/sdk/index.mjs';

export async function terminalFixture(t, transport) {
  const fixtureRoot = await mkdtemp(join(tmpdir(), 'actql-cancel-terminal-'));
  const directory = join(await realpath(fixtureRoot), 'host');
  let database, host, server, client;
  const priorCAs = getCACertificates('default');
  t.after(async () => {
    try {
      await client?.close();
      if (server !== undefined) {
        server.closeAllConnections();
        await new Promise(resolve => server.close(resolve));
      }
      await host?.close();
    } finally {
      database?.close();
      setDefaultCACertificates(priorCAs);
      await rm(fixtureRoot, {recursive: true, force: true});
    }
  });
  const {adoptValuesHost} = await import('./fixtures/adopted-values-host.mjs');
  const accountPath = await adoptValuesHost(directory, {
    cancellation: true, configuredHttps: transport === 'https', resultNames: ['main'],
  });
  if (transport === 'in-process') {
    const {open} = await import('@actql/node');
    client = await open({stateDir: directory});
  } else {
    assert.equal(transport, 'https');
    const tls = join(fixtureRoot, 'tls');
    await mkdir(tls);
    execFileSync('openssl', ['req', '-x509', '-nodes', '-newkey', 'rsa:2048',
      '-keyout', 'remote.key', '-out', 'remote.crt', '-days', '1',
      '-subj', '/CN=actql-cancel-fixture', '-addext', 'subjectAltName=DNS:localhost,IP:127.0.0.1'],
    {cwd: tls, stdio: 'ignore'});
    const key = await readFile(join(tls, 'remote.key'));
    const cert = await readFile(join(tls, 'remote.crt'));
    setDefaultCACertificates([...priorCAs, cert.toString('utf8')]);
    const {openInstalledRemoteHttpHost} = await import('@actql/local-node/http-host');
    const account = await readFile(accountPath);
    host = await openInstalledRemoteHttpHost({directory,
      authenticate: header => header === 'Bearer test-token' ? 'operator' : undefined,
      authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: subject => subject === 'operator' ? account : undefined},
    });
    server = createServer({key, cert}, host.handler);
    await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
    client = await connect({mode: 'remote', endpoint: `https://127.0.0.1:${server.address().port}/`, token: 'test-token'});
  }
  const initial = await client.startSource('SELECT 1 / 0 AS answer', {format: 'sql', requestId: 'saved-request'});
  assert.equal((await initial.wait({signal: AbortSignal.timeout(15_000)})).status, 'failed');
  const execution = await client.attach(initial.ref);
  database = new DatabaseSync(join(directory, 'state/client.sqlite3'), {readOnly: true});
  const runs = () => database.prepare(`SELECT revision, CAST(body AS TEXT) AS body FROM actql_records
    WHERE namespace = 'client_runs'`).all();
  const requestId = JSON.parse(JSON.parse(runs()[0].body).request).caller_request_id;
  const stored = () => runs().map(({revision, body}) => {
    const original = JSON.parse(body);
    return {revision: Number(original.cancellation_head?.observed_revision ?? revision),
      cancellation_requested: original.cancellation_head != null || original.cancellation_requested ? 1 : 0,
      physical_start_reserved: original.physical_start_claimed ? 1 : 0,
      physical_close_confirmed: original.physical_close_confirmed ? 1 : 0};
  });
  const before = stored();
  assert.equal(before.length, 1);
  assert.equal(before[0].cancellation_requested, 0);
  assert.equal(before[0].physical_start_reserved, 1);
  return {client, execution, before, stored, requestId,
    cancelOptions: () => ({cancelId: 'fixture-cancel-1', expectedRevision: stored()[0].revision,
      attemptId: 'fixture-attempt-1'})};
}
