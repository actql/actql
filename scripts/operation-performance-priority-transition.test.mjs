import assert from 'node:assert/strict';
import test from 'node:test';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { assessPriorityTransition } from './operation-performance-priority.mjs';
import { assessPerformanceEvidence } from './operation-performance.mjs';
import { assessHistory, assessStructure } from './operation-performance-work.mjs';
import { priorityTransitionTarget } from './operation-performance-sample-summary.mjs';
// Synthetic reports test the assessor, not ordinary product performance.
const hash = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const sourceSha = 'a'.repeat(40), operations = ['warm-select', 'warm-result'];
const platforms = ['node', 'python'];
const originalIdentity = ({ runRef, resultRef, expected }) => ({
    runRefSha256: hash(runRef), resultRefSha256: hash(resultRef), expectedSha256: hash(expected),
});
function report(platform) {
    const identity = { cohortSha256: hash([platform, 'ordinary']), environmentSha256: hash([platform, 'environment']),
        historyProtocolSha256: hash('fixed public experiment') };
    const variants = [1, 2, 3].map(id => ({ querySha256: hash(`SELECT ${id} AS id`), expectedSha256: hash([{ id }]) }));
    const savedOriginals = variants.map((_, index) => {
        const runRef = { namespaceId: platform, authorityScopeCid: 'sha256:' + hash(['scope', platform]),
            runDefinitionCid: 'sha256:' + hash(['run', platform, index]) };
        return { runRef, resultRef: { run: runRef, resultName: platform === 'node' ? 'main' : 'answer' },
            expected: [{ id: index + 1 }] };
    });
    const originals = savedOriginals.map(originalIdentity);
    const window = (startNs, wallNs) => ({
        kind: 'public-result', startNs, observedNs: startNs + wallNs, endNs: startNs + wallNs,
    });
    const openStartNs = 1, openedNs = 2;
    const firstQuery = { publicOperationId: 'first-query', pid: 42, hostId: 'opened-host', stateId: 'new-state',
        wallNs: 3_000_000_000, cpuUserUs: 400_000, cpuSystemUs: 10_000, cpuScope: 'actual SDK process',
        runRefSha256: hash('first-run'), resultRefSha256: hash('first-result'),
        completed: true, verified: true, expectedSha256: variants[0].expectedSha256, actualSha256: variants[0].expectedSha256,
        publicTiming: window(openedNs, 3_000_000_000) };
    let next = firstQuery.publicTiming.endNs;
    const latency = operations.map(operation => {
        const publicWorkload = operation === 'warm-select' ? { kind: 'new-durable-run-result-rows', fixtures: variants }
            : { kind: 'saved-original-result-rows', originals };
        const fixtureSha256 = hash(publicWorkload);
        const series = { ...identity, operation, mode: 'final', fixtureSha256,
            profiled: false, load: 'isolated', stoppedEarly: false,
            publicWorkload,
            firstQuery: { ...firstQuery, publicTiming: { ...firstQuery.publicTiming } },
            samples: Array.from({ length: 100 }, (_, iteration) => {
                const variant = variants[iteration % 3], original = originals[iteration % 3];
                const wallNs = 200_000_000, publicTiming = window(next, wallNs);
                next = publicTiming.endNs;
                return { ...identity, iteration, fixtureSha256,
                    publicOperationId: `${operation}-${iteration}`, pid: 42, hostId: 'opened-host', stateId: 'new-state',
                    wallNs, cpuUserUs: 1000, cpuSystemUs: 10, cpuScope: 'actual SDK process',
                    completed: true, verified: true, querySha256: variant.querySha256,
                    expectedSha256: variant.expectedSha256, actualSha256: variant.expectedSha256,
                    runRefSha256: operation === 'warm-select' && iteration >= originals.length ? hash(['new-run', iteration]) : original.runRefSha256,
                    resultRefSha256: operation === 'warm-select' && iteration >= originals.length ? hash(['new-result', iteration]) : original.resultRefSha256,
                    publicTiming };
            }) };
        const { pid, hostId, stateId, publicTiming } = series.samples[0];
        const population = { readCoverage: 'all-run-effect-payload-reads', complete: true, overflow: false,
            operations: series.samples.map(({ publicOperationId, runRefSha256, resultRefSha256 }) => ({ publicOperationId, runRefSha256, resultRefSha256, unrelatedRunRows: 0, unrelatedEffectRows: 0 })),
            temporaryRetained: { scope: 'host-temporary-holdings', pid, hostId, stateId,
                beforeObservedNs: publicTiming.startNs, afterObservedNs: next,
                beforeBytes: 16, afterBytes: 16, peakBytes: 48, capacityBytes: 64 } };
        return { ...series, population };
    });
    const priorityTiming = { openStartNs, openedNs, closeStartNs: next, closedNs: next + 1 };
    const cid = (key) => 'sha256:' + hash(key);
    const warm = latency[0].samples, saved = latency[1].samples;
    const durableOriginals = platform === 'python' ? {
        status: 'observed', childSha256: hash('original child bytes'), sourceSha, ...identity,
        pid: firstQuery.pid, hostId: firstQuery.hostId, stateId: firstQuery.stateId,
        store: { device: '4', inode: '9' },
        originals: [firstQuery, ...warm].map((sample, index) => {
            const publicOperationIds = [sample.publicOperationId, ...saved
                    .filter(row => row.resultRefSha256 === sample.resultRefSha256).map(row => row.publicOperationId)];
            const physical = (prefix, role, hashValue) => ({ key: prefix + hashValue,
                generation: '0', sha256: hash([role, index]) });
            const manifestCid = cid(['manifest', index]), artifactCid = cid(['artifact', index]);
            return { runRefSha256: sample.runRefSha256, resultRefSha256: sample.resultRefSha256, expectedSha256: sample.expectedSha256, publicOperationIds, lineage: {
                    run: physical('namespace:11:client_runs:', 'run', cid(['run', index])),
                    locator: physical('namespace:26:client_run_reference_index:', 'locator', hash(['locator', index])),
                    submission: physical('namespace:24:client_submitted_intents:', 'submission', cid(['submission', index])),
                }, carrier: { manifestCid, artifactCid, materialCid: cid(['material', index]),
                    physicalBytes: 16, physicalSha256: hash(['body', index]) },
                attempts: publicOperationIds.map(id => ({ attemptCid: cid(['attempt', id]), manifestCid, artifactCid,
                    custodySha256: hash(['attempt custody', id]) })) };
        }),
    } : undefined;
    const captured = { sourceSha, ...identity, executionPath: `${platform}-sdk`, installedPayloadsUnchanged: true,
        firstQuery: structuredClone(firstQuery), priorityTiming, savedOriginals, durableOriginals,
        cleanup: { closed: true }, priorityConditions: { startedHost: true, noCompetingLargeBuild: true,
            guaranteesUnchanged: true }, latency,
        functional: { ...identity, rows: latency.map(series => ({ operation: series.operation, completed: true,
                fixtureSha256: series.fixtureSha256, expectedSha256: hash(series.samples.map(row => row.expectedSha256)),
                actualSha256: hash(series.samples.map(row => row.actualSha256)) })) },
        boundaries: { ...identity, rows: [
                { case: 'deny-before-operation', outcome: 'rejected', sends: 0 },
                { case: 'target-before-dispatch', outcome: 'rejected', sends: 0 },
                { case: 'commit-unknown', outcome: 'unknown', blindResends: 0 },
                { case: 'send-reply-lost', outcome: 'unknown', blindResends: 0 },
                { case: 'reopen-cache-miss', sameRun: true, newRuns: 0 },
                { case: 'cancel-or-budget', additionalWorkStopped: true, cleanupPossible: true, overwrittenAsSuccess: false }
            ] },
        prioritySafety: { ...identity, rows: [{ case: 'no-preapproval-write', writesBeforeApproval: 0,
                    explicitSignedApproval: true, previewTargetMatched: true }] } };
    const result = captured;
    return result;
}
const input = () => {
    const value = { sourceSha, platforms: { node: [report('node')], python: [report('python')] } };
    return value;
};
function latencyP95(gate, platform, operation) {
    const check = gate.gates[platform]?.checks[operation + ' latency'];
    assert(check && 'summary' in check && check.summary && typeof check.summary === 'object' && 'p95Ms' in check.summary);
    return check.summary.p95Ms;
}
test('Python priority requires the closed original Run and delivery population', () => {
    const value = input(), report = value.platforms.python[0];
    const evidence = report.durableOriginals;
    assert(evidence);
    report.durableOriginals = undefined;
    const missing = assessPriorityTransition(value);
    assert.equal(missing.status, 'incomplete');
    assert(missing.missing.includes('python: closed original Python priority Run, submission and delivery custody'));
    report.durableOriginals = evidence;
    const original = structuredClone(evidence);
    for (const mutate of [
        (item) => { item.childSha256 = 'byte-label'; },
        (item) => { item.pid++; },
        (item) => { item.originals.reverse(); },
        (item) => { item.originals[1].publicOperationIds.reverse(); },
        (item) => { item.originals[1].attempts.pop(); },
        (item) => { item.originals[1].lineage.locator.key = item.originals[2].lineage.locator.key; },
    ]) {
        report.durableOriginals = structuredClone(original);
        mutate(report.durableOriginals);
        assert.equal(assessPriorityTransition(value).status, 'failed');
    }
});
test('a complete synthetic phase reports its limited purpose and never release acceptance', () => {
    const value = input(), actual = assessPriorityTransition(value);
    assert.equal(actual.status, 'passed');
    assert.deepEqual(actual.target, { samples: 100, medianMs: 250, p95Ms: 500 });
    assert.deepEqual(priorityTransitionTarget, actual.target);
    assert.equal(actual.purpose, 'priority-transition-only');
    assert.equal(actual.releaseAccepted, false);
    assert.equal(actual.fullPerformanceAccepted, false);
    assert.equal(latencyP95(actual, 'node', 'warm-select'), 200);
    const workload = actual.gates.node?.checks['warm-select workload'];
    assert(workload && 'firstQueryMs' in workload);
    assert.equal(workload.firstQueryMs, 3000);
    assert.notEqual(assessPerformanceEvidence(value.platforms.node[0]).status, 'passed');
});
test('retained successful samples cannot conceal this attempt’s unsuccessful collector job', () => {
    for (const status of ['failure', 'cancelled', 'skipped']) {
        const value = input();
        value.collectorAttempt = { runId: '456', runAttempt: '2', eventHeadSha: sourceSha,
            jobs: { node: 'success', python: status } };
        const verdict = assessPriorityTransition(value);
        const missing = status === 'skipped';
        assert.equal(verdict.status, missing ? 'incomplete' : 'failed');
        assert.deepEqual(verdict.collectorAttempt, value.collectorAttempt);
        assert((missing ? verdict.missing : verdict.failures).includes(`python: ordinary priority collector job was ${status}`));
    }
    const value = input();
    value.collectorAttempt = { runId: '456', runAttempt: '0', eventHeadSha: sourceSha,
        jobs: { node: 'success', python: 'success' } };
    assert.throws(() => assessPriorityTransition(value), /exact priority collector run and attempt/iu);
    value.collectorAttempt.runAttempt = '2';
    assert.equal(assessPriorityTransition(value).status, 'passed');
});
test('both ordinary platforms and both raw public routes are mandatory', () => {
    for (const platform of platforms) {
        const missing = input();
        Reflect.deleteProperty(missing.platforms, platform);
        assert.equal(assessPriorityTransition(missing).status, 'incomplete');
        for (const operation of operations) {
            const value = input(), observed = value.platforms[platform][0];
            observed.latency = observed.latency.filter(row => row.operation !== operation);
            if (platform === 'python') {
                assert.equal(assessPriorityTransition(value).status, 'failed');
                observed.durableOriginals = undefined;
            }
            assert.equal(assessPriorityTransition(value).status, 'incomplete');
        }
    }
});
test('median and p95 ceilings apply independently to each platform and public route', () => {
    for (const platform of platforms)
        for (const operation of operations) {
            for (const mutate of [rows => rows.forEach(row => { row.wallNs = 251_000_000; }),
                rows => rows.slice(94).forEach(row => { row.wallNs = 501_000_000; })]) {
                const value = input(), selected = value.platforms[platform][0].latency.find(row => row.operation === operation);
                assert(selected);
                mutate(selected.samples);
                assert.equal(assessPriorityTransition(value).status, 'failed');
            }
        }
});
test('first query is separate and cannot fill a missing warm sample or be blended into it', () => {
    const short = input();
    short.platforms.node[0].latency[0].samples.pop();
    short.platforms.node[0].latency[0].population.operations.pop();
    short.platforms.node[0].functional.rows[0].expectedSha256 = hash(short.platforms.node[0].latency[0].samples.map(row => row.expectedSha256));
    short.platforms.node[0].functional.rows[0].actualSha256 = hash(short.platforms.node[0].latency[0].samples.map(row => row.actualSha256));
    const actual = assessPriorityTransition(short);
    assert.equal(actual.status, 'incomplete');
    assert.equal(latencyP95(actual, 'node', 'warm-select'), null);
    for (const mutate of [row => { Reflect.deleteProperty(row, 'firstQuery'); },
        row => { Reflect.deleteProperty(row.firstQuery, 'publicOperationId'); }]) {
        const value = input();
        mutate(value.platforms.node[0].latency[0]);
        assert.equal(assessPriorityTransition(value).status, 'incomplete');
    }
    const blended = input(), row = blended.platforms.node[0].latency[0];
    row.firstQuery.publicOperationId = row.samples[0].publicOperationId;
    assert.equal(assessPriorityTransition(blended).status, 'failed');
});
test('fixed-value repetition, reused new Runs and changed saved originals cannot qualify', () => {
    for (const mutate of [
        rows => rows.forEach(row => { row.querySha256 = rows[0].querySha256; row.expectedSha256 = rows[0].expectedSha256; row.actualSha256 = rows[0].actualSha256; }),
        rows => { rows[1].runRefSha256 = rows[0].runRefSha256; },
        rows => { rows[1].actualSha256 = hash('wrong'); },
    ]) {
        const value = input();
        mutate(value.platforms.node[0].latency[0].samples);
        assert.notEqual(assessPriorityTransition(value).status, 'passed');
    }
    const saved = input();
    saved.platforms.python[0].latency[1].samples[0].runRefSha256 = hash('another-run');
    assert.equal(assessPriorityTransition(saved).status, 'failed');
    const single = input(), series = single.platforms.python[0].latency[1];
    const original = series.publicWorkload.originals?.[0];
    assert(original);
    series.samples.forEach(row => Object.assign(row, original, { actualSha256: original.expectedSha256 }));
    single.platforms.python[0].functional.rows[1].expectedSha256 = hash(series.samples.map(row => row.expectedSha256));
    single.platforms.python[0].functional.rows[1].actualSha256 = hash(series.samples.map(row => row.actualSha256));
    const collapsed = assessPriorityTransition(single);
    assert.equal(collapsed.status, 'failed');
    assert.match(collapsed.failures.join(' '), /work observations differ from the timed public population/u);
    assert.match(collapsed.missing.join(' '), /varied small query\/results/u);
});
test('the saved distribution reads the first three successful fresh Results in the original order', () => {
    function retarget(report, select) {
        const saved = report.latency[1];
        const declared = report.savedOriginals.map(originalIdentity);
        saved.publicWorkload.originals = declared;
        saved.fixtureSha256 = hash(saved.publicWorkload);
        for (const [index, sample] of saved.samples.entries()) {
            const selected = declared[select(index)];
            Object.assign(sample, selected, { actualSha256: selected.expectedSha256, fixtureSha256: saved.fixtureSha256 });
            Object.assign(saved.population.operations[index], { runRefSha256: selected.runRefSha256, resultRefSha256: selected.resultRefSha256 });
        }
        Object.assign(report.functional.rows[1], { fixtureSha256: saved.fixtureSha256,
            expectedSha256: hash(saved.samples.map(row => row.expectedSha256)), actualSha256: hash(saved.samples.map(row => row.actualSha256)) });
    }
    for (const platform of platforms) {
        const foreign = input(), report = foreign.platforms[platform][0];
        report.savedOriginals[0].runRef.runDefinitionCid = 'sha256:' + hash('foreign durable original');
        retarget(report, index => index % 3);
        assert.match(assessPriorityTransition(foreign).failures.join(' '), /first three successful fresh Results/u);
        const shifted = input();
        retarget(shifted.platforms[platform][0], index => (index + 1) % 3);
        assert.match(assessPriorityTransition(shifted).failures.join(' '), /selected Saved Results are out of order/u);
        const reused = input(), [fresh, saved] = reused.platforms[platform][0].latency;
        saved.samples[0].publicOperationId = saved.population.operations[0].publicOperationId = fresh.samples[0].publicOperationId;
        assert.match(assessPriorityTransition(reused).failures.join(' '), /reused one public operation identity/u);
        const missing = input();
        Reflect.deleteProperty(missing.platforms[platform][0], 'savedOriginals');
        assert.match(assessPriorityTransition(missing).missing.join(' '), /original retained Run and Result references/u);
    }
});
test('fresh and saved timing cannot be stitched from separate ordinary captures', () => {
    const value = input(), original = value.platforms.node[0], split = structuredClone(original);
    original.latency.pop();
    split.latency.shift();
    Object.assign(split, { functional: undefined, boundaries: undefined, prioritySafety: undefined });
    value.platforms.node.push(split);
    assert.match(assessPriorityTransition(value).failures.join(' '), /one retained Host report/u);
});
test('workload identity and functional population cannot be replaced by a different successful oracle', () => {
    for (const mutate of [
        report => {
            const { fixtures } = report.latency[0].publicWorkload;
            assert(fixtures);
            fixtures.push({ querySha256: hash('another query'), expectedSha256: hash('another value') });
        },
        report => { report.functional.rows[0].fixtureSha256 = hash('another fixture'); },
        report => { report.functional.rows[0].expectedSha256 = hash('another passing population'); report.functional.rows[0].actualSha256 = hash('another passing population'); },
        report => { report.latency[0].samples[0].runRefSha256 = report.latency[0].firstQuery.runRefSha256; },
        report => { report.latency[0].samples[0].resultRefSha256 = report.latency[0].firstQuery.resultRefSha256; },
        report => { report.latency[0].samples[1].stateId = 'another-state'; },
    ]) {
        const value = input();
        mutate(value.platforms.node[0]);
        assert.equal(assessPriorityTransition(value).status, 'failed');
    }
    for (const mutate of [report => { Reflect.deleteProperty(report.functional.rows[0], 'fixtureSha256'); },
        report => { Reflect.deleteProperty(report.latency[0].firstQuery, 'runRefSha256'); }]) {
        const value = input();
        mutate(value.platforms.node[0]);
        assert.equal(assessPriorityTransition(value).status, 'incomplete');
    }
});
test('missing current collector metadata is incomplete rather than inferred from fixed SQL', () => {
    for (const key of ['publicWorkload', 'firstQuery']) {
        const value = input();
        Reflect.deleteProperty(value.platforms.node[0].latency[0], key);
        assert.equal(assessPriorityTransition(value).status, 'incomplete');
    }
    const value = input();
    Reflect.deleteProperty(value.platforms.python[0], 'priorityConditions');
    assert.equal(assessPriorityTransition(value).status, 'incomplete');
});
test('diagnostic, profiled, loaded and early-stop data cannot become a phase distribution', () => {
    for (const patch of [{ mode: 'diagnostic' }, { profiled: true }, { load: 'concurrent' }, { stoppedEarly: true }]) {
        const value = input();
        Object.assign(value.platforms.node[0].latency[0], patch);
        assert.equal(assessPriorityTransition(value).status, 'incomplete');
    }
    const value = input();
    Reflect.set(value.platforms.python[0].priorityConditions, 'noCompetingLargeBuild', false);
    assert.equal(assessPriorityTransition(value).status, 'incomplete');
});
test('priority timing must cover the ordered operations inside their original Host', () => {
    const missing = input();
    Reflect.deleteProperty(missing.platforms.python[0], 'priorityTiming');
    assert.equal(assessPriorityTransition(missing).status, 'incomplete');
    const overlap = input(), report = overlap.platforms.node[0];
    const last = report.latency[0].samples.at(-1);
    assert(last);
    report.latency[1].samples[0].publicTiming = { ...last.publicTiming };
    assert.match(assessPriorityTransition(overlap).failures.join(' '), /priority operations overlap/u);
    const closed = input(), original = closed.platforms.python[0];
    original.priorityTiming.closeStartNs = original.latency[0].samples[0].publicTiming.startNs;
    assert.match(assessPriorityTransition(closed).failures.join(' '), /leave their original Host/u);
});
test('mixed source/cohort/environment and wrong section binding are refused', () => {
    for (const mutate of [r => { r.sourceSha = 'b'.repeat(40); },
        r => { r.latency[0].cohortSha256 = hash('other'); }, r => { r.functional.environmentSha256 = hash('other'); }]) {
        const value = input();
        mutate(value.platforms.python[0]);
        assert.throws(() => assessPriorityTransition(value));
    }
    const value = input(), original = value.platforms.python[0];
    value.platforms.python.push(Object.assign(structuredClone(original), { historyProtocolSha256: hash('another-history'), latency: [],
        functional: undefined, structure: undefined, history: undefined, boundaries: undefined, prioritySafety: undefined }));
    assert.equal(assessPriorityTransition(value).status, 'incomplete');
});
test('small transition coverage does not require the full history grid or attribution matrix', () => {
    const value = input();
    assert.equal(value.platforms.node[0].history, undefined);
    assert.equal(value.platforms.node[0].structure, undefined);
    assert.equal(assessPriorityTransition(value).status, 'passed');
    assert.equal(assessHistory([]).status, 'incomplete');
    assert.equal(assessStructure({ operations: [] }).status, 'incomplete');
    assert.notEqual(assessPerformanceEvidence(value.platforms.node[0]).status, 'passed');
});
test('the actual measured population needs bounded temporary and unrelated-scan observations', () => {
    for (const mutate of [r => { Reflect.deleteProperty(r, 'population'); }, r => { Reflect.deleteProperty(r.population, 'temporaryRetained'); },
        r => { Reflect.deleteProperty(r.population.operations[0], 'unrelatedRunRows'); }, r => { r.population.complete = false; },
        r => { r.population.overflow = true; }, r => { Reflect.deleteProperty(r.population, 'operations'); },
        r => { r.population.operations.pop(); }, r => { r.population.readCoverage = 'selected-returned'; },
        r => { Reflect.deleteProperty(r.population.temporaryRetained, 'beforeObservedNs'); }]) {
        const value = input();
        mutate(value.platforms.node[0].latency[0]);
        assert.equal(assessPriorityTransition(value).status, 'incomplete');
    }
    for (const mutate of [r => { r.population.operations[0].unrelatedRunRows = 1; },
        r => { const last = r.population.operations.at(-1); assert(last); last.unrelatedEffectRows = 1; },
        r => { r.population.operations.reverse(); },
        r => { r.population.operations[0].resultRefSha256 = hash('another original Result'); },
        r => { r.population.temporaryRetained.hostId = 'another Host'; },
        r => { r.population.temporaryRetained.beforeObservedNs--; },
        r => { r.population.temporaryRetained.beforeObservedNs++; },
        r => { r.population.temporaryRetained.afterObservedNs--; },
        r => { r.population.temporaryRetained.afterObservedNs++; },
        r => { r.population.temporaryRetained.peakBytes = 65; },
        r => { r.population.temporaryRetained.peakBytes = 8; }]) {
        const value = input();
        mutate(value.platforms.node[0].latency[0]);
        assert.equal(assessPriorityTransition(value).status, 'failed');
    }
});
test('actual Deny, approval, Unknown, recovery and original cleanup remain required', () => {
    for (const key of ['boundaries', 'prioritySafety', 'cleanup']) {
        const value = input();
        Reflect.deleteProperty(value.platforms.node[0], key);
        assert.equal(assessPriorityTransition(value).status, 'incomplete');
    }
    for (const mutate of [r => { r.prioritySafety.rows[0].writesBeforeApproval = 1; },
        r => { const target = r.boundaries.rows.find(row => row.case === 'commit-unknown'); assert(target); target.blindResends = 1; },
        r => { const target = r.boundaries.rows.find(row => row.case === 'reopen-cache-miss'); assert(target); target.newRuns = 1; },
        r => { Reflect.set(r, 'installedPayloadsUnchanged', false); r.packageFailure = 'payload changed'; },
        r => { Reflect.set(r.priorityConditions, 'boundedTemporaryGrowth', false); }]) {
        const value = input();
        mutate(value.platforms.node[0]);
        assert.equal(assessPriorityTransition(value).status, 'failed');
    }
});
test('requested managed Run observations match each timed operation exactly once', () => {
    const value = input(), node = value.platforms.node[0];
    node.historyProtocol = { resourceObservations: { scope: 'managed-run-ledger' } };
    assert.match(assessPriorityTransition(value).missing.join(' '), /requested managed Run observations/u);
    const samples = [node.firstQuery, ...node.latency.flatMap(series => series.samples)];
    const operations = samples.map((sample, index) => ({
        publicOperationId: sample.publicOperationId, runRefSha256: sample.runRefSha256,
        runDefinitionCid: sample.runRefSha256, traceId: hash(['trace', index]).slice(0, 32),
        spanId: hash(['span', index]).slice(0, 16), observationSequence: index + 1, completed: true,
    }));
    const records = operations.map(({ observationSequence: sequence, runDefinitionCid, traceId, spanId }) => ({ sequence, runDefinitionCid, traceId, spanId }));
    node.managedRunObservations = { scope: 'managed-run-ledger', status: 'passed',
        cohortSha256: node.cohortSha256, environmentSha256: node.environmentSha256,
        historyProtocolSha256: node.historyProtocolSha256, operations, records };
    assert.equal(assessPriorityTransition(value).status, 'passed');
    // These two public reads correctly target the same saved Run. Each still
    // needs its own observation; one unused record cannot make the count valid.
    const firstSaved = operations.find(op => op.publicOperationId === 'warm-result-0');
    const repeated = operations.find(op => op.publicOperationId === 'warm-result-3');
    assert(firstSaved && repeated);
    assert.equal(firstSaved.runRefSha256, repeated.runRefSha256);
    const original = { ...repeated };
    Object.assign(repeated, { traceId: firstSaved.traceId, spanId: firstSaved.spanId,
        observationSequence: firstSaved.observationSequence });
    assert.match(assessPriorityTransition(value).failures.join(' '), /managed Run observations differ/u);
    Object.assign(repeated, original);
    records[0].sequence = records[1].sequence;
    assert.match(assessPriorityTransition(value).failures.join(' '), /managed Run observations differ/u);
    delete node.historyProtocol;
    assert.throws(() => assessPriorityTransition(value), /Managed Run observation differs/u);
});
test('below-cap temporary growth fails while stable or released quiescent holdings pass', () => {
    const leaking = input();
    leaking.platforms.node[0].latency[0].population.temporaryRetained.afterBytes = 24;
    assert.equal(assessPriorityTransition(leaking).status, 'failed');
    for (const afterBytes of [16, 0]) {
        const value = input();
        value.platforms.node[0].latency[0].population.temporaryRetained.afterBytes = afterBytes;
        assert.equal(assessPriorityTransition(value).status, 'passed');
    }
});
test('optional detailed regressions cannot hide a reported violation behind missing coverage', () => {
    const structure = input(), r = structure.platforms.node[0];
    r.structure = { cohortSha256: r.cohortSha256, environmentSha256: r.environmentSha256,
        historyProtocolSha256: r.historyProtocolSha256, operations: [{ id: 'one actual observed public call',
                operation: 'warm-select', complete: true, overflow: false, unrelatedRunRows: 0, unrelatedEffectRows: 0,
                fullChecks: [{ kind: 'current-validation', fact: 'same-original', revision: 1, required: true, fullCalls: 2 }] }] };
    assert.equal(assessPriorityTransition(structure).status, 'failed');
    const history = input(), h = history.platforms.node[0];
    h.history = { cohortSha256: h.cohortSha256, environmentSha256: h.environmentSha256,
        historyProtocolSha256: h.historyProtocolSha256, rows: [{ operation: 'warm-select', size: 1, supported: true,
                fixtureSha256: hash('original target'), unrelatedRunRows: 1, unrelatedEffectRows: 0 }] };
    assert.equal(assessPriorityTransition(history).status, 'failed');
    const observed = h.history.rows?.[0];
    assert(observed);
    Reflect.set(observed, 'unrelatedRunRows', 0);
    assert.equal(assessPriorityTransition(history).status, 'passed', 'missing optional grid/counters do not become a new prerequisite');
});
test('CLI has an explicit selection and missing raw artifacts remain nonzero', () => {
    const directory = mkdtempSync(join(tmpdir(), 'actql-priority-assessment-'));
    try {
        const file = join(directory, 'input.json'), output = join(directory, 'output.json');
        writeFileSync(file, JSON.stringify(input()));
        const command = ['scripts/operation-performance.mjs', '--priority-transition', file, '--output', output];
        const unbound = spawnSync(process.execPath, command, { encoding: 'utf8' });
        assert.equal(unbound.status, 1, unbound.stderr);
        const unboundResult = JSON.parse(readFileSync(output, 'utf8'));
        assert.equal(unboundResult.status, 'incomplete');
        assert.equal(unboundResult.ordinaryOriginalsVerified, false);
        assert(unboundResult.missing.includes('retained ordinary producer, package and sample originals'));
        assert.equal(unboundResult.releaseAccepted, false);
        writeFileSync(file, JSON.stringify({ sourceSha, platforms: {} }));
        const missing = spawnSync(process.execPath, ['scripts/operation-performance.mjs', '--priority-transition', file], { encoding: 'utf8' });
        assert.equal(missing.status, 1);
        assert.equal(JSON.parse(missing.stdout).status, 'incomplete');
        writeFileSync(file, JSON.stringify(input()));
        const release = spawnSync(process.execPath, ['scripts/operation-performance.mjs', '--input', file], { encoding: 'utf8' });
        assert.notEqual(release.status, 0);
        assert(!release.stdout.includes('"status": "passed"'));
    }
    finally {
        rmSync(directory, { recursive: true, force: true });
    }
});
