// Share the distribution runtime without distributing compiler state or TypeScript emit.
import {execFileSync} from 'node:child_process';
import {appendFileSync, copyFileSync, mkdirSync} from 'node:fs';
import {dirname, join} from 'node:path';
import {fileURLToPath} from 'node:url';
import {checkPreparedRuntimeFiles, copyPreparedRuntimeFiles, linkedRuntimeFile, preparedLinkManifest,
  runtimePackageInputs} from './runtime-package-inputs.mjs';
import {stageNodeRuntime} from './stage-node-runtime.mjs';

const repository = fileURLToPath(new URL('../', import.meta.url));
const packages = ['local-node', 'sdk'] as const;

function distributionInputs() {
  const inventory = runtimePackageInputs(repository);
  const inputs = packages.map(name => inventory[name]);
  const files = new Set([
    ...inputs.flatMap(input => input.files),
    ...inputs.flatMap(input => input.sources.map(linkedRuntimeFile)),
  ]);
  return {files, localOwners: inputs[0].sources};
}

function copy(path: string, from: string, to: string) {
  const destination = join(to, path);
  mkdirSync(dirname(destination), {recursive: true});
  copyFileSync(join(from, path), destination);
}

function distributionCohort() {
  const {GITHUB_SHA: source, GITHUB_RUN_ID: run, GITHUB_RUN_ATTEMPT: attempt} = process.env;
  if (!source || !/^[a-f0-9]{40}$/u.test(source) || !run || !/^[1-9][0-9]*$/u.test(run) ||
      !attempt || !/^[1-9][0-9]*$/u.test(attempt) ||
      execFileSync('git', ['rev-parse', 'HEAD'], {cwd: repository, encoding: 'utf8'}).trim() !== source) {
    throw new Error('InvalidDistributionRuntimeCohort');
  }
  return `${source}:${run}:${attempt}`;
}

function prepare(directory: string) {
  const output = process.env.GITHUB_OUTPUT;
  const cohort = output === undefined ? undefined : distributionCohort();
  execFileSync(process.execPath, ['scripts/build-runtime-packages.mjs', ...packages],
    {cwd: repository, stdio: 'inherit'});
  const {files} = distributionInputs();
  if (output !== undefined) {
    const digest = copyPreparedRuntimeFiles(repository, directory, files);
    appendFileSync(output, `proof=${cohort}:${digest}\n`);
  } else {
    for (const path of files) copy(path, repository, directory);
  }
}

function restore(directory: string) {
  const proof = process.env.ACTQL_DISTRIBUTION_RUNTIME_PROOF;
  const environment = process.env.GITHUB_ENV;
  const digest = proof?.split(':').at(-1);
  if (proof !== undefined && (!environment || !digest || !/^[a-f0-9]{64}$/u.test(digest) ||
      proof !== `${distributionCohort()}:${digest}`)) {
    throw new Error('InvalidDistributionRuntimeProof');
  }
  const {files, localOwners} = distributionInputs();
  for (const path of files) copy(path, directory, repository);
  if (digest !== undefined) {
    copy(preparedLinkManifest, directory, repository);
    checkPreparedRuntimeFiles(repository, files, digest);
  }
  for (const owner of localOwners) {
    stageNodeRuntime(owner, linkedRuntimeFile(owner), repository);
  }
  if (digest !== undefined && environment !== undefined) {
    appendFileSync(environment, `ACTQL_PREPACK_LINK_DIGEST=${digest}\n`);
  }
}

const args = process.argv.slice(2);
const [action, destination] = args;
if (!destination || args.length !== 2 || (action !== 'prepare' && action !== 'restore')) {
  throw new Error('Usage: ci-distribution-runtime.mjs <prepare|restore> <directory>');
}
if (action === 'prepare') prepare(destination);
else restore(destination);
