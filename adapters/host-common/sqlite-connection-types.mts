import type {SQLOutputValue} from 'node:sqlite';

export type LocalSqliteOperand = string | number | bigint | null | Uint8Array;
type LocalSqliteRow = Record<string, SQLOutputValue>;
type LocalSqliteStatement = Readonly<{
  get(...values: LocalSqliteOperand[]): LocalSqliteRow | undefined;
  run(...values: LocalSqliteOperand[]): Readonly<{changes: number | bigint}>;
  all(...values: LocalSqliteOperand[]): readonly unknown[];
  setReadBigInts(enabled: boolean): void;
  setReturnArrays(enabled: boolean): void;
}>;
export type LocalSqliteConnection = Readonly<{
  isTransaction: unknown;
  prepare(sql: string): LocalSqliteStatement;
  exec(sql: string): void;
}>;

export type LocalSqlitePointConnection = Readonly<{
  prepare(sql: string): Pick<LocalSqliteStatement, 'get' | 'setReadBigInts'>;
}>;
