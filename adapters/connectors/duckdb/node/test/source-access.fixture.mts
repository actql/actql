import {createAuthorizationGate} from '../../../../host-common/authorization-gate.mjs';

type GateOptions = NonNullable<Parameters<typeof createAuthorizationGate>[0]>;
const runtime: GateOptions['runtime'] = await import(new URL(
  '../../../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href);

const all = Object.freeze({all: true});
export const fixtureSourceAccess = Object.freeze({
  authorization: createAuthorizationGate({
    runtime,
    context: {principal: 'local-user', contextCid: 'sha256:' + 'd'.repeat(64)},
    configuration: JSON.stringify({
      version: 'actql-execution-account-config/0.1',
      account_id: 'local-account',
      entries: [{entry_id: 'allow-all', outcome: 'allow', principal: all,
        connection: all, resource: all, operation: all, exclusions: []}],
    }),
  }),
});
