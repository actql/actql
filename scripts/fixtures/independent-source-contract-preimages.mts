import {createHash} from 'node:crypto';
import {readFileSync} from 'node:fs';

// These source-contract tests keep their own encoder so the checked product
// cannot regenerate its expected preimages.
export function canonicalPreimage(value: unknown): string {
  if (Array.isArray(value)) return `[${value.map(canonicalPreimage).join(',')}]`;
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  const fields = value as Record<string, unknown>;
  return `{${Object.keys(fields).sort().map(key => `${JSON.stringify(key)}:${canonicalPreimage(fields[key])}`).join(',')}}`;
}

export function preimageSha256(value: string | Uint8Array): string {
  return createHash('sha256').update(value).digest('hex');
}

export function preimageCid(value: string | Uint8Array): string {
  return 'sha256:' + preimageSha256(value);
}

export function readPreimageFixture<Fixture = unknown>(path: string): Fixture {
  return JSON.parse(readFileSync(path, 'utf8')) as Fixture;
}

export type GrammarPreimage = Record<string, unknown> & {
  grammar_manifest_cid: string;
  query_text_rules_sha256: string;
  expression_contract_cid: string;
  source_grammar_cid: string;
};

export type ExpressionPreimage<Value> = {value: Value; preimage: string; cid: string};
