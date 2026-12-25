import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';

export async function nativeRemoteConnectionArguments({directory, endpoint, token, certificate, key}: {
  directory: string; endpoint: string; token: string; certificate: string; key: string;
}) {
  await writeFile(join(directory, 'native-connection.json'),
    JSON.stringify({mode: 'remote', owner: 'remote', consentRefs: [], runners: []}));
  await writeFile(join(directory, 'native-token.txt'), `${token}\n`, {mode: 0o600});
  return ['--endpoint', endpoint,
    '--connection-root', directory, '--connection-file', 'native-connection.json',
    '--token-root', directory, '--token-file', 'native-token.txt',
    '--http-library', process.platform === 'darwin' ? '/usr/lib/libcurl.4.dylib' : 'libcurl.so.4',
    '--ca', certificate, '--cert', certificate, '--key', key];
}
