import {generateKeyPairSync} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {nativeResolutionFixture, savedEffectApprovalFixture} from './fixtures/native-effect-resolution-fixture.mjs';

// Materialize signatures for the original references compiled by Native.
// Neither statuses nor expected rows are obtained from that producer. The
// surrounding bounded test runner owns this child and the heavy-check lock.
function originalReferences(root: string, env: NodeJS.ProcessEnv, referenceFile: string, prefix: string,
  strip: boolean, denyWarn: boolean, release: boolean) {
  const produced = spawnSync(process.execPath, ['--input-type=module', '-e',
    'import {runFocusedTests} from "./scripts/test-execution.mjs"; process.exitCode=runFocusedTests("moon",["--target","native",...(process.argv[2]==="1"?["--strip"]:[]),...(process.argv[3]==="1"?["--deny-warn"]:[]),...(process.argv[4]==="1"?["--release"]:[]),process.argv[1],"--index","0"],{cwd:process.cwd()});', referenceFile, strip ? '1' : '0', denyWarn ? '1' : '0', release ? '1' : '0'],
  {cwd: root, env, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024});
  process.stdout.write(produced.stdout ?? '');
  process.stderr.write(produced.stderr ?? '');
  if (produced.error || produced.signal || produced.status !== 0) {
    throw new Error(`Native Client checkpoint references failed: ${produced.error?.message ?? produced.signal ?? produced.status}`);
  }
  // The receipt producer signs two distinct checkpoint references in one
  // compilation. Never substitute an ordinary row for the Table operation.
  const expected = new Map([['ACTQL_CLIENT_CHECKPOINT ', prefix]]);
  if (prefix === 'RECEIPT_') expected.set('ACTQL_CLIENT_TABLE_CHECKPOINT ', 'TABLE_RECEIPT_');
  const references = new Map<string, string>();
  for (const line of produced.stdout.split('\n')) {
    let texts = [line];
    // Moon's JSON runner may put captured output in a structured line.
    try {
      const record = JSON.parse(line);
      texts = Object.values(record).filter((value): value is string => typeof value === 'string');
    } catch {}
    for (const text of texts) for (const output of text.split('\n')) {
      for (const [marker, name] of expected) {
        const index = output.indexOf(marker);
        if (index < 0) continue;
        if (references.has(name)) throw new Error('Duplicate original Native checkpoint reference');
        references.set(name, output.slice(index + marker.length));
      }
    }
  }
  if (references.size !== expected.size) throw new Error('Missing original Native checkpoint reference');
  return references;
}

export function nativeClientCheckpointFixture(root: string, env: NodeJS.ProcessEnv = process.env, strip = false, denyWarn = false, release = false,
  fileReceipt = false, signers = {reviewer: generateKeyPairSync('ed25519'), host: generateKeyPairSync('ed25519')}): Record<string, string> {
  if (typeof fileReceipt !== 'boolean') throw new TypeError('An exact file receipt selection is required');
  const result: Record<string, string> = {};
  const signReference = (prefix: string, reference: string) => {
    const fixtures = {
      APPROVE: nativeResolutionFixture(reference, signers),
      REJECT: nativeResolutionFixture(reference, {...signers, decision: 'rejected'}),
      CONFLICT: nativeResolutionFixture(reference, {...signers, resolutionId: 'another-resolution'}),
    };
    result.ACTQL_TEST_CLIENT_HOST_PUBLIC_KEY = fixtures.APPROVE.ACTQL_TEST_EFFECT_HOST_PUBLIC_KEY;
    for (const [mode, fixture] of Object.entries(fixtures)) {
      result[`ACTQL_TEST_CLIENT_${prefix}${mode}_RESOLUTION_WIRE`] = fixture.ACTQL_TEST_EFFECT_RESOLUTION_WIRE;
      result[`ACTQL_TEST_CLIENT_${prefix}${mode}_VERIFIED_WIRE`] = fixture.ACTQL_TEST_EFFECT_VERIFIED_WIRE;
    }
  };
  for (const [prefix, file] of [
    ['', 'src/platform_native/client_host/run_checkpoint_wbtest.mbt'],
    ['RECEIPT_', 'src/platform_native/client_host/run_effect_receipt_wbtest.mbt'],
    ['SUBMITTED_RECEIPT_', 'src/platform_native/client_host/effect_approval_history_wbtest.mbt'],
    ...(fileReceipt ? [['FILE_RECEIPT_', 'src/platform_native/client_host/run_effect_file_response_wbtest.mbt']] as const : []),
  ] as const) {
    for (const [name, reference] of originalReferences(root, env, file, prefix, strip, denyWarn, release)) {
      signReference(name, reference);
    }
  }
  return {...result, ...savedEffectApprovalFixture(signers)};
}
