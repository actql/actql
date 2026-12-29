// The registered machine contracts own Python DTOs as well as JS/Native DTOs.
import {readFile, writeFile} from 'node:fs/promises';
import {fileURLToPath} from 'node:url';
import {join, resolve} from 'node:path';
import {project} from './generate-client-publication-wire.mjs';
import {pythonStructuralValidatorSource, pythonResponseValidatorSource} from './python-client-wire-codec.mjs';
import {responseRules, requestResponseRules} from './generate-native-client-wire.mjs';
import {checkReportRules} from './client-check-report-rules.mjs';
import {projectClientHostOptionalFields} from './generate-client-host-wire.mjs';
import {checkpointAnswerContract} from './checkpoint-answer-wire.mjs';
import {checkpointAnswerPythonSource} from './checkpoint-answer-wire-python.mjs';
import {readCheckReasonCatalog, type CheckReasonCatalog} from './check-reason-catalog.mjs';
import {clientSourceFormats, checkpointLimits, checkpointCandidateLimits, resultDescriptionLimits}
  from '../packages/client-wire/index.mjs';

type Schema = ReturnType<typeof project>;
type Schemas = Readonly<Record<string, Schema>>;
type Registry = Parameters<typeof projectClientHostOptionalFields>[0] &
  Parameters<typeof checkpointAnswerContract>[0] & Parameters<typeof responseRules>[0] &
  Parameters<typeof requestResponseRules>[0] & Parameters<typeof checkReportRules>[0] &
  Readonly<{version: unknown}>;
type Protocol = Parameters<typeof checkpointAnswerContract>[1] & Readonly<{
  artifact_schemas: Readonly<Record<string, unknown>>;
  schemas: Readonly<{canonical_value_contract: Readonly<{$defs: Readonly<{value_contract: unknown}>}>}>;
  artifact_schema_cids: Readonly<{check_outcome: string}>;
}>;
type Publication = Readonly<{schemas: Readonly<Record<string, unknown>>}>;

const root = fileURLToPath(new URL('../', import.meta.url));

// The Python facade keeps the DTOs for the full contract. Its runtime codec
// uses a subset of named schemas for remote request and response validation.
const pythonTypingOnlySchemas = new Set([
  'submitted_intent', 'installed_effect_continuation', 'request_cancellation',
  'resource_listing', 'resource_inspection', 'resource_peek', 'submit_preparation_error',
  'result_description', 'owner_ref', 'owner_cursor', 'owner_observations',
]);

function pythonClientContract(registry: Registry, protocol: Protocol, publication: Publication, reasons: CheckReasonCatalog) {
  if (registry.version !== 'actql-client-host/0.1') throw Error('InvalidPythonClientContract');
  const schemas = Object.fromEntries(Object.entries(registry.schemas).map(([name, schema]) => [name, project(schema)]));
  for (const name of ['run_state', 'check_outcome']) schemas[name] = project(protocol.artifact_schemas[name]);
  schemas.value_contract = project(protocol.schemas.canonical_value_contract.$defs.value_contract);
  for (const name of ['delivery_attempt', 'delivery_record']) schemas[name] = project(publication.schemas[name]);
  schemas.result_delivery_receipt = project(protocol.artifact_schemas.result_delivery_receipt);
  const runtimeSchemas = Object.fromEntries(
    Object.entries(schemas).filter(([name]) => !pythonTypingOnlySchemas.has(name)));
  return {schemas, reportRules: checkReportRules(registry), runtime: {
    operations: registry.operations,
    request_optional_fields: projectClientHostOptionalFields(registry), schemas: runtimeSchemas,
    source_formats: clientSourceFormats, checkpoint_limits: checkpointLimits,
    checkpoint_candidate_limits: checkpointCandidateLimits,
    result_description_limits: resultDescriptionLimits,
    response_rules: responseRules(registry), request_response_rules: requestResponseRules(registry, runtimeSchemas),
    check_outcome_schema_cid: protocol.artifact_schema_cids.check_outcome,
    reasons: {entries: reasons.entries.map(({code, presentation}) => ({
      code,
      presentation: {
        ...(presentation.default && {default: {english: presentation.default.english}}),
        variants: presentation.variants.map(({when, english}) => ({when, english})),
      },
    }))},
  }};
}

export function pythonTypes(schemas: Schemas) {
  const declarations: string[] = [];
  const identifier = (value: string) => value.split(/[^a-zA-Z0-9]+/u).filter(Boolean)
    .map(part => part[0].toUpperCase() + part.slice(1)).join('');
  const roots = new Set(Object.keys(schemas).map(identifier));
  if (roots.size !== Object.keys(schemas).length) throw Error('ConflictingPythonRootTypes');
  const nested = new Set();
  const nestedName = (path: string) => {
    let name = path;
    let suffix = 1;
    while (roots.has(name) || nested.has(name)) {
      name = path + 'Field' + (suffix === 1 ? '' : suffix);
      suffix += 1;
    }
    nested.add(name);
    return name;
  };
  const literal = (value: unknown) => value === true ? 'True' : value === false ? 'False' :
    value === null ? 'None' : JSON.stringify(value);
  function type(schema: Schema, path: string, root = false): string {
    if (schema.$ref) return identifier(schema.$ref);
    if (schema.oneOf) return schema.oneOf.map((rule, index) => type(rule, path + index)).join(' | ');
    if (Object.hasOwn(schema, 'const')) return schema.const === null ? 'None' : `Literal[${literal(schema.const)}]`;
    if (schema.enum) return `Literal[${schema.enum.map(literal).join(', ')}]`;
    if (schema.type === 'string') return 'str';
    if (schema.type === 'number') return 'int | float';
    if (schema.type === 'integer') return 'int';
    if (schema.type === 'boolean') return 'bool';
    if (schema.type === 'array') return `list[${type(schema.items!, path + 'Item')}]`;
    if (schema.type === 'object') {
      if (!schema.properties) return `dict[str, ${typeof schema.additionalProperties === 'object'
        ? type(schema.additionalProperties, path + 'Value') : 'Any'}]`;
      const name = root ? path : nestedName(path);
      const fields = Object.entries(schema.properties).map(([key, value]) =>
        `${JSON.stringify(key)}: ${schema.required?.includes(key) ? 'Required' : 'NotRequired'}[${type(value, name + identifier(key))}]`);
      declarations.push(`${name} = TypedDict(${JSON.stringify(name)}, {${fields.join(', ')}}, total=False)`);
      return name;
    }
    return 'Any';
  }
  for (const [name, schema] of Object.entries(schemas)) {
    const alias = identifier(name);
    const result = type(schema, alias, true);
    if (result !== alias) declarations.push(`${alias} = ${result}`);
  }
  // Quoted annotations allow schema references to later DTO declarations.
  return '# Generated from registered ActQL contracts; do not edit.\n' +
    'from __future__ import annotations\nfrom typing import Any, Literal, NotRequired, Required, TypedDict\n\n' +
    declarations.map(line => line.replace(/(Required|NotRequired)\[([^\n]*?)\](?=, "|\}, total)/gu,
      (_, wrapper, expression) => `${wrapper}[${JSON.stringify(expression)}]`)).join('\n\n') + '\n';
}

function hostHttpSubmissionRefusals(source: string) {
  const table = /^let host_http_submission_refusals : FixedArray\[\(String, Int32, String\)\] = \[\s*\n([\s\S]*?)^\]/mu.exec(source);
  if (!table) throw Error('MissingHostHttpSubmissionRefusals');
  return table[1].trim().split('\n').map(line => {
    const rule = /^\s*\("([a-z-]+)", ([45][0-9]{2}), "([A-Za-z][A-Za-z0-9_]{0,79})"\),\s*$/u.exec(line);
    if (!rule) throw Error('InvalidHostHttpSubmissionRefusal');
    const [, operation, status, code] = rule;
    return [operation, Number(status), code];
  });
}

async function main() {
  const args = process.argv.slice(2);
  if (args.length !== 1 || !['--write', '--check'].includes(args[0])) throw Error('Usage: generate-python-client-wire.mjs --write|--check');
  const read = async <T,>(path: string): Promise<T> => JSON.parse(await readFile(join(root, path), 'utf8'));
  const registry = await read<Registry>('spec/contracts/actql-client-host.json');
  const protocol = await read<Protocol>('spec/contracts/actql-protocol-schemas.json');
  const contract = pythonClientContract(registry,
    protocol, await read<Publication>('spec/contracts/actql-run-publication.json'),
    readCheckReasonCatalog());
  const httpSubmissionRefusals = hostHttpSubmissionRefusals(await readFile(join(root, 'src/client_sdk/http_response.mbt'), 'utf8'));
  const outputs = {'_contract.json': JSON.stringify({...contract.runtime, http_submission_refusals: httpSubmissionRefusals}, null, 2) + '\n', '_types.pyi': pythonTypes(contract.schemas),
    '_wire_codec.py': pythonStructuralValidatorSource() + pythonResponseValidatorSource(contract.reportRules),
    '_checkpoint_answer_codec.py': checkpointAnswerPythonSource(checkpointAnswerContract(registry, protocol))};
  for (const [file, content] of Object.entries(outputs)) {
    const path = join(root, 'packages/python-sdk/src/actql_sdk', file);
    if (args[0] === '--write') await writeFile(path, content);
    else if (await readFile(path, 'utf8') !== content) throw Error(`StalePythonClientContract:${file}`);
  }
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) await main();
