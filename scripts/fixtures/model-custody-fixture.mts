import assert from 'node:assert/strict';
import type {Client} from '@actql/node';

export const modelMetadataOnlyPrincipal = 'fixture-metadata-only';
export const modelMetadataReadPermission = 'model-metadata-read';

export async function cancelPausedModelRun(
  run: Pick<Awaited<ReturnType<Client['attach']>>, 'cancel'>,
  deadline: number,
) {
  const signal = AbortSignal.timeout(Math.max(0, deadline - Date.now()));
  for (;;) {
    signal.throwIfAborted();
    const reply = await run.cancel({signal});
    // The settlement hook keeps the Run paused, but lease renewal can still
    // advance the control revision between the SDK's status and cancel calls.
    if (reply.kind === 'conflict' && reply.reason === 'control_revision') continue;
    assert.ok(reply.kind === 'accepted', `Expected accepted cancellation, got ${JSON.stringify(reply)}`);
    assert.equal(reply.cancellation.kind, 'accepted');
    return reply.cancellation;
  }
}
