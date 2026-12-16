///|
pub(all) struct NodeHostOperationTables {
  host_operations : NodeRunRequestValue
  ingress : NodeRunRequestValue
}

///|
extern "js" fn copy_node_host_ports(
  base : NodeRunRequestValue,
) -> NodeRunRequestValue = "base => ({...base})"

///|
extern "js" fn put_node_host_operation(
  table : NodeRunRequestValue,
  name : String,
  operation : NodeRunRequestValue,
) -> Unit =
  #|(table, name, value) => {
  #|  Object.defineProperty(table, name, {value, enumerable: true, writable: true, configurable: true});
  #|}

///|
extern "js" fn node_host_ingress(
  local_ports : NodeRunRequestValue,
  host : NodeRunRequestValue,
  results : NodeRunRequestValue,
) -> NodeRunRequestValue = "(local, host, results) => ({...local, ...host, ...results})"

///|
#export_name("clientNodeHostOperationTables")
pub fn client_node_host_operation_tables(
  connections : NodeRunRequestValue,
  local_ports : NodeRunRequestValue,
  results : NodeRunRequestValue,
  operations : NodeRunRequestValue,
) -> NodeHostOperationTables {
  let host = copy_node_host_ports(connections)
  for
    name in [
      "captureResultObservation", "check", "plan", "staticEffectExplanation", "discovery",
      "submitIntent", "submitNamedIntent", "lookupSubmission", "lookupRequest", "cancel",
      "cancelRequest", "lookupCancellation", "attach", "observeRun", "reconcile",
      "checkpoints", "checkpointReview", "resolve", "observeOwners", "runExplanation",
      "runExplanationContext", "lookupControlOperation",
    ] {
    put_node_host_operation(host, name, host_journal_field(operations, name))
  }
  let resume_run = host_journal_field(operations, "resumeRun")
  if !node_run_request_missing(resume_run) {
    put_node_host_operation(host, "resumeRun", resume_run)
    put_node_host_operation(
      host,
      "runSample",
      host_journal_field(operations, "runSample"),
    )
  }
  for
    name in [
      "runPlan", "inspectRun", "wait", "describeResult", "deliveryAttempt", "deliverResult",
      "observe",
    ] {
    put_node_host_operation(host, name, host_journal_field(operations, name))
  }
  {
    host_operations: host,
    ingress: node_host_ingress(local_ports, host, results),
  }
}

///|
extern "js" fn node_host_recovery_connection(
  mode : String,
  workspace : NodeRunRequestValue,
) -> NodeRunRequestValue = "(mode, workspaceId) => ({mode, owner: mode, consentRefs: [], runners: [], workspaceId})"

///|
#export_name("clientNodeHostRecoveryConnection")
pub fn client_node_host_recovery_connection(
  mode : String,
  workspace : NodeRunRequestValue,
) -> NodeRunRequestValue {
  node_host_recovery_connection(mode, workspace)
}
