import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { executions, closeExecutor, root } from '../execute.mjs';
// The caller has restored its observer/mutation sources and completed all
// observations. Save them before releasing the live fixture slot to a child
// probe or a fresh executor in the same checkout.
export function capacityReportPath(targets: readonly string[], role?: string): string {
  return join(root, '.artifacts/relation-pipeline/capacity',
    `${targets.length === 1 ? 'js' : 'all'}${role ? `-${role}` : ''}.json`);
}
export function finishCapacityCampaign(report: object, targets: readonly string[], role?: string): void {
  writeFileSync(capacityReportPath(targets, role), JSON.stringify({ ...report, executions: [...executions] }, null, 2) + '\n');
  closeExecutor();
}
