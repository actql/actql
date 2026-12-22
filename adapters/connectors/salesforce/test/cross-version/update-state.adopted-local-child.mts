import {readFileSync} from 'node:fs';
import {connect} from '@actql/node';
import {secret, terminal, waitFor, type LocalInput} from './update-state.mjs';
import type {RunReference} from '../../../../../packages/sdk/index.mjs';

const {installation, refPath, step} = JSON.parse(process.env.ACTQL_CROSS_VERSION_LOCAL!) as
  LocalInput & {step: string};
if (step !== 'settle') throw new Error('Expected the adopted Local settle step');
const ref = JSON.parse(readFileSync(refPath, 'utf8')) as RunReference;
const client = await connect({mode: 'local', owner: 'local', durability: 'durable',
  installation: {directory: installation.directory, resolveSourceSecret: secret, resolveEffectSecret: secret}});
try {
  const attached = await client.attach(ref);
  const state = await waitFor(async () => {
    const current = await attached.status();
    return terminal.includes(current.status) &&
      current.control?.physical_stop === 'confirmed' ? current : undefined;
  }, {attempts: 2400});
  console.log(JSON.stringify(state));
} finally {
  await client.close();
}
