import {readFile} from 'node:fs/promises';
import {declaredSourceFixtureEnvironment} from '../../../../scripts/fixtures/declared-source-environment.mjs';
import declaration from './notion-users-read-declaration.fixture.json' with {type: 'json'};

export async function notionUsersEnvironment() {
  const base = await readFile(new URL('../../../../spec/local-check-environment.json', import.meta.url), 'utf8');
  return declaredSourceFixtureEnvironment(base.trimEnd(), declaration).wire;
}
