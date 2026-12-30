///|
/// Only the in-memory Host consumes this descriptor. Its linked originals
/// carry neither a native library selection nor authority to adopt a Project.
pub struct ClientWorkerdRuntime {
  wire : String
  source_sha : String
  assets : ClientLocalProductAssets
  query_contracts : (String, String)
}

///|
pub fn admit_client_workerd_runtime(
  wire : String,
  source_sha : String,
  manifest_sha256 : String,
) -> Result[ClientWorkerdRuntime, ClientNativeLocalRuntimeIssue] {
  try {
    let root = runtime_envelope(wire, source_sha, "workerd", manifest_sha256)
    ignore(runtime_elements(root, "libraries", 0, 0))
    ignore(runtime_elements(root, "licenses", 0, 0))
    let assets = client_local_product_assets()
    let query_contracts = workerd_query_originals()
    if !runtime_originals_match(
        runtime_assets(root),
        assets,
        Some(query_contracts),
      ) {
      return Err(InvalidMember)
    }
    Ok({ wire, source_sha, assets, query_contracts, })
  } catch {
    failure => Err(@startup.native_runtime_manifest_issue(failure))
  }
}
