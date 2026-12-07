import {writeFile} from 'node:fs/promises';
import {join} from 'node:path';
import type {createCommandEvidence} from '../packed-query-evidence.mjs';
import {assertTestExecution, testExecutionResult} from '../test-execution.mjs';

export function createPackedGraphCommand(root: string, environment: NodeJS.ProcessEnv,
  commandEvidence: ReturnType<typeof createCommandEvidence>) {
  let sequence = 0;
  return async function run(command: string, args: readonly string[], cwd = root, env: NodeJS.ProcessEnv = environment, verifyTests = false) {
    try {
      const {result,writeFailure} = commandEvidence.capture(command,args,
        {cwd,env,timeout:600_000,maxBuffer:1024 ** 2},
        verifyTests ? result => testExecutionResult('node',command,args,result) : undefined);
      await writeFile(join(root,`${++sequence}.log`),`${result.stdout ?? ''}\n${result.stderr ?? ''}`);
      if (result.error || result.status !== 0) throw new Error(
        `${command} ${args.join(' ')} failed (status ${result.status}); evidence: ${commandEvidence.directory}`,
        {cause:result.error});
      if (verifyTests) assertTestExecution('node',command,args,result);
      if (writeFailure) throw writeFailure;
      return result.stdout;
    } catch (error) {
      try { commandEvidence.finish('failed'); }
      catch (evidenceError) { commandEvidence.noteError(evidenceError); }
      throw error;
    }
  };
}
