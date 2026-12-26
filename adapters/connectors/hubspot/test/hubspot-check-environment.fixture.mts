import {readFile} from 'node:fs/promises';
import {declaredSourceFixtureEnvironment, type FixtureSourceDeclaration}
  from '../../../../scripts/fixtures/declared-source-environment.mjs';

export async function hubSpotCheckEnvironment(local: URL, shape: 'standard' | 'wide' | 'approval' = 'standard') {
  const [wire, base] = await Promise.all([
    readFile(new URL('./hubspot-read-declaration.fixture.json', import.meta.url), 'utf8'),
    readFile(new URL('spec/local-check-environment.json', local), 'utf8'),
  ]);
  const declarations = JSON.parse(wire) as Record<typeof shape, FixtureSourceDeclaration>;
  return declaredSourceFixtureEnvironment(base.trimEnd(), declarations[shape]).wire;
}
