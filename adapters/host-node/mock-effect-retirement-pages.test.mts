import assert from 'node:assert/strict';
import {mkdtemp, readFile, rm} from 'node:fs/promises';
import {registerHooks} from 'node:module';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import {DatabaseSync} from 'node:sqlite';
import test from 'node:test';
import {setTimeout as delay} from 'node:timers/promises';
import {inspect} from 'node:util';
import {scaffoldProject} from '../../packages/native-cli/lib/project-scaffold.mjs';
import type {Client} from '../../packages/sdk/index.mjs';
import {createHostObservationConnection} from '../host-common/observation.mjs';
import {localSqliteCombinedFormat} from '../store-local/local-sqlite-format.generated.mjs';

const runtime = new URL('../../_build/js/release/build/connectors_builtin_node/connectors_builtin_node.js',
  import.meta.url).href;
const receiver = `${import.meta.url}?effect-retirement-reader`;
const hooks = registerHooks({
  resolve(specifier, context, next) {
    const resolved = next(specifier, context);
    return resolved.url === runtime && context.parentURL !== receiver
      ? {...resolved, url: receiver, shortCircuit: true} : resolved;
  },
  load(url, context, next) {
    if (url !== receiver) return next(url, context);
    return {format: 'module', shortCircuit: true, source: `
      import {
        clientReadNodeEffectSourceRetirementPage as sources,
        clientReadNodeEffectCaptureRetirementPage as captures,
      } from ${JSON.stringify(runtime)};
      export * from ${JSON.stringify(runtime)};
      export const reader = {};
      export function clientReadNodeEffectSourceRetirementPage(journal, cursor) {
        reader.before?.('Source', cursor);
        return sources(journal, cursor);
      }
      export function clientReadNodeEffectCaptureRetirementPage(journal, cursor) {
        reader.before?.('Capture', cursor);
        return captures(journal, cursor);
      }
    `};
  },
});
test.after(() => hooks.deregister());
type PageKind = 'Source' | 'Capture';
const {reader} = await import(receiver) as {reader: {before?(kind: PageKind, cursor: string): void}};
const {connectEmbeddedLocal} = await import('./embedded-local.mjs');
const {stateDirectory, journalDatabaseFile} = localSqliteCombinedFormat.storeLocation;

for (const failed of ['Source', 'Capture'] as const) {
  test(`a reopened Mock Host retries the first Effect ${failed} page without a submission`, async t => {
    const directory = await mkdtemp(join(tmpdir(), 'mock-effect-retirement-'));
    const project = scaffoldProject(join(directory, 'project'), 'churn-risk-mock');
    const cwd = process.cwd();
    let client: Client | undefined;
    try {
      process.chdir(project.directory);
      const observation = createHostObservationConnection({include: ['run'], deliver() {}});
      const open = () => connectEmbeddedLocal({mode: 'local', owner: 'local', profile: 'mock',
        installation: {directory: '.actql', observation, authorization: {observe() {}}}});
      const savedData = await readFile('mock/data.json', 'utf8');
      client = await open();
      const source = await readFile('churn-risk.aql', 'utf8');
      const run = await client.startSource(source, {format: 'aql', stopBefore: 'commit'});
      const state = await run.wait({signal: AbortSignal.timeout(10_000)});
      assert.equal(state.status, 'waiting_checkpoint');
      assert.ok(state.checkpoint);
      const {items} = await client.checkpoints({checkpointId: state.checkpoint.id});
      assert.equal(items.length, 1);
      await client.close();
      client = undefined;

      const journal = join('.actql', stateDirectory, journalDatabaseFile);
      const captures = () => {
        const db = new DatabaseSync(journal, {readOnly: true});
        try {return Number(db.prepare("SELECT count(*) AS n FROM actql_records WHERE namespace = 'effect_capture_custody'").get()?.n);}
        finally {db.close();}
      };
      assert.ok(captures() > 0);
      t.mock.timers.enable({apis: ['Date'], now: Date.parse(items[0]!.expiresAt) + 1});
      const cursors: Record<PageKind, string[]> = {Source: [], Capture: []};
      const refusal = new Error(`Test unavailable first Effect ${failed} page`);
      reader.before = (kind, cursor) => {
        cursors[kind].push(cursor);
        if (kind === failed && cursors[kind].length === 1) throw refusal;
      };
      client = await open();
      const signal = AbortSignal.timeout(5_000);
      try {
        while (cursors[failed].length < 2 || captures() !== 0) {
          await delay(25, undefined, {signal});
        }
      } catch (cause) {
        throw new Error(`Mock retirement stalled with ${JSON.stringify(cursors)} and ${captures()} retained captures`, {cause});
      }
      assert.deepEqual(cursors[failed].slice(0, 2), ['', '']);
      assert.ok(cursors.Source.length > 0 && cursors.Capture.length > 0);
      assert.equal(await readFile('mock/data.json', 'utf8'), savedData);
      const restored = await client.attach(run.ref);
      assert.equal((await restored.status()).status, 'cancelled');
    } catch (cause) {
      t.diagnostic(inspect(cause, {depth: 3}));
      throw cause;
    } finally {
      delete reader.before;
      try {await client?.close();}
      finally {
        process.chdir(cwd);
        await rm(directory, {recursive: true, force: true});
      }
    }
  });
}
