// The common Host owns task selection, settlement, completion, and output life.
type StrategyModule<Setup, Task, Registration, Dispatch> = {
  strategyModule_external_numeric_Registration(setup: Setup): Registration;
  strategyModule_external_numeric_Dispatch(setup: Setup, task: Task, shouldContinue: () => boolean): Dispatch;
};
type CompletionPermit = {isAvailable?(): boolean};

export function externalNumericContribution<Setup, Task, Registration, Dispatch>(
  moon: StrategyModule<Setup, Task, Registration, Dispatch>, setup: Setup,
  checked: (value: Dispatch) => unknown,
) {
  return Object.freeze({
    registration: moon.strategyModule_external_numeric_Registration(setup),
    async run(task: Task, _signal?: AbortSignal, completionPermit?: CompletionPermit) {
      checked(moon.strategyModule_external_numeric_Dispatch(
        setup,
        task,
        () => completionPermit?.isAvailable?.() !== false,
      ));
      return {diagnostic: {realization: 'external-numeric'}};
    },
  });
}
