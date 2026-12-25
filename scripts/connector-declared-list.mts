import {readFileSync, writeFileSync} from 'node:fs';

const primitives = {
  string: 'StringType',
  boolean: 'BooleanType',
  number: 'NumberType',
  integer: 'Signed64Type',
  timestamp: 'TimestampType',
} as const;

type Column = {name: string; type: keyof typeof primitives; nullable: boolean} &
  ({at: string[]} | {derived: true});
type Pair = [string, string];
type ListRead = {method: 'GET'; path: string; fixed?: Pair[]} & (
  {sizeParameter?: string; pageSize?: undefined} |
  {pageSize: {parameter: string; limit: number}; versionHeader: {name: string; value: string}}
);
type ListPagination = {items: string[]; itemsOptional?: true} & (
  {kind: 'single'} |
  {kind: 'cursor'; next: string[]; parameter: string; flag?: string[];
    token?: 'present-nonempty' | 'present-empty-ends'; pageLimit?: number}
);
type Definition = {
  version: 'actql-rest-connector/0.1';
  resource: string;
  operation: string;
  read: ListRead;
  pagination: ListPagination;
  fields: Column[];
  uniqueKey: string;
  envelopeFields?: string[];
  errors?: Pair[];
  resourceKind?: string;
  targetVersion?: string;
  errorPrefix?: string;
  duplicateError?: string;
};

const installationKeys = ['resourceKind', 'targetVersion', 'errorPrefix', 'duplicateError'] as const;

const identifier = /^[A-Za-z][A-Za-z0-9_]*$/u;
const fixedPath = /^\/(?:[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)*\/)*[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)*$/u;
const listSegmentPath = /^\/(?:[a-zA-Z0-9_-]+\/)+\{id\}(?:\/[a-zA-Z0-9_-]+)+$/u;
const text = (value: unknown): value is string =>
  typeof value === 'string' && value.length > 0 && !/[^\x21-\x7e]/u.test(value);
const path = (value: unknown): value is string[] => Array.isArray(value) &&
  value.length > 0 && value.every(key => text(key) && identifier.test(key));

function fields(value: unknown, required: readonly string[], optional: readonly string[] = []): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value) &&
    required.every(name => Object.hasOwn(value, name)) &&
    Object.keys(value).every(name => required.includes(name) || optional.includes(name));
}

function uniquePairs(value: unknown): value is Pair[] {
  if (!Array.isArray(value)) return false;
  const keys = new Set<string>();
  for (const pair of value) {
    if (!Array.isArray(pair) || pair.length !== 2 || !text(pair[0]) || !text(pair[1]) || keys.has(pair[0])) return false;
    keys.add(pair[0]);
  }
  return true;
}

function sizeParameter(read: ListRead): string | undefined {
  return read.pageSize?.parameter ?? ('sizeParameter' in read ? read.sizeParameter : undefined);
}

function admittedRead(read: unknown): read is ListRead {
  if (!(fields(read, ['method', 'path'], ['sizeParameter', 'fixed']) ||
    fields(read, ['method', 'path', 'pageSize', 'versionHeader'], ['fixed'])) ||
    read.method !== 'GET' || !text(read.path) || !(fixedPath.test(read.path) || listSegmentPath.test(read.path)) ||
    (Object.hasOwn(read, 'fixed') && !uniquePairs(read.fixed))) return false;
  if (Object.hasOwn(read, 'sizeParameter')) return text(read.sizeParameter) && identifier.test(read.sizeParameter);
  if (!Object.hasOwn(read, 'pageSize')) return true;
  const {pageSize, versionHeader} = read;
  return fields(pageSize, ['parameter', 'limit']) && text(pageSize.parameter) && identifier.test(pageSize.parameter) &&
    typeof pageSize.limit === 'number' && Number.isSafeInteger(pageSize.limit) && pageSize.limit > 0 &&
    pageSize.limit <= 2147483647 &&
    fields(versionHeader, ['name', 'value']) && text(versionHeader.name) && text(versionHeader.value);
}

function admittedPagination(pagination: unknown): pagination is ListPagination {
  if (fields(pagination, ['kind', 'items'], ['itemsOptional']) && pagination.kind === 'single') {
    return path(pagination.items) && (!Object.hasOwn(pagination, 'itemsOptional') || pagination.itemsOptional === true);
  }
  return fields(pagination, ['kind', 'items', 'next', 'parameter'], ['flag', 'itemsOptional', 'token', 'pageLimit']) &&
    pagination.kind === 'cursor' && path(pagination.items) && path(pagination.next) &&
    (!Object.hasOwn(pagination, 'itemsOptional') || pagination.itemsOptional === true) &&
    (!Object.hasOwn(pagination, 'flag') || (path(pagination.flag) && !Object.hasOwn(pagination, 'token'))) &&
    (!Object.hasOwn(pagination, 'token') || pagination.token === 'present-nonempty' || pagination.token === 'present-empty-ends') &&
    (!Object.hasOwn(pagination, 'pageLimit') || typeof pagination.pageLimit === 'number' &&
      Number.isSafeInteger(pagination.pageLimit) && pagination.pageLimit > 0 && pagination.pageLimit <= 2147483647) &&
    text(pagination.parameter) && identifier.test(pagination.parameter);
}

function admitted(definition: unknown): definition is Definition {
  if (!fields(definition, ['version', 'resource', 'operation', 'read', 'pagination', 'fields', 'uniqueKey'],
    [...installationKeys, 'errors', 'envelopeFields'])) return false;
  const {read, pagination, fields: columns, uniqueKey} = definition;
  const metadata = installationKeys.filter(key => Object.hasOwn(definition, key));
  if (definition.version !== 'actql-rest-connector/0.1' ||
      ![definition.resource, definition.operation, uniqueKey].every(text) ||
      (metadata.length !== 0 && (metadata.length !== installationKeys.length ||
        !metadata.every(key => text(definition[key])))) ||
      (Object.hasOwn(definition, 'errors') && !uniquePairs(definition.errors)) ||
      (Object.hasOwn(definition, 'envelopeFields') && (!path(definition.envelopeFields) ||
        new Set(definition.envelopeFields).size !== definition.envelopeFields.length)) ||
      !admittedRead(read) ||
      !admittedPagination(pagination) ||
      !Array.isArray(columns) || columns.length === 0) return false;
  const size = sizeParameter(read);
  const cursor = pagination.kind === 'cursor' ? pagination.parameter : undefined;
  if ((size === undefined) !== (cursor === undefined) ||
      cursor !== undefined && cursor === size ||
      read.pageSize !== undefined && pagination.kind === 'cursor' && pagination.pageLimit !== undefined ||
      read.fixed?.some(([name]) => !identifier.test(name) || name === size || name === cursor)) return false;
  const seen = new Set<string>();
  let keyAdmitted = false;
  for (const column of columns) {
    if (!(fields(column, ['name', 'type', 'nullable', 'at']) && path(column.at) ||
      fields(column, ['name', 'type', 'nullable', 'derived']) && column.derived === true) ||
      !text(column.name) || !identifier.test(column.name) || seen.has(column.name) ||
      !text(column.type) || !Object.hasOwn(primitives, column.type) || typeof column.nullable !== 'boolean') return false;
    seen.add(column.name);
    if (column.name === uniqueKey && !column.nullable && column.type === 'string' && 'at' in column) keyAdmitted = true;
  }
  return keyAdmitted;
}

export function admitDeclaredList(original: unknown): Definition {
  if (!admitted(original)) throw new Error('InvalidDeclaredListSourceDefinition');
  return original;
}

// The declaration selects original fields or a typed projection supplied by
// the caller. It cannot supply an expression, callback, or credential.
export function renderDeclaredList(value: unknown, functionName: string): string {
  if (!identifier.test(functionName)) throw new Error('InvalidDeclaredListSourceDefinition');
  const original = admitDeclaredList(value);
  const quoted = (value: string) => JSON.stringify(value);
  const array = (value: readonly string[]) => '[' + value.map(quoted).join(', ') + ']';
  const pair = ([name, value]: Pair) => `(${quoted(name)}, ${quoted(value)})`;
  const {pagination} = original;
  const [beforeSegment, afterSegment] = original.read.path.split('{id}');
  const requestPath = afterSegment === undefined ? quoted(beforeSegment) :
    `${quoted(beforeSegment)} + encoded_segment + ${quoted(afterSegment)}`;
  const hooks = original.fields.filter(field => 'derived' in field);
  const cursor = pagination.kind === 'single' ? 'Single' :
    pagination.flag !== undefined ? `FlaggedToken(flag_at=${array(pagination.flag)}, token_at=${array(pagination.next)})` :
    pagination.token !== undefined ? `PresentTokenAt(${array(pagination.next)}, empty_ends=${pagination.token === 'present-empty-ends'})` :
    `TokenAt(${array(pagination.next)})`;
  const someText = (value: string | undefined) => value === undefined ? 'None' : `Some(${quoted(value)})`;
  const pageLimit = original.read.pageSize?.limit ?? (pagination.kind === 'cursor' ? pagination.pageLimit : undefined);
  const withInstallation = original.resourceKind !== undefined;
  return [
    '// Generated by connector-declared-list.mjs. Edit the connector definition.',
    '',
    '///|',
    `fn ${functionName}(`,
    ...(afterSegment === undefined ? [] : ['  encoded_segment : String,']),
    ...hooks.map(field => `  project_${field.name} : @list.ColumnProjection,`),
    '  check_row~ : @list.RowCheck? = None,',
    ')' + (withInstallation ? ' -> (@list.ListSpec[Unit], String, String, String, String) {' : ' -> @list.ListSpec[Unit] {'),
    '  let spec : @list.ListSpec[Unit] = {',
    `    resource: ${quoted(original.resource)},`,
    '    request: {',
    `      path: ${requestPath},`,
    `      operation: ${quoted(original.operation)},`,
    ...(original.read.fixed?.length ? [
      '      fixed: [',
      ...original.read.fixed.flatMap(value => {
        const line = `        ${pair(value)},`;
        if (line.length <= 80) return [line];
        return ['        (', `          ${quoted(value[0])}, ${quoted(value[1])},`, '        ),'];
      }),
      '      ],',
    ] : ['      fixed: [],']),
    `      size_arg: ${someText(sizeParameter(original.read))},`,
    `      cursor_arg: ${someText(pagination.kind === 'cursor' ? pagination.parameter : undefined)},`,
    '    },',
    `    rows_at: ${pagination.itemsOptional ? 'MissingIsEmpty' : 'Required'}(${array(pagination.items)}),`,
    `    cursor: ${cursor},`,
    '    columns: [',
    ...original.fields.map(field => {
      const constructor = 'at' in field ? 'column' : 'derived_column';
      const source = 'at' in field ? array(field.at) : `project_${field.name}`;
      return `      @list.${constructor}(${quoted(field.name)}, ${primitives[field.type]}, ${source}${field.nullable ? '' : ', nullable=false'}),`;
    }),
    '    ],',
    `    unique_key: Some(${quoted(original.uniqueKey)}),`,
    `    errors: Map([${(original.errors ?? []).map(pair).join(', ')}]),`,
    `    envelope_fields: ${original.envelopeFields === undefined ? 'None' : `Some(${array(original.envelopeFields)})`},`,
    '    check_page: None,',
    '    check_row,',
    '  }',
    ...(withInstallation ? [
      `  let resource_kind = ${quoted(original.resourceKind!)}`,
      `  let target_version = ${quoted(original.targetVersion!)}`,
      `  let error_prefix = ${quoted(original.errorPrefix!)}`,
      `  let duplicate_error = ${quoted(original.duplicateError!)}`,
      '  (spec, resource_kind, target_version, error_prefix, duplicate_error)',
    ] : ['  spec']),
    '}',
    ...(pageLimit === undefined ? [] : [
      '',
      '///|',
      `let ${functionName}_page_limit : Int32 = ${pageLimit}`,
    ]),
    ...('versionHeader' in original.read ? [
      '',
      '///|',
      `let ${functionName}_version_header : (String, String) = (`,
      `  ${quoted(original.read.versionHeader.name)}, ${quoted(original.read.versionHeader.value)},`,
      ')',
    ] : []),
    '',
  ].join('\n');
}

export function checkDeclaredList(
  input: string, output: string, name: string, write: boolean, format: (source: string) => string,
) {
  const generated = format(renderDeclaredList(JSON.parse(readFileSync(input, 'utf8')), name));
  if (write) writeFileSync(output, generated);
  else if (readFileSync(output, 'utf8') !== generated) throw new Error(`StaleDeclaredList: ${output}`);
}

// The caller supplies any admitted path segment and dynamic query values.
export function checkDeclaredReadRequests(input: string, output: string, write: boolean, portable = false) {
  const original: unknown = JSON.parse(readFileSync(input, 'utf8'));
  const invalid = () => new Error(`InvalidDeclaredReadRequests: ${input}`);
  if (original === null || typeof original !== 'object' || Array.isArray(original) ||
      Object.keys(original).length === 0) throw invalid();
  const methods = {GET: 'Get', POST: 'Post'} as const;
  const segmentPath = /^\/(?:[A-Za-z0-9_-]+\/)+\{id\}(?::[A-Za-z][A-Za-z0-9]*)?(?:\/[A-Za-z0-9_-]+)*$/u;
  const functions = Object.entries(original).map(([name, request]) => {
    if (!/^[a-z][a-z0-9_]*$/u.test(name) ||
        !fields(request, ['method', 'path', 'query', 'queryInPath'], ['parameters']) ||
        (request.method !== 'GET' && request.method !== 'POST') ||
        typeof request.path !== 'string' ||
        !(fixedPath.test(request.path) || segmentPath.test(request.path)) ||
        typeof request.queryInPath !== 'boolean' || !Array.isArray(request.query) ||
        (Object.hasOwn(request, 'parameters') && (!Array.isArray(request.parameters) || request.queryInPath))) throw invalid();
    const names = new Set<string>();
    const query: [string, string][] = request.query.map(pair => {
      if (!Array.isArray(pair) || pair.length !== 2 || !text(pair[0]) ||
          !identifier.test(pair[0]) || names.has(pair[0]) || !text(pair[1])) throw invalid();
      names.add(pair[0]);
      return [pair[0], pair[1]];
    });
    const parameters = (Array.isArray(request.parameters) ? request.parameters : []).map(parameter => {
      if (!fields(parameter, ['name', 'optional']) || !text(parameter.name) ||
          !identifier.test(parameter.name) || names.has(parameter.name) ||
          typeof parameter.optional !== 'boolean') throw invalid();
      names.add(parameter.name);
      return {name: parameter.name, optional: parameter.optional};
    });
    const hasSegment = segmentPath.test(request.path);
    const [prefix, suffix = ''] = request.path.split('{id}');
    const querySuffix = request.queryInPath && query.length
      ? '?' + query.map(([key, value]) => key + '=' + encodeURIComponent(value)).join('&')
      : '';
    const pairs = request.queryInPath ? [] : query;
    const returnTypes = ['@http.Method', 'String', 'Array[(String, String)]'];
    const result = `(${returnTypes.join(', ')})`;
    const args = [...(hasSegment ? ['id : String'] : []),
      ...parameters.map(({optional}, index) => `parameter_${index} : String${optional ? '?' : ''}`)];
    const declaration = portable ? 'pub fn' : 'fn';
    let definition = `${declaration} ${name}_http_read(${args.join(', ')}) -> ${result} {`;
    if (definition.length > 80) {
      definition = args.length === 0
        ? `${declaration} ${name}_http_read() -> (\n${returnTypes.map(type => `  ${type},\n`).join('')}) {`
        : `${declaration} ${name}_http_read(\n${args.map(arg => `  ${arg},\n`).join('')}) -> ${result} {`;
    }
    const path = hasSegment ? 'prefix + id + suffix' : 'prefix + suffix';
    const literals = [
      `  let prefix = ${JSON.stringify(prefix)}`,
      `  let suffix = ${JSON.stringify(portable ? suffix : suffix + querySuffix)}`,
    ];
    const portablePath = portable ? [
      '///|',
      `pub fn ${name}_http_read_path(${hasSegment ? 'id : String' : ''}) -> String {`,
      ...literals,
      `  ${path}`,
      '}',
      '',
    ] : [];
    const targetQuery = portable && querySuffix.length > 0;
    const requestPath = portable ? `${name}_http_read_path(${hasSegment ? 'id' : ''})`
      + (targetQuery ? ' + query_suffix' : '') : path;
    return [
      ...portablePath,
      '///|',
      definition,
      ...(portable ? [] : literals),
      ...(targetQuery ? [`  let query_suffix = ${JSON.stringify(querySuffix)}`] : []),
      ...pairs.map(([, value], index) => `  let value_${index} = ${JSON.stringify(value)}`),
      `  let query = [${pairs.map(([key], index) => `(${JSON.stringify(key)}, value_${index})`).join(', ')}]`,
      ...parameters.flatMap(({name, optional}, index) => optional ? [
        `  if parameter_${index} is Some(value) {`,
        `    query.push((${JSON.stringify(name)}, value))`,
        '  }',
      ] : [`  query.push((${JSON.stringify(name)}, parameter_${index}))`]),
      `  (${methods[request.method]}, ${requestPath}, query)`,
      '}',
    ].join('\n');
  });
  const generated = '// Generated by connector-declared-list.mjs. Edit the connector definition.\n\n' +
    functions.join('\n\n') + '\n';
  if (write) writeFileSync(output, generated);
  else if (readFileSync(output, 'utf8') !== generated) throw new Error(`StaleDeclaredReadRequests: ${output}`);
}
