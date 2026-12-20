import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {connect} from '@actql/node';
import type {createInstalledConnectorTable} from '@actql/local-node';
import type {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';

// No Provider is selected. The shared installation owns its connector
// registrations, including when it has no Sources or Effects.
export async function runInstalledConnectorTableAcceptance({
  connect: connectClient, createInstalledConnectorTable: createTable, openInstalledRemoteHttpHost: openHttp,
  directory, program,
}: {
  connect: typeof connect;
  createInstalledConnectorTable: typeof createInstalledConnectorTable;
  openInstalledRemoteHttpHost: typeof openInstalledRemoteHttpHost;
  directory: string;
  program: string;
}) {
  let loaderCalls = 0;
  const callerTable = createTable([{name: 'fixture', registration: 'fixture', revision: 'fixture/0.1',
    source: {profileVersion: 'actql-installed-fixture-source/0.1',
      async load() { loaderCalls++; throw new Error('UnselectedConnectorLoaded'); },
    },
  }]);
  const options = (name: string) => ({mode: 'local' as const, owner: 'local' as const, durability: 'durable' as const,
    installation: {directory: join(directory, name)}});
  const configuration = options('first');
  const withCallerTable = {...configuration.installation, connectorTable: callerTable};
  const withForgedTable = {...configuration.installation, connectorTable: {...callerTable}};
  const clients = [];
  try {
    const first = await connectClient(configuration); clients.push(first);
    const sibling = await connectClient(configuration); clients.push(sibling);
    // A supported table handle and a lookalike are both obsolete as Host inputs.
    for (const installation of [withCallerTable, withForgedTable]) {
      await assert.rejects(connectClient({...configuration, installation}),
        {code: 'ClientExecutionProfileUnsupported'});
    }
    const other = await connectClient(options('other')); clients.push(other);
    const empty = await connectClient(options('empty')); clients.push(empty);
    const submissionRef = first.newSubmission({nonce: 'table-original'});
    const original = await first.startSource(program, {format: 'json', submissionRef});
    assert.equal((await original.wait()).status, 'succeeded');
    await first.close();
    assert.deepEqual(await (await sibling.attach(original.ref)).result('answer').all(),
      [{id: 1}, {id: 2}]);
    for (const client of [other, empty]) {
      const execution = await client.startSource(program, {format: 'json'});
      assert.equal((await execution.wait()).status, 'succeeded');
      assert.deepEqual(await execution.result('answer').all(), [{id: 1}, {id: 2}]);
    }
    const httpDirectory = join(directory, 'http');
    const account = await readFile(join(httpDirectory, 'source/account.json'));
    const https = {directory: httpDirectory, authenticate: () => 'operator',
      authorization: {principal: 'operator', connection: 'cli', realization: 'source-free-values',
        currentAccount: (principal: string) => principal === 'operator' ? account : undefined}};
    for (const connectorTable of [callerTable, {...callerTable}]) {
      const withDeprecatedOption = {...https, connectorTable};
      await assert.rejects(openHttp(withDeprecatedOption), {message: 'InvalidInstalledRemoteHost'});
    }
    const http = await openHttp(https);
    await http.close();
    assert.equal(loaderCalls, 0);
    return {sameInstallationShared: true, callerTableRefused: true,
      separateRoots: true, emptyInventoryValues: true, explicitHttpStartup: true, loaderCalls};
  } finally {
    for (const client of clients.reverse()) await client.close();
  }
}
