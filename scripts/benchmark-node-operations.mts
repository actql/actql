// Run only against a separately prepared, source-qualified ordinary installation.
// No preload, package preparation, product overlay, internal Host port or resend.
import assert from 'node:assert/strict';
import {pathToFileURL} from 'node:url';

import {nodeBenchmarkFailure} from './node-benchmark-evidence.mjs';
export {nodeBenchmarkFailure, verifyNodeBenchmarkPackages, nodeOperationProtocol,
  nodePriorityProtocol, nodeUsedMaterialProtocol, nodeWarmProtocol, nodeWarmSmallQueryFixtures} from './node-benchmark-evidence.mjs';

import {runNodePriorityBenchmark} from './benchmark-node-priority-operations.mjs';
export {runNodePriorityBenchmark} from './benchmark-node-priority-operations.mjs';
export {nodeManagedRunObservation, nodeSelectedRowObservation} from './benchmark-node-priority-observation.mjs';
import {runNodeWarmBenchmark} from './benchmark-node-warm-operations.mjs';
export {runNodeWarmBenchmark} from './benchmark-node-warm-operations.mjs';

type WarmOptions = Parameters<typeof runNodeWarmBenchmark>[0];
type PriorityOptions = Parameters<typeof runNodePriorityBenchmark>[0];
type Switch = keyof (WarmOptions & PriorityOptions) | 'selection';

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const args = process.argv.slice(2), options: Partial<Record<Switch, string>> = {};
    assert(args.length % 2 === 0);
    for (let n = 0; n < args.length; n += 2) {
      const key = ({'--manifest': 'manifestPath', '--consumer': 'consumer', '--output': 'output',
        '--controls': 'controlsPath', '--mode': 'mode', '--selection': 'selection',
        '--resource-observations': 'resourceObservations', '--row-observations': 'rowObservations'} as Partial<Record<string, Switch>>)[args[n]];
      assert(key && !Object.hasOwn(options, key)); options[key] = args[n + 1];
    }
    for (const key of ['manifestPath', 'consumer', 'output', 'controlsPath'] as const) assert(options[key]);
    assert(options.selection === undefined || options.selection === 'priority-transition');
    assert(options.resourceObservations === undefined || options.selection === 'priority-transition');
    assert(options.rowObservations === undefined || options.selection === 'priority-transition');
    if (options.selection === 'priority-transition') {
      const report = await runNodePriorityBenchmark(options as PriorityOptions);
      console.log(JSON.stringify({sourceSha: report.sourceSha, selection: report.selection,
        assessment: report.priorityAssessment!.gates.node, fullAcceptance: false}));
      process.exitCode = report.priorityAssessment!.gates.node?.status === 'passed' ? 0 : 1;
    } else {
      const report = await runNodeWarmBenchmark(options as WarmOptions);
      console.log(JSON.stringify({sourceSha: report.sourceSha, stoppedAt: report.stoppedAt ?? null,
        assessments: report.assessments, fullAcceptance: false}));
      process.exitCode = report.firstFailure || report.stoppedAt || report.cleanup.closed !== true || (options.mode !== 'record-only' &&
        report.assessments!.some(row => row.status !== 'passed')) ? 1 : 0;
    }
  } catch (error) { console.error(nodeBenchmarkFailure(error).message); process.exitCode = 2; }
}
