import {readFile} from 'node:fs/promises';
import {open, type OpenOptions} from '@actql/node';

export async function runLocalHost(options: OpenOptions) {
  const program = await readFile(new URL('program.json', import.meta.url), 'utf8');
  const parameters: unknown = JSON.parse(
    await readFile(new URL('parameters.json', import.meta.url), 'utf8'));
  const client = await open(options);
  try {
    const execution = await client.startSource(program, {
      format: 'json',
      parameters,
      submissionRef: client.newSubmission(),
    });
    const state = await execution.wait();
    if (state.status !== 'succeeded') {
      throw new Error(`Local Run did not succeed: ${state.status}`);
    }
    return {ref: execution.ref, status: state.status, results: {
      b: await execution.result('b').all(),
      c: await execution.result('c').all(),
    }};
  } finally {
    await client.close();
  }
}
