///|
/// The installed Host's profile carries its selected scope and capabilities.
/// The transport attaches its read limits and the original submission epoch.
pub fn installed_client_profile(
  remote : Bool,
  scope_ref : String,
  workspace : String,
  debug_operations : Bool,
) -> Json {
  let mode = if remote { "remote" } else { "local" }
  let capabilities = [Json::string("result-jsonl")]
  if debug_operations {
    capabilities.push(Json::string("debug-operation-boundaries"))
  }
  let profile : Map[String, Json] = {
    "version": Json::string("actql-client-host/0.1"),
    "mode": Json::string(mode),
    "owner": Json::string(mode),
    "durability": Json::string("durable"),
    "scopeRef": Json::string(scope_ref),
    "capabilities": Json::array(capabilities),
  }
  if workspace != "" {
    profile["workspaceId"] = Json::string(workspace)
  }
  Json::object(profile)
}
