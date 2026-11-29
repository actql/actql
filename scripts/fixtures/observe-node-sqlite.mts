import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile, realpath} from 'node:fs/promises';
import {Session, type Debugger, type Runtime} from 'node:inspector';
import {DatabaseSync,StatementSync} from 'node:sqlite';
import {pathToFileURL} from 'node:url';

const hookName = 'actql.s0.node.count';
const globalHook = Symbol.for(hookName);
const digest = (bytes: Buffer) => createHash('sha256').update(bytes).digest('hex');
export type SourcePoint = Readonly<{
  name: string; category: string; path: string; displayPath?: string; sha256: string;
  line: number; statement: string;
}>;
type Site = (SourcePoint & {url: string; native?: false}) |
  Readonly<{name: string; category: string; native: true; path: 'node:sqlite'}>;
type Phase = {operation: string; name: string; counts: number[]};
type Counter = Readonly<{
  pid: number; operation: string; phase: string; sequence: number; counter: string; site: string;
}>;
type Commands = {
  'Debugger.enable': [{}, Debugger.EnableReturnType];
  'Debugger.setBreakpointByUrl': [Debugger.SetBreakpointByUrlParameterType, Debugger.SetBreakpointByUrlReturnType];
  'Debugger.setBreakpointOnFunctionCall':
    [{objectId: string; condition: string}, {breakpointId: string}];
  'Debugger.removeBreakpoint': [Debugger.RemoveBreakpointParameterType, void];
  'Runtime.evaluate': [Runtime.EvaluateParameterType, Runtime.EvaluateReturnType];
  'Runtime.releaseObjectGroup': [Runtime.ReleaseObjectGroupParameterType, void];
};
const sqliteWatches = [
  [DatabaseSync, 'open', 'sqlite_open'],
  [DatabaseSync, 'close', 'sqlite_close'],
  [DatabaseSync, 'prepare', 'sqlite_prepare'],
  [DatabaseSync, 'exec', 'sqlite_exec'],
  [StatementSync, 'get', 'sqlite_execute'],
  [StatementSync, 'all', 'sqlite_execute'],
  [StatementSync, 'run', 'sqlite_execute'],
  [StatementSync, 'iterate', 'sqlite_execute'],
] as const;

function classifyStatement(fallback: string, sql: unknown) {
  if (fallback !== 'sqlite_exec' && fallback !== 'sqlite_execute') return fallback;
  if (typeof sql !== 'string') return 'sqlite_unclassified';
  if (fallback === 'sqlite_exec' && sql.trimEnd().replace(/;$/u,'').includes(';')) {
    return 'sqlite_exec_batch';
  }
  const keyword = /^\s*([a-z]+)/iu.exec(sql)?.[1]?.toUpperCase();
  if (keyword === undefined) return 'sqlite_unclassified';
  if (keyword === 'SELECT') return 'sqlite_select';
  if (['INSERT','UPDATE','DELETE','REPLACE'].includes(keyword)) return 'sqlite_write';
  if (['CREATE','DROP','ALTER'].includes(keyword)) return 'sqlite_schema';
  if (['BEGIN','COMMIT','ROLLBACK','SAVEPOINT','RELEASE'].includes(keyword)) {
    return 'sqlite_transaction_' + keyword.toLowerCase();
  }
  if (keyword === 'PRAGMA') return 'sqlite_pragma';
  return 'sqlite_unclassified';
}

export async function observeNodeSites(points: readonly SourcePoint[], {maxEvents}: {maxEvents: number}) {
  assert(Number.isSafeInteger(maxEvents) && maxEvents > 0);
  assert.equal(Object.hasOwn(globalThis, globalHook), false);
  const names = new Set(points.map(point => point.name));
  assert.equal(names.size, points.length);
  const configured: Site[] = await Promise.all(points.map(async point => {
    const path = await realpath(point.path);
    const bytes = await readFile(path);
    assert.equal(digest(bytes), point.sha256, point.name);
    const source = bytes.toString('utf8').split('\n');
    assert.equal(source[point.line - 1]?.trim(), point.statement, point.name);
    return {...point, url: pathToFileURL(path).href};
  }));
  const nativeOffset = configured.length;
  const installedMethods = sqliteWatches.map(([owner, method, category]) => {
    const value = Object.getOwnPropertyDescriptor(owner.prototype, method)?.value;
    assert.equal(typeof value, 'function');
    const name = 'node:sqlite ' + owner.name + '.prototype.' + method;
    assert(!names.has(name), name);
    configured.push({name, category, native: true, path:'node:sqlite'});
    return value;
  });
  const session = new Session();
  const scripts = new Map<string, string>();
  const resolutions = new Map<string, Debugger.Location[]>();
  const recorded = new Map<string, Phase>();
  const handles = new Map<string, string>();
  const events: Counter[] = [];
  let phase: Phase | null = null;
  let dropped = 0;
  const mark = (index: number, sql: unknown) => {
    if (phase === null || !Number.isInteger(index) || !configured[index]) return;
    if (events.length === maxEvents) {
      dropped += 1;
      return;
    }
    const {name, category, native} = configured[index];
    phase.counts[index] += 1;
    events.push({pid: process.pid, operation: phase.operation, phase: phase.name,
      sequence: events.length + 1, counter: native ? classifyStatement(category, sql) : category, site: name});
  };
  Object.defineProperty(globalThis, globalHook, {
    configurable: true,
    value: Object.freeze({mark, installedMethods}),
  });
  session.connect();
  const post = <Method extends keyof Commands>(method: Method, params: Commands[Method][0]) =>
    new Promise<Commands[Method][1]>((resolve, reject) => {
      session.post(method, params, (error, value) => error ? reject(error) : resolve(value as Commands[Method][1]));
    });
  const resolve = ({breakpointId, location}: Debugger.BreakpointResolvedEventDataType) => {
    const list = resolutions.get(breakpointId) ?? [];
    list.push(location);
    resolutions.set(breakpointId, list);
  };
  session.on('Debugger.breakpointResolved', ({params}) => resolve(params));
  session.on('Debugger.scriptParsed', ({params}) => scripts.set(params.scriptId, params.url));
  try {
    await post('Debugger.enable', {});
    for (const [index, point] of configured.entries()) {
      const hook = `globalThis[Symbol.for(${JSON.stringify(hookName)})]`;
      if (point.native) {
        const nativeIndex = index - nativeOffset;
        const key = sqliteWatches[nativeIndex][1];
        const sql = key === 'exec' ? 'arguments[0]' :
          point.category === 'sqlite_execute' ? 'this.sourceSQL' : 'undefined';
        const {result} = await post('Runtime.evaluate', {
          expression:`${hook}.installedMethods[${nativeIndex}]`, objectGroup:hookName,
        });
        assert.equal(result.type, 'function');
        assert(result.objectId);
        const {breakpointId} = await post('Debugger.setBreakpointOnFunctionCall', {
          objectId:result.objectId,condition:`(${hook}.mark(${index},${sql}), false)`,
        });
        handles.set(point.name,breakpointId);
        continue;
      }
      const {breakpointId, locations} = await post('Debugger.setBreakpointByUrl', {
        url: point.url, lineNumber: point.line - 1, columnNumber: 0,
        condition: `(${hook}.mark(${index}), false)`,
      });
      handles.set(point.name, breakpointId);
      for (const location of locations) resolve({breakpointId, location});
    }
    return Object.freeze({
      async phase<Result>(operation: string, name: string, callback: () => Result | Promise<Result>): Promise<Result> {
        assert.equal(phase, null);
        const key = JSON.stringify([operation, name]);
        assert.equal(recorded.has(key), false);
        phase = {operation, name, counts: Array(configured.length).fill(0)};
        recorded.set(key, phase);
        try {return await callback();}
        finally {phase = null;}
      },
      async finish() {
        for (const id of handles.values()) await post('Debugger.removeBreakpoint', {breakpointId: id});
        await post('Runtime.releaseObjectGroup',{objectGroup:hookName});
        const sites = configured.map(point => {
          if (point.native) return {name:point.name,category:point.category,path:point.path,status:'observed'};
          const locations = resolutions.get(handles.get(point.name)!) ?? [];
          const resolved = locations.length > 0;
          for (const location of locations) {
            assert.equal(scripts.get(location.scriptId), point.url, point.name);
            assert.equal(location.lineNumber + 1, point.line, point.name);
          }
          return {name: point.name, category: point.category, sha256: point.sha256, line: point.line,
            path: point.displayPath ?? point.path, status: resolved ? 'observed' : 'unresolved'};
        });
        return {sites, events, dropped, phases: [...recorded.values()].map(({operation, name, counts}) => ({
          operation, phase: name,
          counts: Object.fromEntries(sites.map((site, index) => [
            site.name, site.status === 'observed' && dropped === 0 ? counts[index] : null,
          ])),
        }))};
      },
      close() {
        session.disconnect();
        Reflect.deleteProperty(globalThis, globalHook);
      },
    });
  } catch (error) {
    session.disconnect();
    Reflect.deleteProperty(globalThis, globalHook);
    throw error;
  }
}
