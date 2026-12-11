///|
#external
type NodeRunPlanOriginal

///|
#external
type NodeRunPlanWires

///|
#external
type NodeRunPlanOutcome

///|
extern "js" fn await_run_plan_authority(
  authorize : () -> @js_async.Promise[Bool],
  done : (Bool) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|async (authorize, done, refused) => {
  #|  let allowed;
  #|  try { allowed = await authorize(); } catch (cause) { refused(cause); return; }
  #|  done(allowed === true);
  #|}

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
extern "js" fn node_run_plan_success(wire : String) -> NodeRunPlanOutcome = "(wire) => ({wire})"

///|
extern "js" fn node_run_plan_failure(
  cause : @node_journal.HostError,
) -> NodeRunPlanOutcome = "(cause) => ({failure: cause})"

///|
extern "js" fn node_run_plan_error(code : String) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn node_run_plan_type_error(
  message : String,
) -> @node_journal.HostError = "(message) => new TypeError(message)"

///|
fn node_stored_plan_error(
  issue : @publication_host.ClientStoredRunPlanIssue,
) -> @node_journal.HostError {
  match issue {
    InvalidOriginal =>
      node_run_plan_type_error("Invalid Client original plan evidence")
    ForeignPlan =>
      node_run_plan_type_error("Foreign Client original plan evidence")
    InvalidCompiledPlan | InvalidLogicalMap =>
      node_run_plan_error("MoonBitHostFailure")
    ForeignLogicalMap => node_run_plan_error("RunHostOriginalMapRejected")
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
) -> NodeRunPlanOutcome {
  match
    @publication_host.client_read_stored_run_plan_wire(
      bind_node_run_plan_wires(original),
      definition,
      program_cid,
      (max_bytes, max_nodes, max_depth),
    ) {
    Ok(wire) => node_run_plan_success(wire)
    Err(issue) => node_run_plan_failure(node_stored_plan_error(issue))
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
) -> @js_async.Promise[NodeRunPlanOutcome] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientRunPlanReadPorts[
      @node_journal.HostError,
    ] = {
      authorize: () => {
        @node_journal.await_host(
          (done, refused) => await_run_plan_authority(authorize, done, refused),
          cause => cause,
          node_run_plan_error("ClientOperationUnavailable"),
        )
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
        node_run_plan_failure(node_run_plan_error("RunObservationAccessDenied"))
      Err(ClientOperationUnavailable) =>
        node_run_plan_failure(node_run_plan_error("ClientOperationUnavailable"))
      Err(InvalidClientHostRunPlanView) =>
        node_run_plan_failure(
          node_run_plan_error("InvalidClientHostRunPlanView"),
        )
      Err(StoredPlan(issue)) =>
        node_run_plan_failure(node_stored_plan_error(issue))
      Err(RunPlanHostFailure(cause)) => node_run_plan_failure(cause)
    }
  })
}
