import {lstatSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {parseDocument} from 'yaml';
import type {ConnectorManifestEntry} from './connector-manifest-selection.mjs';

const handlerFields = {
  Create: ['site_version', 'originals', 'target', 'admit', 'declaration', 'publish_mappings'],
  SavedMutation: ['profile_fields', 'admit', 'declaration', 'delivery'],
  PublishedMutation: ['admits_writes', 'declaration', 'delivery'],
  LinkedMutation: ['select_source', 'site_reference', 'check_publication'],
} as const;

const linkedOriginalFields = {
  publication: ['mapping', 'declaration', 'delivery'],
  source: ['authentication', 'declaration', 'delivery'],
} as const;

type EffectHandler = {
  mode: keyof typeof handlerFields;
  package: string;
  bindings: Record<string, string>;
  siteFields?: string[];
  writeFields?: string[];
  original?: keyof typeof linkedOriginalFields;
};
export type HttpEffectOperation = {
  name: string;
  mappingKind: string;
  resource?: string;
  implementation: string;
  handler?: EffectHandler;
};

const identifier = (value: unknown): value is string =>
  typeof value === 'string' && /^[a-z][a-z0-9_]*$/.test(value);
const operationName = (value: unknown): value is string =>
  typeof value === 'string' && /^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)*$/.test(value);
const record = (value: unknown): value is Record<string, unknown> =>
  value !== null && typeof value === 'object' && !Array.isArray(value);
const only = (value: Record<string, unknown>, keys: readonly string[]) =>
  Object.keys(value).every(key => keys.includes(key));
const hasPackage = (path: string, name: string) =>
  lstatSync(join(dirname(path), name, 'moon.pkg'), {throwIfNoEntry: false})?.isFile() === true;

export function httpEffectBindingReference(value: unknown, defaultPackage: string) {
  if (typeof value !== 'string') return undefined;
  const parts = value.split('.');
  const [packageName, symbol] = parts.length === 1 ? [defaultPackage, parts[0]] : parts;
  return parts.length <= 2 && identifier(packageName) && identifier(symbol) ? {packageName, symbol} : undefined;
}

export function readHttpEffectOperations(value: unknown, wire: string, path: string, connector: string): HttpEffectOperation[] {
  const invalid = () => new Error(`Invalid shared HTTP Effect operations: ${path}`);
  // JSON.parse accepts repeated object keys. Check the original before
  // treating operation names and bindings as a closed inventory.
  if (parseDocument(wire, {uniqueKeys: true}).errors.length > 0 ||
      !identifier(connector) || !record(value) || Object.keys(value).length === 0) throw invalid();

  const operations: HttpEffectOperation[] = [];
  for (const name of Object.keys(value).sort()) {
    const operation = value[name];
    if (!operationName(name) || !record(operation) ||
        !['create', 'update', 'delete', 'upsert', 'command'].includes(operation.mappingKind as string) ||
        (operation.resource !== undefined && !identifier(operation.resource))) throw invalid();
    const mappingKind = operation.mappingKind as string;
    const resource = operation.resource as string | undefined;
    if (operations.some(existing => existing.mappingKind === mappingKind &&
        (existing.resource === undefined || resource === undefined || existing.resource === resource))) throw invalid();
    const {mappingKind: _, resource: __, ...handler} = operation;
    if (Object.hasOwn(handler, 'implementation')) {
      if (!only(handler, ['implementation']) || !operationName(handler.implementation)) throw invalid();
      operations.push({name, mappingKind, resource, implementation: handler.implementation});
      continue;
    }
    if (!only(handler, ['mode', 'package', 'bindings', 'siteFields', 'original', 'writeFields']) ||
        typeof handler.mode !== 'string' || !Object.hasOwn(handlerFields, handler.mode) ||
        !identifier(handler.package) || !record(handler.bindings)) throw invalid();
    const mode = handler.mode as keyof typeof handlerFields;
    if (handler.original !== undefined && (mode !== 'LinkedMutation' ||
        (handler.original !== 'source' && handler.original !== 'publication'))) throw invalid();
    const original = mode === 'LinkedMutation' ? handler.original === 'source' ? 'source' : 'publication' : undefined;
    const {bindings, siteFields, writeFields} = handler;
    if (writeFields !== undefined && (mode !== 'PublishedMutation' || !Array.isArray(writeFields) ||
        writeFields.length === 0 || !writeFields.every(field => typeof field === 'string' &&
          /^[a-z][A-Za-z0-9]*$/.test(field) &&
          !['version', 'connectorId', 'accountConfigurationWire', 'siteProfilePath', 'publicationPath'].includes(field)) ||
        new Set(writeFields).size !== writeFields.length)) throw invalid();
    const command = mode === 'PublishedMutation' && Object.hasOwn(bindings, 'credential_command');
    const kindSelector = mode === 'PublishedMutation' && Object.hasOwn(bindings, 'supports_kind');
    const observesPreparation = mode === 'PublishedMutation' && Object.hasOwn(bindings, 'preparation_observation');
    const admitsTarget = mode === 'PublishedMutation' && Object.hasOwn(bindings, 'admit_target');
    const fields = [...handlerFields[mode], ...(original === undefined ? [] : linkedOriginalFields[original]),
      ...(admitsTarget ? ['admit_target'] : []), ...(command ? ['credential_command'] : []),
      ...(kindSelector ? ['supports_kind'] : []), ...(observesPreparation ? ['preparation_observation'] : [])];
    const defaultPackage = handler.package;
    if (!only(bindings, fields) || !fields.every(field => {
      const reference = httpEffectBindingReference(bindings[field], defaultPackage);
      return reference !== undefined && hasPackage(path, reference.packageName);
    })) throw invalid();
    if (mode === 'Create' ? mappingKind !== 'create' || !Array.isArray(siteFields) ||
        siteFields.length === 0 || !siteFields.every(field =>
          typeof field === 'string' && /^[A-Za-z_][A-Za-z0-9_]*$/.test(field)) ||
        new Set(siteFields).size !== siteFields.length : siteFields !== undefined) throw invalid();
    operations.push({name, mappingKind, resource, implementation: name,
      handler: {mode, package: handler.package, bindings: bindings as Record<string, string>,
        siteFields: siteFields as string[] | undefined,
        writeFields: writeFields as string[] | undefined, original}});
  }
  // Profile restoration happens before a Mapping exists. Only bindings used
  // after that selection may differ between implementations of one profile.
  let profile: string | undefined;
  for (const {handler} of operations) {
    if (!handler) continue;
    const shared = Object.keys(handler.bindings).sort()
      .filter(field => !['target', 'delivery', 'supports_kind', 'credential_command', 'admit_target', 'mapping'].includes(field) &&
        !(handler.mode === 'Create' && field === 'admit'))
      .map(field => [field, httpEffectBindingReference(handler.bindings[field], handler.package)]);
    const original = JSON.stringify([handler.mode, handler.original, handler.siteFields,
      handler.writeFields ?? ['writes'], shared]);
    profile ??= original;
    if (original !== profile) throw invalid();
  }
  for (const operation of operations) {
    const implementation = operations.find(candidate => candidate.name === operation.implementation)?.handler;
    if (implementation === undefined || (implementation.mode === 'Create' && operation.mappingKind !== 'create')) {
      throw invalid();
    }
  }
  return operations;
}

export function renderHttpEffectRegistry(selection: readonly ConnectorManifestEntry[]) {
  const imports = [
    '  "actql/actql/client_local_host" @local,',
    '  "actql/actql/check_environment" @environment,',
    '  "actql/actql/client_row_source_host" @rows,',
    '  "actql/actql/connectors_builtin/http_sources",',
    '  "actql/actql/decode_core" @decode,',
    '  "actql/actql/connector_sdk/installed_effect",',
    '  "actql/actql/connector_io" @http,',
  ];
  const packageAliases = new Map<string, string>();
  const declarations: string[] = [];
  const entries: string[] = [];
  const literal = JSON.stringify;
  for (const {name, httpEffectOperations: operations} of selection) {
    if (operations === undefined) continue;
    const symbol = (operation: string) => name + '_effect_' +
      operations.findIndex(candidate => candidate.name === operation);
    for (const {name: operation, handler} of operations) {
      if (handler === undefined) continue;
      declarations.push('///|',
        `let ${symbol(operation)} : InstalledHttpEffectRegistration = ${handler.mode}({`);
      if (handler.siteFields !== undefined) {
        declarations.push(`  site_fields: ${literal(handler.siteFields)},`,
          `  connection: HttpsAuthorityAndSiteFields(${literal(handler.siteFields)}),`);
      }
      if (handler.mode === 'SavedMutation' || handler.mode === 'PublishedMutation') {
        declarations.push(`  source_profile: @http_sources.installed_http_source_profile_version(${literal(name)}),`);
      }
      const renderBinding = (field: string, indent: string, optional = false) => {
        const {packageName, symbol: member} = httpEffectBindingReference(handler.bindings[field], handler.package)!;
        const path = `actql/actql/connectors/${name}/${packageName}`;
        let alias = packageAliases.get(path);
        if (alias === undefined) {
          alias = `effect_binding_${packageAliases.size}`;
          packageAliases.set(path, alias);
          imports.push(`  "${path}" @${alias},`);
        }
        const reference = `@${alias}.${member}`;
        declarations.push(`${indent}${field}: ${optional ? `Some(${reference})` : reference},`);
      };
      for (const field of handlerFields[handler.mode]) renderBinding(field, '  ');
      if (handler.mode === 'PublishedMutation') {
        declarations.push(`  write_fields: ${literal(handler.writeFields ?? ['writes'])},`);
        if (handler.bindings.supports_kind === undefined) declarations.push('  supports_kind: None,');
        else renderBinding('supports_kind', '  ', true);
        if (handler.bindings.credential_command === undefined) declarations.push('  credential_command: None,');
        else renderBinding('credential_command', '  ', true);
        if (handler.bindings.preparation_observation === undefined) declarations.push('  preparation_observation: None,');
        else renderBinding('preparation_observation', '  ', true);
        if (handler.bindings.admit_target === undefined) declarations.push('  admit_target: None,');
        else renderBinding('admit_target', '  ', true);
      }
      if (handler.original !== undefined) {
        const original = handler.original === 'source' ? 'Source' : 'Publication';
        declarations.push(`  original: ${original}({`);
        for (const field of linkedOriginalFields[handler.original]) renderBinding(field, '    ');
        declarations.push('  }),');
      }
      declarations.push('})', '');
    }
    entries.push(`  (${literal(name)}, [`);
    for (const operation of operations) {
      entries.push('    {', `      name: ${literal(operation.name)},`,
        `      mapping_kind: ${literal(operation.mappingKind)},`,
        `      resource: ${operation.resource === undefined ? 'None' : `Some(${literal(operation.resource)})`},`,
        `      handler: ${symbol(operation.implementation)},`, '    },');
    }
    entries.push('  ]),');
  }
  const header = '// Generated from HTTP Effect declarations.';
  return {
    registry: [header, '', ...declarations, '///|',
      'let installed_http_effect_operations : Map[String, Array[InstalledHttpEffectOperation]] = Map([',
      ...entries, '])', ''].join('\n'),
    manifest: [header, 'supported_targets = "+js+wasm+native"', '', 'import {', ...imports, '}', ''].join('\n'),
  };
}
