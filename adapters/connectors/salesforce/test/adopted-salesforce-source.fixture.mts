import {once} from 'node:events';
import {createServer, type ServerOptions} from 'node:https';
import {connect} from '@actql/node';
import {openInstalledRemoteHttpHost} from '@actql/local-node/http-host';

export const salesforceLocalPackage = new URL('./', import.meta.resolve('@actql/local-node'));
export const salesforceCommonRuntimeUrl = new URL(import.meta.resolve('@actql/local-node/runtime'));
export const salesforceProviderRuntimeUrl = new URL(
  '_build/js/release/build/connectors/salesforce/host_node/host_node.js', salesforceLocalPackage);
export const salesforceSourceRealization = 'salesforce-acquired';

type HostOptions = Parameters<typeof openInstalledRemoteHttpHost>[0];
export async function openAdoptedSalesforceHttps(options: HostOptions, tls: ServerOptions) {
  const host = await openInstalledRemoteHttpHost(options);
  const server = createServer(tls, host.handler);
  let closed = false;
  const close = async () => {
    if (closed) return;
    if (server.listening) {
      const stopped = once(server, 'close');
      server.close();
      server.closeAllConnections();
      await stopped;
    }
    await host.close();
    closed = true;
  };
  try {
    const listening = once(server, 'listening');
    server.listen(0, '127.0.0.1');
    await listening;
    const address = server.address();
    if (address === null || typeof address === 'string') throw new Error('Expected Salesforce HTTPS listener');
    const endpoint = `https://127.0.0.1:${address.port}/`;
    return {endpoint, close, client: (token: string) => connect({mode: 'remote', endpoint, token, durability: 'durable'})};
  } catch (cause) {
    await close();
    throw cause;
  }
}

// A Program reading the declared Number(15,2) `Amount__c` through the scan,
// filter and select acquisition chain.
export const numberProgram = JSON.stringify({version: 'actql/0.1',
  id: 'salesforce-number', stages: [
    {id: 'acquire',
      inputs: {remote: {connector: 'crm-main', resource: 'Test_Record__c'}},
      steps: [{filter: "Id <> 'none'", as: 'filtered'},
        {select: ['Id', 'Amount__c'], as: 'captured'}],
      results: {r: {from: 'captured', fields: ['Id', 'Amount__c']}}},
    {id: 'compute',
      inputs: {x: {result: {stage: 'acquire', result: 'r'}}},
      steps: [{select: ['Id', 'Amount__c'], as: 'out'}],
      results: {r: {from: 'out', fields: ['Id', 'Amount__c']}}},
  ],
  results: {records: {from: {stage: 'compute', result: 'r'}}}});
