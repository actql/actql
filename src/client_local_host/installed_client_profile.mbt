///|
/// The installed Host's profile carries its selected scope and capabilities.
/// The transport attaches its read limits and the original submission epoch.
pub fn installed_client_profile(
  remote : Bool,
  scope_ref : String,
  workspace : String,
  debug_operations : Bool,
  durability : @publication_host.ClientJournalDurability,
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
    "durability": Json::string(durability.wire()),
    "scopeRef": Json::string(scope_ref),
    "capabilities": Json::array(capabilities),
  }
  if workspace != "" {
    profile["workspaceId"] = Json::string(workspace)
  }
  Json::object(profile)
}

///|
/// The installed SDK read profile projects the same materialization allowance
/// used for Local computation. It does not grant a separate allocation.
pub fn installed_local_result_read_limits(
  policy : ClientLocalResourcePolicy,
  retained_bytes~ : Int64? = None,
  execution_bytes~ : Int64? = None,
) -> Json? {
  guard client_local_preparation_initial_limits(
      policy,
      retained_bytes~,
      execution_bytes~,
    )
    is Some(limits) &&
    client_local_materialized_row_ceiling(
      policy,
      retained_bytes~,
      execution_bytes~,
    )
    is Some(rows) &&
    rows > 0 else {
    return None
  }
  let wire_bytes = Int64::min(2147483646L, limits.transfer_bytes)
  let retained = limits.retained_bytes
  Some({
    "maxReadWireBytes": Json::number(wire_bytes.to_double()),
    "maxRowWireBytes": Json::number(wire_bytes.to_double()),
    "maxRowRetainedValueBytes": Json::number(retained.to_double()),
    "maxRetainedValueBytes": Json::number(retained.to_double()),
    "maxRows": Json::number(rows.to_double()),
    "maxBatchRows": Json::number(1000.0),
    "maxBatchRetainedValueBytes": Json::number(
      Int64::min(10485760L, retained).to_double(),
    ),
  })
}
