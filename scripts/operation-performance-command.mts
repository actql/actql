import {readFile, stat, writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import {bindPythonOrdinaryLatency} from './python-release-latency-policy.mjs';
import {requireValue} from './operation-performance-sample-summary.mjs';

const standardModes = ['--input', '--calibrate-sqlite', '--priority-transition', '--native-operations'];
const pythonReleaseModes = ['--python-release', '--freeze-python-sqlite-profile'];
const inputOptions = ['--native-sqlite-control', '--native-sqlite-protocol',
  '--python-ordinary-packages', '--python-ordinary-operation'];
const usage = 'Usage: --input REPORT [--native-sqlite-control CONTROL --native-sqlite-protocol PROTOCOL] [--python-ordinary-packages ROOT --python-ordinary-operation OPERATION] | --native-operations REPORT';
const pythonUsage = ' | --python-release STAGING --platform PLATFORM --measurements DIRECTORY [--sqlite-controls DIRECTORY --sqlite-profile FILE --sqlite-profile-sha256 SHA256] [--saved-run-history DIRECTORY] | --freeze-python-sqlite-profile STAGING --platform PLATFORM --sqlite-controls DIRECTORY --output FILE';
const sharedUsage = ' | --priority-transition COMBINED_REPORT | --calibrate-sqlite BASELINE [--result-control CONTROL] [--output JSON]';
const maximumInputBytes = 16 * 1024 ** 2;

export function parsePerformanceCommand(args: readonly string[], includePythonRelease = false) {
  const [mode, path] = args;
  requireValue(mode !== undefined && path !== undefined && args.length % 2 === 0 && (standardModes.includes(mode) ||
    includePythonRelease && pythonReleaseModes.includes(mode)), usage + (includePythonRelease ? pythonUsage : '') + sharedUsage);
  const calibration = mode === '--calibrate-sqlite', priority = mode === '--priority-transition';
  const native = mode === '--native-operations', python = mode === '--python-release';
  const freezePython = mode === '--freeze-python-sqlite-profile';
  const options: Partial<Record<string, string>> = {};
  for (let index = 2; index < args.length; index += 2) {
    const key = args[index]!;
    requireValue((key === '--output' || calibration && key === '--result-control' ||
      (python || freezePython) && ['--platform', '--sqlite-controls'].includes(key) ||
      python && ['--measurements', '--saved-run-history', '--sqlite-profile', '--sqlite-profile-sha256'].includes(key) ||
      mode === '--input' && inputOptions.includes(key)) && !Object.hasOwn(options, key),
    'Unknown or duplicate assessment option');
    options[key] = args[index + 1]!;
  }
  return {path, options, calibration, priority, native, python, freezePython};
}

async function readPerformanceBytes(path: string) {
  requireValue((await stat(path)).size <= maximumInputBytes, 'Measurement report exceeds bounded input');
  return readFile(path);
}

export async function readPerformanceReport(path: string): Promise<unknown> {
  return JSON.parse((await readPerformanceBytes(path)).toString('utf8')) as unknown;
}

export async function readPythonOrdinaryBinding(input: unknown, options: Readonly<Partial<Record<string, string>>>) {
  const directory = options['--python-ordinary-packages'];
  const operation = options['--python-ordinary-operation'];
  requireValue(Boolean(directory) === Boolean(operation), 'Select both the ordinary Python package root and operation');
  if (!directory || !operation) return;
  requireValue(!options['--native-sqlite-control'] && !options['--native-sqlite-protocol'],
    'Ordinary Python cannot use Native diagnostic selection');
  return bindPythonOrdinaryLatency(input, await readPerformanceReport(join(directory, 'source.json')),
    await readPerformanceBytes(join(directory, 'packages', 'cohort.json')), operation);
}

export async function addNativeSqliteDiagnostic(input: unknown, control: string | undefined, protocol: string | undefined) {
  requireValue(Boolean(control) === Boolean(protocol), 'Native control and protocol must be supplied together');
  if (!control || !protocol) return;
  const envelope = input as {comparison?: {nativeSqliteDiagnostic?: {control: unknown; protocolText: string}}};
  requireValue(envelope.comparison?.nativeSqliteDiagnostic === undefined, 'Native diagnostic already supplied');
  requireValue((await stat(protocol)).size <= maximumInputBytes, 'Native protocol exceeds bounded input');
  envelope.comparison = {...envelope.comparison, nativeSqliteDiagnostic: {
    control: await readPerformanceReport(control), protocolText: await readFile(protocol, 'utf8')}};
}

export async function writePerformanceAssessment(result: object, output: string | undefined) {
  const body = JSON.stringify(result, null, 2) + '\n';
  if (output) await writeFile(output, body, {flag: 'wx'});
  process.stdout.write(body);
}
