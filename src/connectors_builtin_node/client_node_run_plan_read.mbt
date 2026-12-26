///|
#external
type NodeRunPlanWires

///|
extern "js" fn node_run_plan_wires(
  data : NodeRunPlanWires,
  transfer : (Int32, String?, String?) -> @publication_host.ClientStoredRunPlanWires,
  text : (String) -> String?,
  absent : () -> String?,
) -> @publication_host.ClientStoredRunPlanWires =
  #|(data, transfer, text, absent) => {
  #|  const keys = data && typeof data === 'object' && !Array.isArray(data) ? Object.keys(data) : [];
  #|  const field = (key) => keys.includes(key) && typeof data[key] === 'string' ? text(data[key]) : absent();
  #|  return transfer(keys.length, field('compiledPlanWire'), field('planViewWire'));
  #|}

///|
fn bind_node_run_plan_wires(
  data : NodeRunPlanWires,
) -> @publication_host.ClientStoredRunPlanWires {
  node_run_plan_wires(
    data,
    (fields, compiled, view) => { fields, compiled, view, },
    wire => Some(wire),
    () => None,
  )
}

///|
extern "js" fn node_run_plan_success(
  wire : String,
) -> @node_journal.HostOperationOutcome = "(wire) => ({wire})"

///|
fn node_stored_plan_error(
  issue : @publication_host.ClientStoredRunPlanIssue,
) -> @node_journal.HostError {
  match issue {
    InvalidOriginal =>
      @node_journal.type_error("Invalid Client original plan evidence")
    ForeignPlan =>
      @node_journal.type_error("Foreign Client original plan evidence")
    InvalidCompiledPlan | InvalidLogicalMap =>
      @node_journal.coded_error("MoonBitHostFailure")
    ForeignLogicalMap => @node_journal.coded_error("RunHostOriginalMapRejected")
  }
}

///|
#export_name("clientNodeReadStoredRunPlan")
pub fn client_node_read_stored_run_plan(
  original : NodeRunPlanWires,
  definition : @publication.PublicationContract,
  program_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @node_journal.HostOperationOutcome {
  match
    @publication_host.client_read_stored_run_plan_wire(
      bind_node_run_plan_wires(original),
      definition,
      program_cid,
      (max_bytes, max_nodes, max_depth),
    ) {
    Ok(wire) => node_run_plan_success(wire)
    Err(issue) => @node_journal.operation_failure(node_stored_plan_error(issue))
  }
}
