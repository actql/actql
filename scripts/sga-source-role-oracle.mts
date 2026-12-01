// Test-only projection of frozen authored source syntax. This never invokes a
// parser/compiler/runtime, transforms a submitted request, or edits JSON data.
// Only the installed FieldRef/OutputName positions change their notation.
export const sgaRoleFixtureFamilies = new Set([
  'graph-match-source-input', 'graph-traverse-path-source-input',
  'graph-traverse-source-input', 'graph-reach-source-input',
  'graph-shortest-source-input', 'subgraph-source-input',
  'graph-delta-source-input', 'graph-delta-json-source',
]);
export function sgaRoleSourceOracle(text: string) {
  const quoted = (value: string) => '`' + value + '`';
  return text.replace(/\b(id|field|weight): (['"])([^'"]+)\2/giu,
    (_all: string, key: string, _quote: string, value: string) => key + ': ' + quoted(value))
    .replace(/\b(fields): \[([^\]]*)\]/giu, (_all: string, key: string, fields: string) =>
      key + ': [' + fields.replace(/['"]([^'"]+)['"]/gu,
        (_field: string, value: string) => quoted(value)) + ']')
    .replace(/(\bbindings:\s*\{)([^}]*)(\})/giu, (_all: string, head: string, fields: string, tail: string) =>
      head + fields.replace(/((?:`[^`]+`|\w+): )(['"])([^'"]+)\2/gu,
        (_binding: string, key: string, _quote: string, value: string) => key + quoted(value)) + tail);
}
