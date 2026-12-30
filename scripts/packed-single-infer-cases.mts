type Profile = {approvalOnly: boolean; cancellationOnly: boolean; recoveryOnly: boolean};

export function runPackedSingleInferCases({approvalOnly, cancellationOnly, recoveryOnly}: Profile,
  run: (transport: string, mode: string, ...input: string[]) => void) {
  const full = !approvalOnly && !cancellationOnly && !recoveryOnly;
  const failures: Error[] = [];
  for (const transport of ['local', 'http']) {
    const modes = recoveryOnly ? [] : cancellationOnly
      ? ['cancel', 'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay'] : approvalOnly
      ? ['approval-wait', 'approval-approve', 'approval-replay',
        'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay']
      : ['success', 'cancel', 'failure', 'metadata-poll', 'capture', 'replay',
        'approval-wait', 'approval-approve', 'approval-replay',
        'approval-stop-wait', 'approval-stop-cancel', 'approval-stop-replay'];
    if (!recoveryOnly && !approvalOnly) modes.push('settled-cancel', 'settled-cancel-replay');
    if (full) modes.push('capture-multi', 'replay-multi', 'capture-partial', 'replay-partial',
      'capture-unknown', 'replay-unknown', 'replay-unknown-cold', 'capture-first-unknown', 'replay-first-unknown', 'complete-first-owner',
      'capture-before-model-entry', 'replay-before-model-entry',
      'capture-unstarted', 'replay-unstarted',
      'decision-allow', 'decision-permit', 'decision-defer', 'decision-reject', 'decision-foreign', 'concurrent-capacity');
    if (transport === 'local' && full) modes.push('capture-cli', 'replay-cli');
    if (transport === 'http' && (full || cancellationOnly)) {
      modes.push('concurrent-admission', 'concurrent-admission-replay',
        'concurrent-carrier-return', 'concurrent-carrier-replay');
    }
    if (transport === 'http' && full) modes.push('model-during-body-receive');
    const cases = modes.map((mode): [string, ...string[]] => [mode]);
    if (full) cases.push(['settled-cancel', 'duckdb'], ['settled-cancel-replay', 'duckdb']);
    for (const [mode, ...input] of cases) {
      try {
        run(transport, mode, ...input);
      } catch (cause) {
        failures.push(new Error([transport, mode, ...input].join(' '), {cause}));
      }
    }
  }
  if (failures.length !== 0) throw new AggregateError(failures, 'Packed single INFER modes failed');
}
