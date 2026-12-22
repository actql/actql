import assert from 'node:assert/strict';
import test from 'node:test';
import {readFileSync} from 'node:fs';
import {compileFunction} from 'node:vm';
import {parse} from 'acorn';
import * as hostRuntime from '../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js';

type AstNode = Readonly<{
  type: string; start: number; end: number; method?: boolean;
  key?: Readonly<{name?: string}>; id?: Readonly<{name?: string}>;
  init?: AstNode; arguments?: readonly AstNode[]; properties?: readonly AstNode[];
}>;
type Frame = {resources?: object; selecting?: boolean; closed: boolean};
type Managed = Frame & {
  runtime?: object; prepared: object; request: object; value: object;
  definitionOriginal: {definition: object};
};
type EffectRuntime = {
  clientRequestRelation?(actual: unknown, original: unknown): number;
  strategyPublicationContractIdentity?(original: unknown): string;
};
type FactoryOptions = Readonly<{
  request: unknown; runDefinition: unknown; managed?: unknown; control: unknown;
  retain(view: object): void; retired(view: object): void; assertCurrent(): void;
}>;
type FramePort = (runtime: unknown, request: unknown, definition: unknown, limits: unknown,
  managed: Managed | undefined, current: () => void, retain: (view: object) => void) => object;
type RetirementPort = (runtime: unknown, request: unknown, definition: unknown, limits: unknown,
  current: () => void, retain: (view: object) => void) => object;
type CaptureResource = Readonly<{close(): boolean | Promise<boolean>; status?(): {pending: boolean}}>;
type InstalledCustody = Readonly<{
  attach(resource: Readonly<{releaseInputs(): void; dispose(): void}>): void;
  attachPhysical(resource: Readonly<{close(): unknown; cleanup(): unknown; cleanupPending(): boolean}>): void;
  retainRecoveryResources(resources: CaptureResource): void;
  requireRelease(release: () => void): void;
  cleanup(): Promise<boolean>;
  cleanupPending(): boolean;
}>;
type CustodyConstructor = (original: unknown, physical?: boolean) => InstalledCustody;
type RecoveryRequest = Readonly<{
  requestIdentity: unknown; runDefinition: unknown; retain(resource: CaptureResource): void;
}>;
type RecoveryOverrides = Readonly<{
  retainRecoveryResources?(resource: CaptureResource): void;
  prepareRecoveryResources?(options: RecoveryRequest): CaptureResource;
  restoreOriginal?(): Readonly<{assertUpdateSelectionCurrent(): void}>;
}>;

// Execute the exact installed Host/custody bodies. Core/Journal/physical
// observations below are explicit original ports, not normal installation,
// new Common funding or a physical child ACK inferred from a Promise.
const source = (name: string) => readFileSync(new URL(name, import.meta.url), 'utf8');
function nodes(ast: unknown, select: (node: AstNode) => boolean) {
  const found: AstNode[] = [];
  const visit = (value: AstNode | null | undefined) => {
    if (!value || typeof value !== 'object') return;
    if (typeof value.type === 'string' && select(value)) found.push(value);
    for (const child of Object.values(value)) {
      if (Array.isArray(child)) child.forEach(visit);
      else if (child && typeof child === 'object') visit(child as AstNode);
    }
  };
  visit(ast as AstNode); return found;
}
const method = (text: string, ast: unknown, name: string) => {
  const selected = nodes(ast, node => node.type === 'Property' && node.method! && node.key!.name === name);
  assert.equal(selected.length, 1, name); return text.slice(selected[0].start, selected[0].end);
};
const declaration = (text: string, name: string) => {
  const selected = nodes(parse(text, {ecmaVersion:'latest', sourceType:'module'}),
    node => node.type === 'FunctionDeclaration' && node.id?.name === name);
  assert.equal(selected.length, 1, name); return text.slice(selected[0].start, selected[0].end);
};
const construct = <Value,>(body: string, ports: Readonly<Record<string, unknown>>) =>
  compileFunction(body, Object.keys(ports))(...Object.values(ports)) as Value;
const error = (code: string) => Object.assign(new Error(code), {code});
const cid = (value: string) => 'sha256:' + value.repeat(64);






function recoveryFixture() {
  const text = source('./effect-run-recovery.mjs'), request = {}, definition = {identity:cid('3')};
  const retained = {runDefinition:definition, requestIdentity:request};
  const moon = {clientRequestAuthorityScopeCid:() => cid('2'), clientRequestCallerId:() => 'request',
    clientRequestLogicalScope:() => ({})};
  let recovered = 0, completed = false;
  const control = {}, captureRefusals = new WeakSet();
  class PublicationStoreError extends Error {}
  const ports = {runtimeCore:() => ({publicationControl:control}), runUpdateSelectionCid:() => undefined,
    originalUpdateTargetSelectionsCid:assert.fail, captureRefusals, PublicationStoreError,
    recoverCompletedEffectfulComputation:async (_options: unknown, resource: unknown) => {
      assert.ok(resource); recovered++; completed = true; return {};
    }, cid:(value: string) => /^sha256:[0-9a-f]{64}$/.test(value),
    text:(value: unknown) => typeof value === 'string' && value.length > 0, fail:(code: string) => {throw error(code);}};
  const recover = construct<(options: unknown, runtime: () => Promise<unknown>) => Promise<unknown>>(
    `${declaration(text, 'recoverAdmittedEffectRun')}; return recoverAdmittedEffectRun;`, ports);
  const options = {requests:{lookupOwnedDefinition:() => retained}, store:{storeAuthorityCid:cid('4')},
    key:{namespaceId:'local', authorityScopeCid:cid('2'), requestId:'request', runDefinitionCid:cid('3')},
    principalId:'owner', authorizeEvidenceRead:() => true,
    contractLimits:{maxWireBytes:1000,maxNodes:100,maxDepth:32}};
  return {options, request, definition, recover:(overrides: RecoveryOverrides) => recover({...options,...overrides}, async () => moon),
    get recovered() {return recovered;}, get completed() {return completed;}};
}

test('actual admitted recovery transfers reservation before failed constructor and preserves original failure', async () => {
  const f = recoveryFixture(), primary = new Error('original constructor'); let transferred: CaptureResource | undefined, closes = 0;
  const resource = {async close() {closes++; return false;}};
  await assert.rejects(f.recover({retainRecoveryResources: original => {transferred = original;},
    prepareRecoveryResources(options) {
      assert.equal(options.requestIdentity, f.request); assert.equal(options.runDefinition, f.definition);
      options.retain(resource); assert.equal(transferred, resource); throw primary;
    }}), cause => cause === primary);
  assert.equal(f.recovered, 0); assert.equal(closes, 1);
});

test('actual admitted recovery post-construction current refusal closes SAME resource and keeps primary', async () => {
  const f = recoveryFixture(), primary = new Error('original current changed'); let closes = 0;
  const resource = {begin() {}, reserve() {}, finish() {}, retainCleanup() {}, async close() {closes++; return false;}};
  await assert.rejects(f.recover({restoreOriginal:() => ({assertUpdateSelectionCurrent() {if (f.completed) throw primary;}}),
    prepareRecoveryResources(options) {options.retain(resource); return resource;}}), cause => cause === primary);
  assert.equal(f.recovered, 1); assert.equal(closes, 1);
});
