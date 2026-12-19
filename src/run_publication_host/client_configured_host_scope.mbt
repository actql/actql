///|
/// Keep the original configured Host's field order and literal directory.
/// This identifies an installation. The caller still admits its originals
/// and checks the live Account for each operation.
pub fn client_configured_host_scope_cid(
  directory : String,
  principal : String,
  capacity_policy_cid : String?,
  lookup_policy_cid : String?,
) -> String {
  let fields : Map[String, Json] = {
    "version": Json::string("actql-local-owner-scope/0.1"),
    "root": Json::string(directory),
    "principalId": Json::string(principal),
  }
  if capacity_policy_cid is Some(cid) {
    fields["hostCapacityPolicyCid"] = Json::string(cid)
  }
  if lookup_policy_cid is Some(cid) {
    fields["hostLookupExecutionPolicyCid"] = Json::string(cid)
  }
  "sha256:" + @sha.hex(@utf8.encode(Json::object(fields).stringify()))
}
