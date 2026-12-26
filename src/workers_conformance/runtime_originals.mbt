///|
/// Echo only the exact admitted descriptor. No Project or credential is
/// created by probing the linked assets.
#export_name("workersRuntimeOriginal")
pub fn workers_runtime_original(
  wire : String,
  source_sha : String,
  manifest_sha256 : String,
) -> String {
  match
    @publication_host.admit_client_workerd_runtime(
      wire, source_sha, manifest_sha256,
    ) {
    Ok(runtime) => runtime.wire
    Err(_) => ""
  }
}
