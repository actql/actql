import {createInstalledCredentialSourceReader as createReader} from '../installed-credential-source-reader.mjs';

const runtime = await import(process.env.ACTQL_TEST_COMMON_URL ??
  new URL('../../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js', import.meta.url).href);

export function createInstalledCredentialSourceReader(options: unknown) {
  return createReader(options, runtime);
}
