// A selection names Connectors, not a promise that each has every role.
// Read the selected declaration once. The existing role checkers own admission.
import {existsSync, readFileSync, readdirSync} from 'node:fs';
import {basename, dirname, join} from 'node:path';

import type {UncheckedComputeManifest} from './connector-compute-bundles.mjs';
import {readHttpEffectOperations, type HttpEffectOperation} from './connector-http-effect-operations.mjs';

type JsonObject = Record<string, unknown>;
type NodeContribution = {module: string; export: string};
type InstalledConnection = {kind: 'site' | 'profilePair' | 'httpsAuthority'; fields: string[]};
export type MoonHttpSource = {
  package: string;
  factory: string;
  kind: 'read' | 'pages' | 'list' | 'rest';
  origin?: {kind: 'default' | 'fixed'; member: string};
  projectProfileParameters?: string;
  siteFields: string[];
  connection?: InstalledConnection;
  keylessResource?: string;
  selectedFiles?: string;
  publication?: string;
  profilePublication?: string;
  publicationProfileFields?: string[];
  listAssets: {input: string; name: string; output: string}[];
};
export type ConnectorDeclarations = {
  compute?: UncheckedComputeManifest;
  managedCompute?: true;
  node?: NodeContribution;
  host?: {installation: JsonObject};
  portableAcquisitionPackage?: string;
  portableReadRequestsPackage?: string;
  moonHttpSource?: MoonHttpSource;
  httpEffectOperations?: HttpEffectOperation[];
  httpEffectProfileVersion?: string;
  restDefinition?: string;
  moonbitData?: {package: string; declarations: Record<string, string>; original: string[]};
};
export type ConnectorManifestEntry = ConnectorDeclarations & {name: string; path: string};

export const connectorBundleFilename = 'connector-bundle.json';

const identifier = (value: unknown): value is string => typeof value === 'string' && /^[a-z][a-z0-9_]*$/.test(value);
const symbol = (value: unknown): value is string => typeof value === 'string' && /^[A-Za-z_]\w*$/.test(value);
const record = (value: unknown): value is JsonObject =>
  value !== null && typeof value === 'object' && !Array.isArray(value);
const hasOnly = (value: JsonObject, keys: readonly string[]) => Object.keys(value).every(key => keys.includes(key));

function sourceFieldNames(value: unknown): value is string[] {
  return Array.isArray(value) && new Set(value).size === value.length && value.every(symbol);
}

function moonHttpSource(value: unknown, path: string): MoonHttpSource {
  const invalid = () => new Error(`Invalid shared HTTP Source registration: ${path}`);
  if (!record(value) || !hasOnly(value, [
    'package', 'factory', 'definition', 'kind', 'origin', 'siteFields', 'connection',
    'keylessResource', 'selectedFiles', 'listAssets', 'projectProfileParameters', 'publication', 'profilePublication',
    'publicationProfileFields',
  ]) || !identifier(value.package) ||
    (value.kind !== 'read' && value.kind !== 'pages' && value.kind !== 'list' && value.kind !== 'rest') ||
    (value.projectProfileParameters !== undefined && !identifier(value.projectProfileParameters)) ||
    (value.publication !== undefined && value.profilePublication !== undefined) ||
    (value.publication !== undefined && !identifier(value.publication)) ||
    (value.profilePublication !== undefined && !identifier(value.profilePublication)) ||
    (value.publicationProfileFields !== undefined &&
      (value.profilePublication === undefined || !sourceFieldNames(value.publicationProfileFields))) ||
    (value.selectedFiles !== undefined && !identifier(value.selectedFiles)) ||
    (value.keylessResource !== undefined && !identifier(value.keylessResource))) throw invalid();
  const factory = value.kind === 'rest' ? value.definition : value.factory;
  const ignoredMember = value.kind === 'rest' ? 'factory' : 'definition';
  if (!identifier(factory) || Object.hasOwn(value, ignoredMember)) throw invalid();
  if (value.kind === 'rest' && !hasOnly(value, ['package', 'kind', 'definition'])) throw invalid();
  let origin: MoonHttpSource['origin'];
  if (value.origin !== undefined) {
    const selection = value.origin;
    if (!record(selection) || !hasOnly(selection, ['kind', 'member']) ||
      (selection.kind !== 'default' && selection.kind !== 'fixed') || !identifier(selection.member)) throw invalid();
    origin = {kind: selection.kind, member: selection.member};
  }
  const siteFields = value.siteFields === undefined ? [] : value.siteFields;
  if (!sourceFieldNames(siteFields)) throw invalid();
  const connection = value.connection;
  if (connection !== undefined && (!record(connection) || !hasOnly(connection, ['kind', 'fields']) ||
    !sourceFieldNames(connection.fields) ||
    (connection.kind === 'site' ? connection.fields.length !== 1 :
      connection.kind === 'profilePair' ? connection.fields.length !== 2 :
      connection.kind !== 'httpsAuthority' || connection.fields.length === 0) ||
    (connection.kind !== 'profilePair' && !connection.fields.every(name => siteFields.includes(name))))) throw invalid();
  const listAssets = value.listAssets === undefined ? [] : value.listAssets;
  if (!Array.isArray(listAssets) || !listAssets.every(item => record(item) &&
    hasOnly(item, ['input', 'name', 'output']) && typeof item.input === 'string' &&
    /^[a-z][a-z0-9_-]*\.json$/u.test(item.input) && identifier(item.name) && identifier(item.output))) throw invalid();
  return {
    package: value.package, factory, kind: value.kind,
    siteFields, listAssets,
    ...(origin === undefined ? {} : {origin}),
    ...(value.projectProfileParameters === undefined ? {} : {projectProfileParameters: value.projectProfileParameters}),
    ...(value.selectedFiles === undefined ? {} : {selectedFiles: value.selectedFiles}),
    ...(value.publication === undefined ? {} : {publication: value.publication}),
    ...(value.profilePublication === undefined ? {} : {profilePublication: value.profilePublication}),
    ...(value.publicationProfileFields === undefined ? {} : {publicationProfileFields: value.publicationProfileFields}),
    ...(value.keylessResource === undefined ? {} : {keylessResource: value.keylessResource}),
    ...(connection === undefined ? {} : {connection: connection as InstalledConnection}),
  };
}

export function sharedSourceProfile(name: string) {
  return `actql-installed-${name.replaceAll('_', '-')}-source/0.1`;
}

function nodeRole(value: unknown, role: string, path: string) {
  if (value === undefined) return undefined;
  if (!record(value) || !hasOnly(value, ['node']) || !record(value.node)) {
    throw new Error(`Invalid Host bundle manifest (${role} keys): ${path}`);
  }
  return value.node;
}

function effectRole(value: unknown, path: string) {
  if (record(value) && hasOnly(value, ['profileVersion']) && typeof value.profileVersion === 'string') {
    return undefined;
  }
  if (record(value) && Object.hasOwn(value, 'moonbit')) {
    if (!hasOnly(value, ['moonbit']) || !record(value.moonbit) ||
        !hasOnly(value.moonbit, ['profileVersion', 'publication'])) {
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
  const wire = readFileSync(path, 'utf8');
  const value: unknown = JSON.parse(wire);
  if (!record(value) || !hasOnly(value, ['compute', 'installation', 'acquisition', 'effect', 'moonbitData', 'portableReadRequestsPackage'])) {
    throw new Error(`Invalid Connector bundle manifest: ${path}`);
  }
  const id = basename(dirname(path));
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
    if (!hasOnly(acquisition, ['moonbit', 'node']) || !identifier(id)) {
      throw new Error(`Invalid shared Source profile: ${path}`);
    }
    result.moonHttpSource = moonHttpSource(acquisition.moonbit, path);
    commonSourceProfile = sharedSourceProfile(id);
    if (acquisition.node !== undefined) {
      source = nodeRole({node: acquisition.node}, 'source publication', path);
      if (source !== undefined && source.profileVersion === undefined) {
        source = {...source, profileVersion: commonSourceProfile};
      }
      // The Node Effect Capture role still selects its original adapter
      // through the package inventory. The MoonBit registry owns ordinary reads.
      if (source?.effectCapture !== undefined) commonSourceProfile = undefined;
    }
  } else if (record(acquisition) && hasOnly(acquisition, ['profileVersion']) &&
      typeof acquisition.profileVersion === 'string') {
    commonSourceProfile = acquisition.profileVersion;
  } else {
    source = nodeRole(acquisition, 'source', path);
  }
  let effectDeclaration = value.effect;
  if (record(effectDeclaration) && Object.hasOwn(effectDeclaration, 'operations')) {
    const {operations, profileVersion, ...roles} = effectDeclaration;
    result.httpEffectOperations = readHttpEffectOperations(operations, wire, path, id);
    if (profileVersion !== undefined) {
      if (profileVersion !== `actql-installed-${id.replaceAll('_', '-')}-effect/0.1` ||
          Object.keys(roles).length !== 0) {
        throw new Error(`Invalid shared HTTP Effect profile: ${path}`);
      }
      result.httpEffectProfileVersion = profileVersion;
      effectDeclaration = undefined;
    } else {
      effectDeclaration = roles;
    }
  }
  const effect = effectRole(effectDeclaration, path);
  const commonEffectProfile = result.httpEffectProfileVersion ??
    (record(effectDeclaration) && typeof effectDeclaration.profileVersion === 'string'
      ? effectDeclaration.profileVersion : undefined);
  const installation = value.installation;
  if (result.moonHttpSource !== undefined && (!record(installation) ||
      (installation.registration !== undefined && installation.registration !== id) ||
      (installation.revision !== undefined && installation.revision !== `${id}/0.1`))) {
    throw new Error(`Shared Source registration is derived from the Connector id: ${path}`);
  }
  if (installation !== undefined || source !== undefined || effect !== undefined || commonSourceProfile !== undefined ||
      commonEffectProfile !== undefined) {
    if (!record(installation) || Object.hasOwn(installation, 'source') || Object.hasOwn(installation, 'effect') ||
        Object.hasOwn(installation, 'commonSourceProfile') || Object.hasOwn(installation, 'commonEffectProfile')) {
      throw new Error(`Invalid Host bundle manifest (keys): ${path}`);
    }
    result.host = {installation: {
      ...installation,
      ...(result.moonHttpSource === undefined ? {} : {
        registration: id, revision: `${id}/0.1`,
      }),
      ...(source === undefined ? {} : {source}),
      ...(commonSourceProfile === undefined ? {} : {commonSourceProfile}),
      ...(commonEffectProfile === undefined ? {} : {commonEffectProfile}),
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
    const definition = join(dirname(path), 'connector.json');
    if (!existsSync(path) && !existsSync(definition)) continue;
    if (!identifier(name)) throw new Error('Invalid Connector manifest name');
    entries.push(Object.freeze(existsSync(path) ? {name, path, ...readConnectorBundle(path)} :
      {name, path: definition, restDefinition: definition}));
  }
  if (names !== undefined && entries.length !== names.length) {
    throw new Error('Missing selected Connector manifest');
  }
  return Object.freeze(entries);
}
