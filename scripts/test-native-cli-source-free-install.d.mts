export function nativeInstalledIngressSelection(): {files: string[]; expectedTests: number};

type NativeResourceRow = Readonly<Record<string, number | string>>;
export function nativeResourceShapeFixtures(): {id: string; program: object; key: string; expectedRows: NativeResourceRow[]}[];
export function verifyNativeResourceRows(path: string, expectedRows: readonly NativeResourceRow[], keyField?: string):
  Promise<{rows: number; wireBytes: number; contentSha256: string}>;
export function prepareNativeNumericOperator(options: {project: string; assets: Record<string, string>;
  libraries: Record<string, string>; runtimeWire: string; maxRows: number; journalRecordLimit?: number;
  includeSqlResult?: boolean; additionalResultNames?: string[]}):
  Promise<{configuration: string[]; environmentCid: string; maxRows: number}>;
