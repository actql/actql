///|
#external
type NodeRunPlanOriginal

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
extern "js" fn node_run_plan_lookup(
  lookup : () -> NodeRunPlanOriginal,
  transfer : (
    @publication.PublicationContract,
    String,
    @publication_host.ClientStoredRunPlanWires?,
  ) -> @publication_host.ClientSavedRunPlan?,
  plan : (NodeRunPlanWires) -> @publication_host.ClientStoredRunPlanWires?,
  absent_plan : () -> @publication_host.ClientStoredRunPlanWires?,
  absent : () -> @publication_host.ClientSavedRunPlan?,
) -> @publication_host.ClientSavedRunPlan? =
  #|(lookup, transfer, plan, absentPlan, absent) => {
  #|  const row = lookup();
  #|  return row === undefined ? absent() :
  #|    transfer(row[0], row[1], row[2] === undefined ? absentPlan() : plan(row[2]));
  #|}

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

///|
#export_name("clientNodeReadRunPlan")
pub fn client_node_read_run_plan(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  authorize : () -> @js_async.Promise[Bool],
  live : () -> Unit,
  lookup : () -> NodeRunPlanOriginal,
) -> @js_async.Promise[@node_journal.HostOperationOutcome] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientRunPlanReadPorts[
      @node_journal.HostError,
    ] = {
      authorize: () => {
        @node_journal.await_value(
          authorize,
          cause => cause,
          @node_journal.coded_error("ClientOperationUnavailable"),
        ).map(@node_journal.is_true)
      },
      require_live: () => @node_journal.attempt(live),
      read_journal: () => {
        @node_journal.attempt(() => {
          node_run_plan_lookup(
            lookup,
            (definition, program_cid, plan) => {
              Some({ definition, program_cid, plan, })
            },
            data => Some(bind_node_run_plan_wires(data)),
            () => None,
            () => None,
          )
        })
      },
    }
    match
      @publication_host.client_read_saved_run_plan(
        namespace_id,
        authority_scope_cid,
        run_definition_cid,
        (max_bytes, max_nodes, max_depth),
        ports,
      ) {
      Ok(wire) => node_run_plan_success(wire)
      Err(RunObservationAccessDenied) =>
        @node_journal.operation_refusal("RunObservationAccessDenied")
      Err(ClientOperationUnavailable) =>
        @node_journal.operation_refusal("ClientOperationUnavailable")
      Err(InvalidClientHostRunPlanView) =>
        @node_journal.operation_refusal("InvalidClientHostRunPlanView")
      Err(StoredPlan(issue)) =>
        @node_journal.operation_failure(node_stored_plan_error(issue))
      Err(RunPlanHostFailure(cause)) => @node_journal.operation_failure(cause)
    }
  })
}
