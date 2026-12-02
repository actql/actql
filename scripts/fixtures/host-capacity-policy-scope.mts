import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {userInfo} from 'node:os';
import {join} from 'node:path';

const hash = (bytes: string | Uint8Array) => 'sha256:' + createHash('sha256').update(bytes).digest('hex');

export async function installedScope(directory: string) {
  const [account, adoption, selection] = await Promise.all([
    readFile(join(directory, 'state', 'account.json')),
    readFile(join(directory, 'state', 'journal-custody.json')),
    readFile(join(directory, 'source', 'sdk-read.json'), 'utf8'),
  ]);
  assert.equal(JSON.parse(adoption.toString('utf8')).version, 'actql-native-local-journal-custody/0.1');
  const {principal, connection} = JSON.parse(selection);
  assert.equal(principal, userInfo().username);
  return hash(JSON.stringify({account_configuration_cid: hash(account), adoption_cid: hash(adoption),
    connection, principal, version: 'actql-native-local-authority-scope/0.1'}));
}
