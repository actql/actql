type QueryCounts = {
  acceptedRuns: number;
  sourceIo: number;
  sourceReads: number;
  sourceReadSessions: number;
};

export type PackedQueryAuditReport = {
  mode: string;
  complete: boolean;
  actualNormal: number;
  actualRefusal: number;
  expectedInventory: readonly string[];
  completedInventory: readonly string[];
  observations: Readonly<Record<string, number>>;
};

export type PackedQueryAuditReceipt = {
  version: string;
  mode: string;
  complete: boolean;
  cases: readonly {
    name: string;
    mode: string;
    ref: unknown;
    submissionRef?: unknown;
    results: Readonly<Record<string, {rows: readonly unknown[]; columns: readonly unknown[]}>>;
    beforeSubmit: QueryCounts;
    beforeRead: QueryCounts;
    afterReplay: QueryCounts;
  }[];
  refusals: readonly {
    name: string;
    mode: string;
    submissionRef: unknown;
    outcome: {kind: string; problem: {code: string}; submissionRef: unknown};
    beforeSubmit: Pick<QueryCounts, 'acceptedRuns'> & Partial<QueryCounts>;
    afterRefusal: Pick<QueryCounts, 'acceptedRuns'> & Partial<QueryCounts>;
  }[];
};
