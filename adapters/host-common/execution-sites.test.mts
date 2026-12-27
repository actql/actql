import test from 'node:test';
import assert from 'node:assert/strict';
import {
  beginExecutionSiteTeardown,
  bindExecutionSiteCandidate,
  createInProcessExecutionSite,
  executionSiteCandidate,
  executionSitePlacements,
  executionSiteStatus,
  installExecutionSites as installProductExecutionSites,
  prepareExecutionSitePolicy,
  releaseExecutionSiteHolding,
  retainExecutionSiteHolding,
  revokeExecutionSite,
  settleExecutionSiteOperation,
  startExecutionSiteOperation,
} from './execution-sites.mjs';
import {createExecutionSiteControlFixture} from
  './execution-site-control.fixture.mjs';
const managedMemoryTransferContract = Object.freeze({
  version: 'actql-managed-transfer-provider/0.1',
  codec: 'actql-managed-row-wire-batches/0.1',
  preservationRule: 'actql-ordered-row-wire-value-preservation/0.1',
  trustBoundary: 'host-adopted-in-process-immutable-generation/0.1',
  integrityModel: 'typed-value-order-and-occurrence-preservation',
  contentDigest: 'not-established',
  logicalIdentity: 'unestablished',
});

type TransferProvider = NonNullable<NonNullable<Parameters<typeof prepareExecutionSitePolicy>[0]>['transferProvider']>;
type Contributions = Parameters<typeof installProductExecutionSites>[1];
type AcceptedCandidate = Extract<ReturnType<typeof executionSiteCandidate>, {excluded: undefined}>;

const transferProvider = (provider: Omit<TransferProvider, 'contract'>) => Object.freeze({
  contract: managedMemoryTransferContract,
  ...provider,
});
const siteControl = createExecutionSiteControlFixture();

const site = (key: string, generation = 1, extra: Parameters<typeof createInProcessExecutionSite>[0] = {}) => {
  const value = createInProcessExecutionSite({
    key,
    generation,
    runtimeRevision: 'test-runtime/1',
    ...extra,
  });
  installProductExecutionSites(
    prepareExecutionSitePolicy({sites: [value]}),
    [Object.freeze({registration: {}, managedSelectionKey: 'fixture'})],
    siteControl,
  );
  return value;
};
const contribution = (key: string) => Object.freeze({
  registration: Object.freeze({}),
  managedSelectionKey: key,
});
const installExecutionSites = (policy: object, contributions: Contributions) =>
  installProductExecutionSites(policy, contributions, siteControl);

test('Site placement is independent from implementation registration', () => {
  const a = site('a');
  const b = site('b');
  const first = contribution('first');
  const second = contribution('second');
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [a, b],
    placements: new Map([
      ['first', [a, b]],
      ['second', [b]],
    ]),
  }), [first, second]);
  assert.deepEqual(executionSitePlacements(installation, first), [a, b]);
  assert.deepEqual(executionSitePlacements(installation, second), [b]);
});

test('Site candidates admit source-free task zero and its later output', () => {
  const source = site('source-free-zero');
  const destination = site('source-free-consumer');
  const implementation = contribution('source-free');
  const material = {};
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [source, destination],
    placements: new Map([['source-free', [source, destination]]]),
    transferProvider: transferProvider({
      estimate: value => value === material ? {
        transferBytes: 1n, retainedBytes: 1n, executionBytes: 1n,
      } : undefined,
      copy() {},
    }),
  }), [implementation]);
  const root = executionSiteCandidate({
    installation, contribution: implementation, site: source, task: 0,
    registration: implementation.registration, inputs: [],
    durationMilliseconds: 1n,
  })!;
  assert.equal(root.excluded, undefined);
  assert.ok(bindExecutionSiteCandidate(root));
  const consumer = executionSiteCandidate({
    installation, contribution: implementation, site: destination, task: 1,
    registration: implementation.registration,
    inputs: [{task: 0, material: {}, site: source,
      siteMaterial: material, materialGeneration: {}}],
    durationMilliseconds: 1n, acceptsSiteTransfer: true,
  })!;
  assert.equal(consumer.excluded, undefined);
  assert.equal(consumer.transfers.length, 1);
  assert.throws(() => executionSiteCandidate({
    installation, contribution: implementation, site: source, task: -1,
    registration: implementation.registration, inputs: [],
    durationMilliseconds: 1n,
  }), {code: 'InvalidExecutionSiteCandidate'});
});

test('candidate comparison facts are pure and missing estimates are explicit', () => {
  const a = site('a');
  const b = site('b', 1, {startupMilliseconds: 2n,
    transferMilliseconds: 3n});
  const implementation = contribution('implementation');
  const source = {};
  const input = Object.freeze({
    task: 1,
    material: {},
    site: a,
    siteMaterial: source,
    materialGeneration: {},
  });
  const withoutEstimate = installExecutionSites(prepareExecutionSitePolicy({
    sites: [a, b],
    placements: new Map([['implementation', [b]]]),
    transferProvider: transferProvider({estimate: () => undefined, copy() {}}),
  }), [implementation]);
  assert.equal(executionSiteCandidate({
    installation: withoutEstimate,
    contribution: implementation,
    site: b,
    task: 2,
    registration: implementation.registration,
    inputs: [input],
    durationMilliseconds: 5n,
    acceptsSiteTransfer: true,
  })!.excluded, 'MissingTransferEstimate');

  const estimate = Object.freeze({
    transferBytes: 10n,
    retainedBytes: 20n,
    executionBytes: 30n,
  });
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [a, b],
    placements: new Map([['implementation', [b]]]),
    transferProvider: transferProvider({
      estimate: value => value === source ? estimate : undefined,
      copy() {},
    }),
  }), [implementation]);
  const candidate = executionSiteCandidate({
    installation,
    contribution: implementation,
    site: b,
    task: 2,
    registration: implementation.registration,
    inputs: [input],
    durationMilliseconds: 5n,
    acceptsSiteTransfer: true,
  })!;
  assert.equal(candidate.excluded, undefined);
  assert.equal(candidate.durationMilliseconds, 10n);
  assert.equal(candidate.transfers[0].estimate, estimate);
  const duplicate = executionSiteCandidate({
    installation,
    contribution: implementation,
    site: b,
    task: 2,
    registration: implementation.registration,
    inputs: [input, input],
    durationMilliseconds: 5n,
    acceptsSiteTransfer: true,
  }) as AcceptedCandidate;
  assert.equal(duplicate.durationMilliseconds, 10n,
    'one exact physical Transfer is not estimated twice for duplicate logical ports');
  assert.equal(duplicate.transfers.length, 2,
    'logical input occurrences remain independently represented');
  assert.equal(duplicate.transfers[1].sharedWith, input);
  const distinct = Object.freeze({...input, siteMaterial: source,
    materialGeneration: {}});
  const separate = executionSiteCandidate({
    installation,
    contribution: implementation,
    site: b,
    task: 2,
    registration: implementation.registration,
    inputs: [input, distinct],
    durationMilliseconds: 5n,
    acceptsSiteTransfer: true,
  }) as AcceptedCandidate;
  assert.equal(separate.durationMilliseconds, 13n,
    'physically distinct generations keep separate Transfer cost');
  assert.equal(executionSiteStatus(a).activeOperations, 0,
    'support and estimation must not acquire Site resources');
  assert.equal(executionSiteStatus(b).activeOperations, 0);
});

test('Site candidate facts fit the portable signed 64-bit boundary', () => {
  const tooLarge = 9223372036854775808n;
  assert.throws(() => createInProcessExecutionSite({
    key: 'oversized-duration',
    generation: 1,
    runtimeRevision: 'test-runtime/1',
    startupMilliseconds: tooLarge,
  }), {code: 'InvalidExecutionSite'});

  const source = site('bounded-source');
  const destination = site('bounded-destination');
  const implementation = contribution('bounded-implementation');
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [source, destination],
    placements: new Map([['bounded-implementation', [destination]]]),
    transferProvider: transferProvider({
      estimate: () => ({
        transferBytes: tooLarge,
        retainedBytes: 1n,
        executionBytes: 1n,
      }),
      copy() {},
    }),
  }), [implementation]);
  assert.throws(() => executionSiteCandidate({
    installation,
    contribution: implementation,
    site: destination,
    task: 2,
    registration: implementation.registration,
    inputs: [Object.freeze({
      task: 1,
      material: {},
      site: source,
      siteMaterial: {},
      materialGeneration: {},
    })],
    durationMilliseconds: 1n,
    acceptsSiteTransfer: true,
  }), {code: 'InvalidTransferEstimate'});
});

test('binding rechecks Site state and teardown waits for live owners', () => {
  const a = site('a', 4, {maxConcurrentOperations: 1});
  const implementation = contribution('implementation');
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [a], placements: new Map([['implementation', [a]]]),
  }), [implementation]);
  const candidate = executionSiteCandidate({
    installation,
    contribution: implementation,
    site: a,
    task: 1,
    registration: implementation.registration,
    inputs: [],
    durationMilliseconds: 0n,
  })!;
  const operation = startExecutionSiteOperation(
    bindExecutionSiteCandidate(candidate),
  );
  const holding = retainExecutionSiteHolding(a, {});
  assert.equal(beginExecutionSiteTeardown(a).teardownComplete, false);
  assert.throws(() => bindExecutionSiteCandidate(candidate), {
    code: 'StaleExecutionSiteBinding',
  });
  assert.equal(settleExecutionSiteOperation(operation), true);
  assert.equal(executionSiteStatus(a).teardownComplete, false);
  assert.equal(releaseExecutionSiteHolding(holding), true);
  assert.equal(executionSiteStatus(a).teardownComplete, true);
});

test('candidate and binding retain exact registration and source Site generation', () => {
  const source = site('source');
  const destination = site('destination');
  const implementation = Object.freeze({
    registration: {},
    managedSelectionKey: 'implementation',
  });
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [source, destination],
    placements: new Map([['implementation', [destination]]]),
    transferProvider: transferProvider({
      estimate: () => ({
        transferBytes: 1n,
        retainedBytes: 1n,
        executionBytes: 1n,
      }),
      copy() {},
    }),
  }), [implementation]);
  const input = Object.freeze({
    task: 1,
    material: {},
    site: source,
    siteMaterial: {},
    materialGeneration: {},
  });
  assert.throws(() => executionSiteCandidate({
    installation,
    contribution: implementation,
    site: destination,
    task: 2,
    registration: {},
    inputs: [input],
    durationMilliseconds: 1n,
    acceptsSiteTransfer: true,
  }), {code: 'InvalidExecutionSiteCandidate'});
  const candidate = executionSiteCandidate({
    installation,
    contribution: implementation,
    site: destination,
    task: 2,
    registration: implementation.registration,
    inputs: [input],
    durationMilliseconds: 1n,
    acceptsSiteTransfer: true,
  })!;
  revokeExecutionSite(source);
  assert.throws(() => bindExecutionSiteCandidate(candidate), {
    code: 'StaleExecutionSiteBinding',
  });
});

test('binding rechecks the selected Transfer estimate before dispatch', () => {
  const source = site('source');
  const destination = site('destination');
  const implementation = contribution('implementation');
  const material = {};
  const estimate = Object.freeze({
    transferBytes: 1n,
    retainedBytes: 2n,
    executionBytes: 3n,
  });
  let current: typeof estimate | undefined = estimate;
  const installation = installExecutionSites(prepareExecutionSitePolicy({
    sites: [source, destination],
    placements: new Map([['implementation', [destination]]]),
    transferProvider: transferProvider({
      estimate: value => value === material ? current : undefined,
      copy() {},
    }),
  }), [implementation]);
  const candidate = executionSiteCandidate({
    installation,
    contribution: implementation,
    site: destination,
    task: 2,
    registration: implementation.registration,
    inputs: [{task: 1, material: {}, site: source, siteMaterial: material,
      materialGeneration: {}}],
    durationMilliseconds: 1n,
    acceptsSiteTransfer: true,
  })!;
  current = undefined;
  assert.throws(() => bindExecutionSiteCandidate(candidate), {
    code: 'StaleExecutionSiteBinding',
  });
  assert.equal(executionSiteStatus(source).activeTransfers, 0);
  assert.equal(executionSiteStatus(destination).activeTransfers, 0);
});
