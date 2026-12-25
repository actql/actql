// A selection names Connectors, not a promise that each has every role.
// Read the selected declaration once. The existing role checkers own admission.
import {existsSync, readFileSync, readdirSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';

import type {UncheckedComputeManifest} from './connector-compute-bundles.mjs';

type JsonObject = Record<string, unknown>;
type NodeContribution = {module: string; export: string};
export type ConnectorDeclarations = {
  compute?: UncheckedComputeManifest;
  managedCompute?: true;
  node?: NodeContribution;
  host?: {installation: JsonObject};
  portableAcquisitionPackage?: string;
  portableReadRequestsPackage?: string;
  moonbitData?: {package: string; declarations: Record<string, string>; original: string[]};
};
export type ConnectorManifestEntry = ConnectorDeclarations & {name: string; path: string};

export const connectorBundleFilename = 'connector-bundle.json';

const identifier = (value: unknown): value is string => typeof value === 'string' && /^[a-z][a-z0-9_]*$/.test(value);
const symbol = (value: unknown): value is string => typeof value === 'string' && /^[A-Za-z_]\w*$/.test(value);
const record = (value: unknown): value is JsonObject =>
  value !== null && typeof value === 'object' && !Array.isArray(value);
const hasOnly = (value: JsonObject, keys: readonly string[]) => Object.keys(value).every(key => keys.includes(key));

function nodeRole(value: unknown, role: string, path: string) {
  if (value === undefined) return undefined;
  if (!record(value) || !hasOnly(value, ['node']) || !record(value.node)) {
    throw new Error(`Invalid Host bundle manifest (${role} keys): ${path}`);
  }
  return value.node;
}

function effectRole(value: unknown, path: string) {
  if (record(value) && Object.hasOwn(value, 'moonbit')) {
    if (!hasOnly(value, ['moonbit']) || !record(value.moonbit) ||
        !hasOnly(value.moonbit, ['profileVersion', 'ports'])) {
      throw new Error(`Invalid Host bundle manifest (effect keys): ${path}`);
    }
    return {compiled: value.moonbit};
  }
  const node = nodeRole(value, 'effect', path);
  if (node && Object.hasOwn(node, 'compiled')) {
    throw new Error(`Invalid Host bundle manifest (effect keys): ${path}`);
  }
  return node;
}

export function readConnectorBundle(path: string): ConnectorDeclarations {
  const value: unknown = JSON.parse(readFileSync(path, 'utf8'));
  if (!record(value) || !hasOnly(value, ['compute', 'installation', 'acquisition', 'effect', 'moonbitData', 'portableReadRequestsPackage'])) {
    throw new Error(`Invalid Connector bundle manifest: ${path}`);
  }
  const result: ConnectorDeclarations = {};
  if (value.compute !== undefined) {
    if (!record(value.compute) || !hasOnly(value.compute, ['moonbit', 'node', 'managed']) ||
        (value.compute.moonbit !== undefined && !record(value.compute.moonbit)) ||
        (Object.hasOwn(value.compute, 'managed') && (value.compute.managed !== true ||
          value.compute.moonbit !== undefined || value.compute.node !== undefined))) {
      throw new Error(`Invalid Compute bundle manifest: ${path}`);
    }
    if (value.compute.moonbit !== undefined) {
      result.compute = value.compute.moonbit as unknown as UncheckedComputeManifest;
    }
    if (value.compute.managed === true) result.managedCompute = true;
    const entry = value.compute.node;
    if (entry !== undefined) {
      if (!record(entry) || !hasOnly(entry, ['module', 'export']) ||
          typeof entry.module !== 'string' || !symbol(entry.export)) {
        throw new Error(`Invalid Node bundle manifest: ${path}`);
      }
      result.node = {module: entry.module, export: entry.export};
    }
  }
  let acquisition = value.acquisition;
  if (record(acquisition) && Object.hasOwn(acquisition, 'moonbitPackage')) {
    const {moonbitPackage, ...roles} = acquisition;
    if (!identifier(moonbitPackage) || (!record(roles.node) && !record(roles.moonbit))) {
      throw new Error(`Invalid portable Source package: ${path}`);
    }
    result.portableAcquisitionPackage = moonbitPackage;
    acquisition = roles;
  }
  let commonSourceProfile: string | undefined;
  let source: JsonObject | undefined;
  if (record(acquisition) && Object.hasOwn(acquisition, 'moonbit')) {
    const compiled = acquisition.moonbit;
    if (!hasOnly(acquisition, ['moonbit', 'node']) || !record(compiled) ||
        !hasOnly(compiled, ['profileVersion']) ||
        typeof compiled.profileVersion !== 'string' ||
        !/^actql-installed-[a-z0-9-]+\/0\.1$/.test(compiled.profileVersion)) {
      throw new Error(`Invalid shared Source profile: ${path}`);
    }
    commonSourceProfile = compiled.profileVersion;
    if (acquisition.node !== undefined) {
      source = nodeRole({node: acquisition.node}, 'source publication', path);
    }
  } else {
    source = nodeRole(acquisition, 'source', path);
  }
  const effect = effectRole(value.effect, path);
  const installation = value.installation;
  if (installation !== undefined || source !== undefined || effect !== undefined || commonSourceProfile !== undefined) {
    if (!record(installation) || Object.hasOwn(installation, 'source') || Object.hasOwn(installation, 'effect') ||
        Object.hasOwn(installation, 'commonSourceProfile')) {
      throw new Error(`Invalid Host bundle manifest (keys): ${path}`);
    }
    result.host = {installation: {
      ...installation,
      ...(source === undefined ? {} : {source}),
      ...(commonSourceProfile === undefined ? {} : {commonSourceProfile}),
      ...(effect === undefined ? {} : {effect}),
    }};
  }
  if (value.portableReadRequestsPackage !== undefined) {
    if (!identifier(value.portableReadRequestsPackage) || result.host === undefined ||
        !Array.isArray(result.host.installation.assets) ||
        !result.host.installation.assets.includes(`src/connectors/${basename(dirname(path))}/read-requests.json`)) {
      throw new Error(`Invalid portable read request package: ${path}`);
    }
    result.portableReadRequestsPackage = value.portableReadRequestsPackage;
  }
  if (value.moonbitData !== undefined) {
    const selected = value.moonbitData;
    const invalid = () => new Error("Invalid portable connector data declaration: " + path);
    if (result.host === undefined || !record(selected) || !hasOnly(selected, ['package', 'declarations', 'original']) ||
        !identifier(selected.package) || !record(selected.declarations)) throw invalid();
    const entries = Object.entries(selected.declarations);
    if (entries.length === 0 || !entries.every(([name, file]) =>
      identifier(name) && typeof file === 'string' && /^[a-z][a-z0-9_-]*\.json$/.test(file))) throw invalid();
    const original = selected.original ?? [];
    if (!Array.isArray(original) || new Set(original).size !== original.length ||
        !original.every(name => identifier(name) && Object.hasOwn(selected.declarations as JsonObject, name))) throw invalid();
    result.moonbitData = {package: selected.package,
      declarations: Object.fromEntries(entries) as Record<string, string>, original};
  }
  if (Object.keys(result).length === 0) throw new Error(`Missing Connector roles: ${path}`);
  return result;
}

export function connectorManifestSelection(root: string, {names}: {names?: readonly string[]} = {}) {
  if (names !== undefined && (!Array.isArray(names) ||
      new Set(names).size !== names.length || !names.every(identifier))) {
    throw new Error('Invalid explicit Connector composition');
  }
  const entries: ConnectorManifestEntry[] = [];
  for (const name of readdirSync(join(root, 'src/connectors')).sort()) {
    if (names !== undefined && !names.includes(name)) continue;
    const path = join(root, 'src/connectors', name, connectorBundleFilename);
    if (!existsSync(path)) continue;
    if (!identifier(name)) throw new Error('Invalid Connector manifest name');
    entries.push(Object.freeze({name, path, ...readConnectorBundle(path)}));
  }
  if (names !== undefined && entries.length !== names.length) {
    throw new Error('Missing selected Connector manifest');
  }
  return Object.freeze(entries);
}
