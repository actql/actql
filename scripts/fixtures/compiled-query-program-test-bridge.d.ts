declare module '*_build/js/debug/build/query_program_test_bridge/query_program_test_bridge.js' {
  type QueryArguments = [source: string, sourceName: string, inputName: string,
    inputJson: string, fieldNamesJson: string, programId: string];
  export function compileQueryJson(...args: QueryArguments): string;
  export function reemitProgramJson(input: string): string;
  export function compileValuesQueryJson(...args: QueryArguments): string;
  export function compileCapturedQueryJson(...args: [...QueryArguments, environmentJson: string, evidenceCid: string]): string;
}
