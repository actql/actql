// One Embedded Local step over a cross-version installation, in its own
// process (each process opens the Embedded Local Host afresh, so consecutive
// steps are Host restarts): `submit` holds the Set and saves its ref,
// `answer` approves it as the local owner, `resume` lets the Host continue it
// and waits to be killed.
import {createPrivateKey, sign} from 'node:crypto';
import {readFileSync, writeFileSync} from 'node:fs';
import {connectEmbeddedLocal} from '../../../../host-node/embedded-local.mjs';
import {hostAuthorization} from './update-state.previous-host.mjs';
import {secret, waitFor, type LocalInput} from './update-state.mjs';
import type {RunReference} from '../../../../../packages/sdk/index.mjs';
type PreviousLocalStep = 'submit' | 'answer' | 'resume';

const {installation, orgId, keys, step, program, refPath} = JSON.parse(
  process.env.ACTQL_CROSS_VERSION_LOCAL!) as LocalInput & {step: PreviousLocalStep};
const client = await connectEmbeddedLocal({mode: 'local', owner: 'local',
  durability: 'durable', installation: {
    directory: installation.directory,
    sourceProfilePath: installation.sourceProfilePath,
    resolveSourceSecret: secret,
    effectProfilePath: installation.effectProfilePath,
    resolveEffectSecret: secret,
    authorization: hostAuthorization(orgId, keys, {local: true})}});
if (step === 'submit') {
  const submissionRef = client.newSubmission({nonce: 'cross-version-update'});
  // Retain the complete caller reference before sending, alongside the Run ref.
  writeFileSync(`${refPath}.submission.json`,
    JSON.stringify({program, format: 'json', submissionRef}), {flag: 'wx'});
  const execution = await client.startSource(program!, {format: 'json', submissionRef});
  await waitFor(async () => (await execution.status()).status ===
    'waiting_checkpoint');
  writeFileSync(refPath, JSON.stringify(execution.ref));
  process.exit(0);
} else if (step === 'answer') {
  const ref = JSON.parse(readFileSync(refPath, 'utf8')) as RunReference;
  const [checkpoint] = (await client.checkpoints()).items;
  const key = createPrivateKey(keys.reviewerPrivate);
  const answer = await client.resolveCheckpoints([{checkpoint: checkpoint!,
    decision: 'approved'}], {signer: {keyId: 'reviewer-key',
    reviewerId: 'reviewer', authorityScopeCid: ref.authorityScopeCid,
    sign: bytes => sign(null, bytes, key)}});
  process.exit(answer.results[0]?.status === 'committed' ? 0 : 1);
} else if (step === 'resume') {
  const ref = JSON.parse(readFileSync(refPath, 'utf8')) as RunReference;
  await client.attach(ref);
  console.log('local-resumed');
  setInterval(() => {}, 1 << 30);
} else {
  process.exit(2);
}
