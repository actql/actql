export * from 'node:sqlite';

export const sqliteOpens: string[];

export function registerSqliteOpenRecorder(): {deregister(): void};

export function observeCombinedRunJournal(root: string): () => {combined: number; legacy: number};
