import assert from 'node:assert/strict';
import type {RestConnectorOptions} from '@actql/local-node';
import type {Client} from '@actql/sdk';

export async function exerciseDecoderRefusals(
  openLocal: (options: RestConnectorOptions) => Promise<Client>, query: string,
  targetsSeen: () => (string | undefined)[], firstTarget: string, firstRow: {id: string; label: string},
) {
  for (const failure of ['throw', 'no-value'] as const) {
    const before = targetsSeen();
    const inputs: string[] = [];
    await using client = await openLocal({decodePage: {
      // @ts-expect-error A JavaScript decoder may return nothing despite its declared return type.
      dock(wire) {
        inputs.push(wire);
        if (failure === 'throw') throw new Error('private decoder failure');
      },
    }});
    const submissionRef = client.newSubmission({nonce: `external-decoder-${failure}`});
    const start = () => client.startSource(query, {format: 'sql', submissionRef});
    const run = await start();
    const state = await run.wait({until: 'terminal', signal: AbortSignal.timeout(30_000)});
    assert.equal(state.status, 'failed', JSON.stringify(state));
    assert.equal(state.control?.physical_stop, 'confirmed');
    assert.equal(state.terminal_error?.code, 'ACTQL_E_SOURCE_INVALID_RESPONSE');
    assert.equal(state.terminal_error?.message, 'The Source response did not match its declaration');
    assert.equal(state.result_available, false);
    await assert.rejects(run.result('entries').all(), {code: 'ResultUnavailable', rowsYielded: 0});
    const replay = await start();
    assert.deepEqual(replay.ref, run.ref);
    assert.deepEqual((await replay.status()).terminal_error, state.terminal_error);
    assert.deepEqual(inputs.map(wire => JSON.parse(wire)), [[firstRow]]);
    assert.deepEqual(targetsSeen(), [...before, firstTarget]);
  }
}
