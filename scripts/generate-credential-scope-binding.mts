// Keep the transport binding aligned with the Common credential Owner.
import {readFileSync, writeFileSync} from 'node:fs';
import {join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

const repository = fileURLToPath(new URL('../', import.meta.url));
const credentialAdmissionPath = 'src/connector_io/credential_admission.mbt';
const credentialHeadersPath = 'adapters/host-common/credential-http-reserved.generated.mts';

export function checkCredentialHeaderBinding(root = repository, write = false) {
  const source = readFileSync(join(root, credentialAdmissionPath), 'utf8');
  const branch = /^pub fn reserved_credential_header\(name : String\) -> Bool \{\n  match name \{\n([\s\S]+?) => true\n    _ => false\n  \}\n\}/mu.exec(source)?.[1];
  const variants = branch?.split('|').map(part => /^"([a-z0-9-]+)"$/u.exec(part.trim())?.[1]);
  const maximum = /^pub const CREDENTIAL_MAX_REQUEST_BYTES\s*:\s*Int32\s*=\s*(\d+)$/mu.exec(source)?.[1];
  if (variants === undefined || variants.some(name => name === undefined) ||
      new Set(variants).size !== variants.length || maximum === undefined) throw new Error('CredentialHeaderOwnerDeclarationInvalid');
  const expected = '// Generated from connector_io/credential_admission.mbt by generate-credential-scope-binding.\n' +
    `export const credentialDefaultRequestBytes = ${maximum};\n` +
    `export const reservedCredentialHeaders: readonly string[] = Object.freeze(${JSON.stringify(variants)});\n`;
  const path = join(root, credentialHeadersPath);
  if (write) writeFileSync(path, expected);
  else if (readFileSync(path, 'utf8') !== expected) throw new Error('CredentialHeaderBindingStale');
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  checkCredentialHeaderBinding(repository, process.argv.includes('--write'));
  // Human diagnostics must not prefix npm pack --json metadata on stdout.
  console.error('Credential headers match their Owner');
}
