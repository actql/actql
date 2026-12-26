import {createHash} from 'node:crypto';
import {canonicalJson} from '@actql/sdk/host-port';

export type FixtureSourceDeclaration = Readonly<{
  catalog: string;
  manifest_entry: string;
  evidence_schemas: readonly string[];
  evidence_capabilities: readonly string[];
  view_bodies: readonly string[];
  contracts: readonly string[];
  command_bodies?: readonly string[];
}>;
type FixtureEnvironment = Record<string, unknown>;
const memberFields = [
  'command_contracts', 'connector_capabilities', 'connector_catalogs', 'contract_registry',
  'mapping_contracts', 'model_task_contracts', 'schema_snapshots', 'source_views',
] as const;

const encode = (value: unknown) => canonicalJson(value, {dataKeys: true});
const cid = (value: unknown) => 'sha256:' + createHash('sha256').update(encode(value)).digest('hex');

function ordered(values: unknown[]) {
  return values.map(value => ({value, cid: cid(value)}))
    .sort((left, right) => left.cid < right.cid ? -1 : left.cid > right.cid ? 1 : 0)
    .map(entry => entry.value);
}

function fixtureWire(body: FixtureEnvironment) {
  const evidenceCid = cid(body);
  return {wire: encode({...body, evidence_bundle_cid: evidenceCid}), evidenceCid};
}

export function sourceFixtureLookupPolicy(baseWire: string, lookupExecution: object): string {
  const {evidence_bundle_cid: ignored, ...body} = JSON.parse(baseWire) as FixtureEnvironment & {
    host_policy_profile: object;
  };
  body.host_policy_profile = {...body.host_policy_profile, lookup_execution: lookupExecution};
  return fixtureWire(body).wire;
}

// Assemble authored fixture data. The actual adopted Host validates this wire.
export function declaredSourceFixtureEnvironment(baseWire: string, declaration: FixtureSourceDeclaration,
  mappings: readonly string[] = []) {
  const {evidence_bundle_cid: ignored, ...base} = JSON.parse(baseWire) as FixtureEnvironment;
  const members = (wires: readonly string[]) => ordered(wires.map(wire => JSON.parse(wire) as unknown));
  const commands = declaration.command_bodies ?? [];
  return fixtureWire({
    ...base,
    connector_catalogs: [JSON.parse(declaration.catalog)],
    connector_capabilities: members(declaration.evidence_capabilities),
    contract_registry: members(declaration.contracts),
    schema_snapshots: members(declaration.evidence_schemas),
    source_views: members(declaration.view_bodies),
    connector_manifest: {version: 'actql-connectors/0.1', connectors: [JSON.parse(declaration.manifest_entry)]},
    ...(commands.length === 0 ? {} : {command_contracts: members(commands)}),
    ...(mappings.length === 0 ? {} : {mapping_contracts: members(mappings)}),
  });
}

export function combineSourceFixtureEnvironments(baseWire: string, ...wires: readonly string[]): string {
  const {evidence_bundle_cid: ignored, ...base} = JSON.parse(baseWire) as FixtureEnvironment;
  const sources = wires.map(wire => JSON.parse(wire) as FixtureEnvironment & {
    connector_manifest?: {connectors: unknown[]};
  });
  const collect = (values: unknown[]) => ordered([...new Map(values.map(value => [cid(value), value])).values()]);
  for (const field of memberFields) {
    base[field] = collect(sources.flatMap(source => source[field] as unknown[] ?? []));
  }
  const connectors = collect(sources.flatMap(source => source.connector_manifest?.connectors ?? []));
  if (connectors.length > 0) base.connector_manifest = {version: 'actql-connectors/0.1', connectors};
  return fixtureWire(base).wire;
}
