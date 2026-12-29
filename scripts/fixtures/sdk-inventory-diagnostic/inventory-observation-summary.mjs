import assert from 'node:assert/strict';
import {readFileSync, writeFileSync} from 'node:fs';
import {join} from 'node:path';

const output = process.argv[2];
const read = path => JSON.parse(readFileSync(join(output, path), 'utf8'));
const prefix = 'ACTQL_EFFECT_INVENTORY_DIAGNOSTIC ';

function identifier(value) {
  assert(typeof value === 'string' && /^[\w.():/-]{1,160}$/u.test(value), 'Expected a closed diagnostic identifier');
  return value;
}

function count(value) {
  assert(Number.isSafeInteger(value) && value >= 0, 'Expected a nonnegative diagnostic count');
  return value;
}

function inventoryEvent(row) {
  const stage = identifier(row.stage);
  const closedType = identifier(row.closedType);
  if (stage === 'dependency_reachability') {
    return {stage, closedType, unreachable: count(row.unreachable)};
  }
  if (stage !== 'final_prepare') {
    return row.managed === undefined ? {stage, closedType} : {stage, closedType, managed: identifier(row.managed)};
  }
  return {
    stage, closedType, managed: identifier(row.managed),
    entries: count(row.entries), wires: count(row.wires), roots: count(row.roots),
    retainedRemaining: count(row.retainedRemaining), executionRemaining: count(row.executionRemaining),
  };
}

const cases = [];
for (const entry of ['cli', 'sdk']) {
  for (const size of entry === 'cli' ? [82, 101] : [82, 101, 1]) {
    const result = {entry, size};
    cases.push(result);
    try {
      const receipt = read(entry === 'cli' ? `cli/cli-${size}.json` : `sdk/trial-1/sdk-${size}.json`);
      const label = entry === 'cli' ? 'run' : 'submit';
      const attempts = receipt.report.filter(row => row.label === label && row.pid > 0);
      assert.equal(attempts.length, 1, 'Expected one original attempt');
      const attempt = attempts[0];
      const trace = attempt.stderr.split('\n').filter(line => line.startsWith(prefix))
        .map(line => inventoryEvent(JSON.parse(line.slice(prefix.length))));
      result.attemptPid = attempt.pid;
      result.first = trace.find(event =>
        event.stage !== 'dependency_graph' && event.stage !== 'dependency_reachability');
      result.graphFailure = trace.find(event => event.stage === 'dependency_graph')?.closedType;
      const reachability = trace.find(event => event.stage === 'dependency_reachability');
      if (reachability) result.unreachable = reachability.unreachable;
      result.decisions = trace;
      if (entry === 'sdk' && size === 1 && receipt.outcome === 'passed') {
        const original = JSON.parse(attempt.stdout).state;
        const [coldProcess, ...extra] = receipt.report.filter(row => row.label === 'cold' && row.pid > 0);
        const saved = JSON.parse(coldProcess.stdout);
        const [oracle] = receipt.report.filter(row => row.successfulStores === 1);
        assert.equal(extra.length, 0);
        assert.equal(saved.state.status, 'succeeded');
        assert.equal(saved.state.run_id, original.run_id);
        assert.equal(saved.state.control.physical_stop, 'confirmed');
        assert.equal(saved.state.result_available, true);
        assert.equal(oracle.runId, original.run_id);
        assert.equal(oracle.additionalWrites, 0);
        assert.equal(oracle.additionalAttempts, 0);
        assert.equal(saved.starts, 0);
        assert.notEqual(coldProcess.pid, attempt.pid);
        result.runId = identifier(original.run_id);
        result.status = 'succeeded';
        result.stop = 'confirmed';
        result.resultPublished = true;
        result.revision = count(saved.state.revision);
        result.controlRevision = count(saved.state.control.revision);
        result.coldPid = count(coldProcess.pid);
        result.addedWrites = 0;
        result.observed = true;
        continue;
      }
      const cold = entry === 'cli' ? receipt.physical : read(`sdk/trial-1/sdk-${size}-early-cold.json`);
      const terminal = entry === 'cli' ? JSON.parse(cold.stdout) : JSON.parse(attempt.stdout).state;
      result.runId = identifier(terminal.run_id);
      result.revision = count(terminal.revision);
      result.controlRevision = count(terminal.control.revision);
      result.publicType = identifier(receipt.firstType ?? terminal.terminal_error.code);
      result.savedType = identifier(terminal.terminal_error.code);
      result.stop = identifier(terminal.control.physical_stop);
      result.resultPublished = terminal.result_available;
      result.coldPid = count(cold.pid ?? cold.coldPid);
      result.addedWrites = count(cold.additionalWrites ?? cold.addedWrites);
      assert.notEqual(result.coldPid, attempt.pid);
      assert.equal(cold.runId, result.runId);
      assert.equal(result.stop, 'confirmed');
      assert.equal(result.resultPublished, false);
      assert.equal(result.addedWrites, 0);
      if (entry === 'cli') assert.equal(cold.sameRun, true);
      else {
        assert.equal(cold.addedStarts, 0);
        assert.equal(cold.revision, result.revision);
        assert.equal(cold.controlRevision, result.controlRevision);
      }
      assert(result.first, 'The shared diagnostic did not observe the original failure');
      if (entry === 'sdk' && result.graphFailure === 'UnusedDependency') {
        assert(result.unreachable > 0, 'Expected the original unreachable-node count');
      }
      result.observed = true;
    } catch {
      result.observed = false;
    }
  }
}
writeFileSync(join(output, 'inventory-decisions.json'), JSON.stringify(cases, null, 2) + '\n', {flag: 'wx'});
for (const {entry, size, observed, first} of cases) {
  console.log(entry, size, observed ? 'observed' : 'incomplete', first?.stage, first?.closedType);
}
if (cases.some(result => !result.observed)) process.exitCode = 1;
