import type {EffectPublicationOutcome} from '../host-common/runtime-run-state-control.mjs';

export type NodeEffectRunPublication = <InputProgress extends Readonly<{status?: string}>, Receipt, Completed>(
  progress: InputProgress, issue: () => Promise<Receipt>,
  publish: (issuedSet: Receipt) => Promise<EffectPublicationOutcome<Completed>>,
) => Promise<
  | Readonly<{status: 'waiting'; progress: InputProgress}>
  | Readonly<{status: 'published'; progress: InputProgress; issuedSet: Receipt; completed: Completed}>
  | Readonly<{status: 'needs_reconciliation'; progress: InputProgress; issuedSet: Receipt}>
  | Readonly<{status: 'failed'; progress: InputProgress; issuedSet: Receipt}>>;
