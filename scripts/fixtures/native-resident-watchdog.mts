import {fork} from 'node:child_process';

type ResidentPhaseFacts = {phase: string; line: number};
export type WatchdogReport = Partial<ResidentPhaseFacts> & {event: 'phase' | 'timeout' | 'supervisor-signal'; cleanup?: 'unconfirmed'};
type WatchdogOptions = {forkChild?: typeof fork; phaseTimeoutMilliseconds?: number; killGraceMilliseconds?: number;
  report?: (value: WatchdogReport) => void};
export type WatchdogResult = {code: number | null; signal: NodeJS.Signals | null; timedOut: boolean; lastPhase?: ResidentPhaseFacts};

// This harness's post-install watchdog owns only its fresh test process group.
// Phase DATA is not a child stop, Store release, Site capacity or Host ACK.
const residentPhaseKinds = new Set([
  'bundle-activated', 'engine-contracts-enter', 'engine-contracts-return',
  'run-environment-enter', 'run-environment-return', 'run-prepare-return',
  'run-compile-return', 'run-allowed-return', 'run-definition-return',
  'run-materials-enter', 'run-materials-return', 'oversized-materials-check',
  'oversized-materials-return', 'result-definition-enter', 'result-definition-return',
  'site-start', 'first-dispatch-enter', 'first-dispatch-return',
  'wait-for-enter', 'wait-for-return', 'within-enter', 'within-return',
  'concurrent-controls-stop-enter', 'concurrent-left-exit-return',
  'concurrent-right-exit-return', 'concurrent-controls-stop-return',
  'finally-enter', 'owned-children-closed', 'proxy-close-enter',
  'gateway-close-enter', 'receiver-close-enter', 'store-cleanup-enter',
  'cleanup-calls-returned',
]);

export function isResidentDiagnosticPhase(phase: string) {
  return residentPhaseKinds.has(phase);
}

export async function runResidentPhaseWatchdog(script: string, {
  forkChild = fork, phaseTimeoutMilliseconds = 120000, killGraceMilliseconds = 5000,
  report = value => console.error('ACTQL_NATIVE_RESIDENT_WATCHDOG ' + JSON.stringify(value)),
}: WatchdogOptions = {}) {
  const child = forkChild(script, process.argv.slice(2), {
    env: {...process.env, ACTQL_TEST_RESIDENT_PHASE_CHILD: '1'},
    detached: true, stdio: ['inherit', 'inherit', 'inherit', 'ipc'],
  });
  let timer: NodeJS.Timeout | undefined, forceTimer: NodeJS.Timeout | undefined,
    armed = false, timedOut = false, forceStopRequested = false,
    supervisorSignal: NodeJS.Signals | undefined, lastPhase: ResidentPhaseFacts | undefined;
  const signalOriginalGroup = (signal: NodeJS.Signals) => {
    try { process.kill(-child.pid!, signal); }
    catch (error) { if ((error as NodeJS.ErrnoException).code !== 'ESRCH') throw error; }
  };
  const groupExists = () => {
    try { process.kill(-child.pid!, 0); return true; }
    catch (error) { if ((error as NodeJS.ErrnoException).code === 'ESRCH') return false; throw error; }
  };
  return await new Promise<WatchdogResult>((resolve, reject) => {
    let closed: {code: number | null; signal: NodeJS.Signals | null} | undefined, finished = false;
    const finish = () => {
      if (finished || closed === undefined) return;
      finished = true;
      clearTimeout(timer); clearTimeout(forceTimer);
      resolve({...closed, code: timedOut ? 124 : supervisorSignal === 'SIGINT' ? 130
        : supervisorSignal === 'SIGTERM' ? 143 : closed.code, timedOut, lastPhase});
    };
    const stopOriginalGroup = (event: 'timeout' | 'supervisor-signal', signal?: NodeJS.Signals) => {
      if (timedOut || supervisorSignal !== undefined) return;
      if (event === 'timeout') timedOut = true;
      else supervisorSignal = signal;
      report({event, ...lastPhase, cleanup: 'unconfirmed'});
      signalOriginalGroup('SIGTERM');
      forceTimer = setTimeout(() => {
        signalOriginalGroup('SIGKILL');
        forceStopRequested = true;
        finish();
      }, killGraceMilliseconds);
    };
    const onTerm = () => stopOriginalGroup('supervisor-signal', 'SIGTERM');
    const onInterrupt = () => stopOriginalGroup('supervisor-signal', 'SIGINT');
    process.once('SIGTERM', onTerm);
    process.once('SIGINT', onInterrupt);
    const returnSignalHandlers = () => {
      process.removeListener('SIGTERM', onTerm);
      process.removeListener('SIGINT', onInterrupt);
    };
    child.once('close', returnSignalHandlers);
    child.once('error', returnSignalHandlers);
    child.on('message', (value: Partial<ResidentPhaseFacts & {kind: string}> | undefined) => {
      if (timedOut || supervisorSignal !== undefined || value?.kind !== 'native-resident-phase' ||
          !residentPhaseKinds.has(value.phase!) ||
          !Number.isSafeInteger(value.line) || value.line! < 0 || value.line! > 10000) return;
      lastPhase = {phase: value.phase!, line: value.line!};
      report({event: 'phase', ...lastPhase});
      if (value.phase === 'bundle-activated') armed = true;
      if (!armed) return;
      clearTimeout(timer);
      timer = setTimeout(() => stopOriginalGroup('timeout'), phaseTimeoutMilliseconds);
    });
    child.once('error', error => {
      clearTimeout(timer); clearTimeout(forceTimer); reject(error);
    });
    child.once('close', (code, signal) => {
      closed = {code, signal};
      if ((!timedOut && supervisorSignal === undefined) || forceStopRequested || !groupExists()) finish();
      // A descendant that ignored TERM still belongs to this original test
      // group. Keep the existing grace before its bounded forced shutdown.
      // If KILL preceded this close event, its expired timer cannot settle us
      // again. Return the same nonzero/unconfirmed result as close-before-KILL.
    });
  });
}
