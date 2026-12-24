import type {DuckDBConnection, DuckDBExtractedStatements, DuckDBPreparedStatement} from '@duckdb/node-api';

type DuckDb = Pick<typeof import('@duckdb/node-api'),
  'DuckDBConnection' | 'DuckDBExtractedStatements' | 'DuckDBPreparedStatement' | 'StatementType'>;
type Prepared = {connection: DuckDBConnection; sql: string; bindings: Map<number, string | number>};
type Executed = Omit<Prepared, 'bindings'> & {
  bindings: readonly (string | number)[];
  kind: 'insert' | 'join';
  rows: number;
};

// Observe the installed Neo driver. Each wrapper forwards the original call
// and leaves the physical result, transaction and cleanup with the Host.
export function observeDuckDbCompute(duckdb: DuckDb) {
  const connections = duckdb.DuckDBConnection.prototype;
  const extracted = duckdb.DuckDBExtractedStatements.prototype;
  const prepared = duckdb.DuckDBPreparedStatement.prototype;
  const {extractStatements} = connections;
  const {prepare} = extracted;
  const {bindVarchar, bindDouble, stream} = prepared;
  const sources = new WeakMap<DuckDBExtractedStatements, Omit<Prepared, 'bindings'>>();
  const statements = new WeakMap<DuckDBPreparedStatement, Prepared>();
  const executions: Executed[] = [];
  let attempts = 0;

  connections.extractStatements = async function(sql) {
    const original = await extractStatements.call(this, sql);
    sources.set(original, {connection: this, sql});
    return original;
  };
  extracted.prepare = async function(index) {
    const original = await prepare.call(this, index);
    const source = sources.get(this);
    if (source !== undefined) statements.set(original, {...source, bindings: new Map()});
    return original;
  };
  prepared.bindVarchar = function(index, value) {
    bindVarchar.call(this, index, value);
    statements.get(this)?.bindings.set(index, value);
  };
  prepared.bindDouble = function(index, value) {
    bindDouble.call(this, index, value);
    statements.get(this)?.bindings.set(index, value);
  };
  prepared.stream = async function() {
    const statement = statements.get(this);
    if (statement === undefined) return stream.call(this);
    const {connection, sql, bindings} = statement;
    const kind = this.statementType === duckdb.StatementType.INSERT ? 'insert'
      : this.statementType === duckdb.StatementType.SELECT && /\bJOIN\b/iu.test(sql) ? 'join' : undefined;
    if (kind === undefined) return stream.call(this);
    attempts++;
    const execution: Executed = {connection, sql, kind, rows: 0, bindings: [...bindings.values()]};
    const result = await stream.call(this);
    executions.push(execution);
    if (kind === 'join') {
      const {fetchChunk} = result;
      result.fetchChunk = async function() {
        const chunk = await fetchChunk.call(this);
        execution.rows += chunk?.rowCount ?? 0;
        return chunk;
      };
    }
    return result;
  };

  return {
    attempts: () => attempts,
    executions: (): readonly Executed[] => executions,
    restore() {
      connections.extractStatements = extractStatements;
      extracted.prepare = prepare;
      prepared.bindVarchar = bindVarchar;
      prepared.bindDouble = bindDouble;
      prepared.stream = stream;
    },
  };
}

export function fileRowsReachedJoin(executions: readonly Executed[],
  fileRows: readonly {key: string; value: number}[], outputRows: number) {
  const identifier = String.raw`(?:"[^"]+"|\w+)`;
  const relation = String.raw`(?:${identifier}\.)?("[^"]+")(?=\s|\(|\)|$)`;
  const target = new RegExp(String.raw`^\s*INSERT\s+INTO\s+${relation}`, 'iu');
  const source = new RegExp(String.raw`\bFROM\s+${relation}`, 'giu');
  return executions.some((join, index) => {
    if (join.kind !== 'join' || join.rows !== outputRows) return false;
    const inserts = executions.slice(0, index).filter(insert => insert.kind === 'insert' && insert.connection === join.connection);
    return [...join.sql.matchAll(source)].some(([, table]) => fileRows.every(({key, value}) =>
      inserts.some(insert => target.exec(insert.sql)?.[1] === table &&
        insert.bindings.includes(key) && insert.bindings.includes(value))));
  });
}
