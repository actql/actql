// Compiler-driver ownership, shared by the Native selector and checkpoint
// inventory. The workflow's literal matrix is checked against this inventory.
// The Linux common cohort runs the debug profile, for which the compiler emits
// native object files directly and no generated C is compiled.
export const nativeCoreLinuxCommonArguments = Object.freeze([
  '--deny-warn', '-j', '2', '--no-parallelize', '--verbose',
]);
// Darwin, the Source release profile and the reviewed suite stay on optimized generated C.
export const nativeCoreReleaseArguments = Object.freeze([
  '--deny-warn', '--release', '--strip', '-j', '2', '--no-parallelize', '--verbose',
]);

export const nativeCoreCiPartitions = Object.freeze(['ordinary', 'scoped']);
// Logical profiles are distinct from runner acquisitions. Runner setup costs
// more than the ordinary tests, so one job runs both ordinary halves (the
// first retains HTTP) and then the unchanged Source entrance, each in a fresh
// child. A second job runs both scoped allocation profiles.
export function nativeCoreHostedPartitions(partition: string): string[] {
  if (!nativeCoreCiPartitions.includes(partition)) throw new Error('Unknown hosted Native Core partition');
  return partition === 'ordinary' ? ['1/2', '2/2', 'source'] : ['scoped'];
}
export const nativeCoreScopedCiProfiles = Object.freeze({
  'scoped-runtime': 'runtime-values', 'scoped-review': 'scoped-review-values',
});
export const nativeCorePhysicalProfiles = Object.freeze([
  'http', 'source', 'scoped', ...Object.keys(nativeCoreScopedCiProfiles),
]);

// Scheduling hints from run43583078880's generated-C process elapsed samples
// (jobs132411952304/321). These are overlapping lower-bound observations, not
// exact cold compile durations, budgets or a claim that restored cache is cold.
// Keep each complete compiler package together. Unobserved drivers use20 units.
export const nativeCoreCompilerWeights = Object.freeze({
  'src/cmd/native_client': 398,
  'src/query_integration': 191,
  'src/native_values_integration': 154,
  'src/platform_native/remote_values_host': 127,
  'src/cmd/native_remote_resident_site': 118,
  'src/platform_native/row_source': 87,
  'src/cmd/native_retained_case_probe': 76,
});
