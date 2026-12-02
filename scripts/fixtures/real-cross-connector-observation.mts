// Test-only pass-through observation of the actual installed transports. It
// provides no data, token, credential, Source evidence or result replacement.
import assert from 'node:assert/strict';
import https from 'node:https';
import childProcess from 'node:child_process';
import {syncBuiltinESMExports} from 'node:module';

// The adapters forward the original receiver and arguments, including native overloads.
type OriginalFunction = (...args: never[]) => unknown;
type Manifest = {bucket: string; prefix: string; limits: {
  maxDurationMs: number; maxRequests: number; maxResponseBytes: number}};
type RequestOptions = {protocol: string; hostname: string; method: string; path: string};
type Response = {on(event: 'data', listen: (chunk: Uint8Array) => void): unknown};
type PhysicalRequest = {destroy(error: Error): unknown; once(event: 'close', listen: () => void): unknown};
type GcsObservationOptions<Request> = {request: Request; manifest: Manifest;
  now?: () => number; forbidden?: boolean; signal?: AbortSignal};
type DuckDbConnection = {extractStatements(sql: string): Promise<DuckDbExtraction>};
type DuckDbExtraction = {prepare(index: number): Promise<DuckDbStatement>};
type DuckDbStatement = {stream(...args: never[]): unknown};
type DuckDbModule = {DuckDBConnection: {prototype: DuckDbConnection};
  DuckDBExtractedStatements: {prototype: DuckDbExtraction}; DuckDBPreparedStatement: {prototype: DuckDbStatement}};

export function tableWorkerSpawnObserver<Spawn extends OriginalFunction>({spawn, entry, forbidden = false}:
  {spawn: Spawn; entry: string; forbidden?: boolean}) {
  let workerStarts = 0;
  return Object.freeze({spawn: function(this: unknown, executable: string, args?: readonly string[]) {
    if (args?.[0] === entry) {
      workerStarts++;
      assert(!forbidden, 'Terminal attachment must not restart the physical Table worker');
    }
    return Reflect.apply(spawn, this, arguments);
  } as unknown as Spawn, observation: () => ({workerStarts})});
}

export function observeInstalledTableWorkers(entry: string, {forbidden = false} = {}) {
  const original = childProcess.spawn;
  const observer = tableWorkerSpawnObserver({spawn: original, entry, forbidden});
  childProcess.spawn = observer.spawn;
  syncBuiltinESMExports();
  return {...observer, close() {
    assert.equal(childProcess.spawn, observer.spawn);
    childProcess.spawn = original;
    syncBuiltinESMExports();
  }};
}

export function gcsMetadataRequestObserver<Request extends OriginalFunction>({request, manifest, now = Date.now,
  forbidden = false, signal}: GcsObservationOptions<Request>) {
  let requests = 0, responses = 0, responseBytes = 0;
  const started = now();
  const active = new Set<PhysicalRequest>();
  const observed = function(this: unknown, options: RequestOptions, callback: (response: Response) => void) {
    if (options?.hostname !== 'storage.googleapis.com') return Reflect.apply(request, this, arguments);
    assert(!forbidden, 'Restoration must not reopen GCS');
    signal?.throwIfAborted();
    assert.equal(options.protocol, 'https:');
    assert.equal(options.method, 'GET');
    const target = new URL(options.path, 'https://storage.googleapis.com');
    assert.equal(target.pathname, `/storage/v1/b/${manifest.bucket}/o`, 'Only metadata listing is authorized');
    assert.equal(target.searchParams.get('prefix'), manifest.prefix);
    assert.equal(target.searchParams.get('projection'), 'noAcl');
    assert([...target.searchParams.keys()].every(key => ['prefix', 'maxResults', 'projection', 'pageToken'].includes(key)));
    assert(now() - started < manifest.limits.maxDurationMs);
    assert(requests < manifest.limits.maxRequests);
    requests++;
    const physical: PhysicalRequest = Reflect.apply(request, this, [options, function(this: unknown, response: Response) {
      responses++;
      response.on('data', chunk => { responseBytes += chunk.byteLength; });
      return Reflect.apply(callback, this, arguments);
    }]);
    if (signal) {
      // This is the explicit external test-window cancellation, separate from
      // product fuel/capacity. The original Site observes this same error.
      const abort = () => physical.destroy(Object.assign(new Error('GcsTestWindowExpired'),
        {code: 'GcsTestWindowExpired'}));
      active.add(physical);
      physical.once('close', () => { active.delete(physical); signal.removeEventListener('abort', abort); });
      signal.addEventListener('abort', abort, {once: true});
      if (signal.aborted) abort();
    }
    return physical;
  };
  return Object.freeze({request: observed as unknown as Request,
    observation: () => Object.freeze({requests, responses, responseBytes}),
    assertClosed() { assert.equal(active.size, 0, 'Original GCS request custody remains active'); },
    assertBounds() { assert(requests <= manifest.limits.maxRequests);
      assert(responseBytes <= manifest.limits.maxResponseBytes); },
  });
}

export function observeInstalledGcsMetadata(manifest: Manifest, {forbidden = false, signal}:
  {forbidden?: boolean; signal?: AbortSignal} = {}) {
  const original = https.request;
  const observer = gcsMetadataRequestObserver({request: original, manifest, forbidden, signal});
  https.request = observer.request;
  syncBuiltinESMExports();
  return Object.freeze({...observer, close() {
    observer.assertClosed();
    assert.equal(https.request, observer.request);
    https.request = original;
    syncBuiltinESMExports();
  }});
}

export function observeInstalledDuckDbReads(duckdb: DuckDbModule, {forbidden = false} = {}) {
  const {DuckDBConnection, DuckDBExtractedStatements, DuckDBPreparedStatement} = duckdb;
  type Owner = {sql: string; connection: DuckDbConnection};
  const owners = new WeakMap<DuckDbExtraction, Owner>(), prepared = new WeakMap<DuckDbStatement, Owner | undefined>(),
    sessions = new WeakSet<DuckDbConnection>();
  const original = {extract: DuckDBConnection.prototype.extractStatements,
    prepare: DuckDBExtractedStatements.prototype.prepare, stream: DuckDBPreparedStatement.prototype.stream};
  let sourceReadSessions = 0, sourceReadStatements = 0;
  const extract = async function(this: DuckDbConnection, sql: string) {
    const value = await Reflect.apply(original.extract, this, [sql]);
    owners.set(value, {sql, connection: this}); return value;
  };
  const prepare = async function(this: DuckDbExtraction, index: number) {
    const value = await Reflect.apply(original.prepare, this, [index]);
    prepared.set(value, owners.get(this)); return value;
  };
  const stream = function(this: DuckDbStatement, ...args: never[]) {
    const entry = prepared.get(this);
    if (/\bFROM\s+(?:"main"\.)?"records"(?=\s|$)/iu.test(entry?.sql ?? '')) {
      assert(!forbidden, 'Restoration must not reacquire DuckDB');
      sourceReadStatements++;
      if (!sessions.has(entry!.connection)) { sessions.add(entry!.connection); sourceReadSessions++; }
    }
    return Reflect.apply(original.stream, this, args);
  };
  DuckDBConnection.prototype.extractStatements = extract;
  DuckDBExtractedStatements.prototype.prepare = prepare;
  DuckDBPreparedStatement.prototype.stream = stream;
  return Object.freeze({observation: () => Object.freeze({sourceReadSessions, sourceReadStatements}),
    close() {
      assert.equal(DuckDBConnection.prototype.extractStatements, extract);
      assert.equal(DuckDBExtractedStatements.prototype.prepare, prepare);
      assert.equal(DuckDBPreparedStatement.prototype.stream, stream);
      DuckDBConnection.prototype.extractStatements = original.extract;
      DuckDBExtractedStatements.prototype.prepare = original.prepare;
      DuckDBPreparedStatement.prototype.stream = original.stream;
    }});
}
