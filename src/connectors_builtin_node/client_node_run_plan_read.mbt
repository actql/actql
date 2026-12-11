///|
#external
type NodeRunPlanOriginal

///|
#external
type NodeRunPlanEvidence

///|
#external
type NodeRunPlanRef

///|
#external
type NodeRunPlanView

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
extern "js" fn run_plan_original(
  lookup : () -> NodeRunPlanOriginal,
  present : (NodeRunPlanOriginal) -> NodeRunPlanOriginal?,
  absent : () -> NodeRunPlanOriginal?,
) -> NodeRunPlanOriginal? = "(lookup, present, absent) => { const value = lookup(); return value === undefined ? absent() : present(value); }"

///|
extern "js" fn run_plan_evidence(
  original : NodeRunPlanOriginal,
  present : (NodeRunPlanEvidence, String, String) -> @publication_host.ClientSavedRunPlan[
    NodeRunPlanEvidence,
  ]?,
  absent : () -> @publication_host.ClientSavedRunPlan[NodeRunPlanEvidence]?,
) -> @publication_host.ClientSavedRunPlan[NodeRunPlanEvidence]? =
  #|(original, present, absent) => {
  #|  const saved = original.runAdmissionEvidence?.logicalPlanOriginal;
  #|  return saved === undefined ? absent() : present(saved, saved.compiledPlanWire, saved.planViewWire);
  #|}

///|
extern "js" fn run_plan_view(
  version : String,
  reference : NodeRunPlanRef,
  wire : String,
) -> NodeRunPlanView = "(version, ref, wire) => ({version, run_ref: {...ref}, plan_view: JSON.parse(wire)})"

///|
extern "js" fn serialize_run_plan_view(view : NodeRunPlanView) -> String = "(view) => JSON.stringify(view)"

///|
extern "js" fn node_run_plan_success(
  view : NodeRunPlanView,
) -> NodeRunPlanOutcome = "(view) => ({view})"

///|
extern "js" fn node_run_plan_failure(
  cause : @node_journal.HostError,
) -> NodeRunPlanOutcome = "(cause) => ({failure: cause})"

///|
extern "js" fn node_run_plan_error(code : String) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), {code})"

///|
#export_name("clientNodeReadRunPlan")
pub fn client_node_read_run_plan(
  reference : NodeRunPlanRef,
  max_wire_bytes : Int32,
  authorize : () -> @js_async.Promise[Bool],
  live : () -> Unit,
  lookup : () -> NodeRunPlanOriginal,
  read : (NodeRunPlanOriginal, NodeRunPlanEvidence) -> String,
  valid : (NodeRunPlanView) -> Bool,
) -> @js_async.Promise[NodeRunPlanOutcome] {
  @js_async.Promise::from_async(() => {
    let ports : @publication_host.ClientRunPlanReadPorts[
      NodeRunPlanOriginal,
      NodeRunPlanEvidence,
      NodeRunPlanView,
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
      lookup: () => {
        @node_journal.attempt(() => {
          run_plan_original(lookup, value => Some(value), () => None)
        })
      },
      evidence: original => {
        @node_journal.attempt(() => {
          run_plan_evidence(
            original,
            (original, compiled_plan_wire, plan_view_wire) => {
              Some({ original, compiled_plan_wire, plan_view_wire, })
            },
            () => None,
          )
        })
      },
      read: (original, saved) => {
        @node_journal.attempt(() => read(original, saved))
      },
      project: (version, wire) => {
        @node_journal.attempt(() => run_plan_view(version, reference, wire))
      },
      valid: view => @node_journal.attempt(() => valid(view)),
      serialize: view => {
        @node_journal.attempt(() => serialize_run_plan_view(view))
      },
    }
    match @publication_host.client_read_saved_run_plan(max_wire_bytes, ports) {
      Ok(view) => node_run_plan_success(view)
      Err(RunObservationAccessDenied) =>
        node_run_plan_failure(node_run_plan_error("RunObservationAccessDenied"))
      Err(ClientOperationUnavailable) =>
        node_run_plan_failure(node_run_plan_error("ClientOperationUnavailable"))
      Err(InvalidClientHostRunPlanView) =>
        node_run_plan_failure(
          node_run_plan_error("InvalidClientHostRunPlanView"),
        )
      Err(RunPlanHostFailure(cause)) => node_run_plan_failure(cause)
    }
  })
}
