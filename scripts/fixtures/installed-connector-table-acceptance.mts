import assert from 'node:assert/strict';
import {generateKeyPairSync} from 'node:crypto';
import {readdir} from 'node:fs/promises';
import {join} from 'node:path';
import {userInfo} from 'node:os';
import type {Client} from '@actql/sdk';
import type {InstalledConnectorEntry} from '@actql/local-node';

type TableClient = Pick<Client, 'newSubmission' | 'startSource' | 'attach' | 'close'>;
type TablePorts<Table extends object> = {
  connect(options: {
    mode: 'local'; owner: 'local'; durability: 'durable';
    installation: {directory: string; authorization: Record<string, unknown>; connectorTable: NoInfer<Table>};
  }): Promise<TableClient>;
  createInstalledConnectorTable(entries: readonly InstalledConnectorEntry[]): Table;
  openInstalledRemoteHttpHost(options: {
    directory: string; authenticate: () => string; connectorTable: NoInfer<Table>;
  }): Promise<{close(): Promise<unknown>}>;
  directory: string;
  program: string;
};

// Used unchanged by source and real packed consumers. No provider is selected.
export async function runInstalledConnectorTableAcceptance<Table extends object>({connect,
  createInstalledConnectorTable, openInstalledRemoteHttpHost, directory, program}: TablePorts<Table>) {
  let loaderCalls = 0;
  const entry = {name: 'fixture', source: {
    profileVersion: 'actql-installed-fixture-source/0.1',
    load() {loaderCalls++; throw new Error('UnselectedConnectorLoaded');},
  }};
  const firstTable = createInstalledConnectorTable([entry]);
  const otherTable = createInstalledConnectorTable([entry]);
  const emptyTable = createInstalledConnectorTable([]);
  const keys = generateKeyPairSync('ed25519');
  const authorization = {
    accountConfiguration: JSON.stringify({version: 'actql-execution-account-config/0.1',
      account_id: 'table-fixture', entries: [{entry_id: 'host-read', outcome: 'allow',
        principal: {any_of: [userInfo().username]},
        connection: {any_of: ['actql-remote-host']},
        resource: {any_of: ['result/answer', 'run']},
        operation: {any_of: ['read']}, exclusions: []},
      {entry_id: 'values', outcome: 'allow',
        principal: {all: true}, connection: {all: true}, resource: {all: true},
        operation: {any_of: ['write']}, exclusions: []}]}),
    reviewers: [{keyId: 'reviewer', reviewerId: 'reviewer', principalId: userInfo().username,
      publicKey: keys.publicKey.export({type: 'spki', format: 'pem'})}],
    hostKey: {keyId: 'host', privateKey: keys.privateKey.export({type: 'pkcs8', format: 'pem'})},
  };
  const configuration: Parameters<typeof connect>[0] = {mode: 'local', owner: 'local', durability: 'durable',
    installation: {directory: join(directory, 'first'), authorization,
      connectorTable: firstTable}};
  const emptyConfiguration = {...configuration, installation: {
    ...configuration.installation, directory: join(directory, 'empty'), connectorTable: emptyTable}};
  const clients: TableClient[] = [];
  const expectedRows = [{id: 1}, {id: 2}];
  async function reopenSavedResult(input: Parameters<typeof connect>[0], client: TableClient, ref: Parameters<Client['attach']>[0]) {
    const result = (await client.attach(ref)).result('answer');
    const {columns} = await result.describe();
    assert.deepEqual(await result.all(), expectedRows);
    await client.close();
    const reopened = await connect(input); clients.push(reopened);
    const retained = (await reopened.attach(ref)).result('answer');
    assert.deepEqual((await retained.describe()).columns, columns);
    assert.deepEqual(await retained.all(), expectedRows);
    const files = await readdir(input.installation.directory, {recursive: true});
    assert.deepEqual(files.filter(name => name.endsWith('.sqlite3')), [join('state', 'client.sqlite3')]);
  }
  try {
    const first = await connect(configuration); clients.push(first);
    const sibling = await connect(configuration); clients.push(sibling);
    await assert.rejects(connect({...configuration, installation: {
      ...configuration.installation, connectorTable: otherTable}}),
    {message: 'InstalledHostConfigurationMismatch'});
    await assert.rejects(connect({...configuration, installation: {
      ...configuration.installation, connectorTable: {...firstTable}}}),
    {code: 'InvalidInstalledConnectorTable'});
    const other = await connect({...configuration, installation: {
      ...configuration.installation, directory: join(directory, 'other'),
      connectorTable: otherTable}}); clients.push(other);
    const empty = await connect(emptyConfiguration); clients.push(empty);
    const submissionRef = first.newSubmission({nonce: 'table-original'});
    const original = await first.startSource(program, {format: 'json', submissionRef});
    assert.equal((await original.wait()).status, 'succeeded');
    await first.close();
    await reopenSavedResult(configuration, sibling, original.ref);
    const otherRun = await other.startSource(program, {format: 'json'});
    assert.equal((await otherRun.wait()).status, 'succeeded');
    assert.deepEqual(await otherRun.result('answer').all(), expectedRows);
    const emptyRun = await empty.startSource(program, {format: 'json'});
    assert.equal((await emptyRun.wait()).status, 'succeeded');
    await reopenSavedResult(emptyConfiguration, empty, emptyRun.ref);
    assert.equal(loaderCalls, 0);
    await assert.rejects(openInstalledRemoteHttpHost({
      directory: join(directory, 'http-forged'), authenticate: () => userInfo().username,
      connectorTable: {...emptyTable}}), {code: 'InvalidInstalledConnectorTable'});
    const http = await openInstalledRemoteHttpHost({directory: join(directory, 'http'),
      authenticate: () => userInfo().username, connectorTable: emptyTable});
    await http.close();
    return {sameHandleShared: true, otherHandleRefused: true,
      separateRoots: true, emptyTableValues: true, explicitHttpStartup: true, loaderCalls};
  } finally {
    for (const client of clients.reverse()) await client.close();
  }
}
