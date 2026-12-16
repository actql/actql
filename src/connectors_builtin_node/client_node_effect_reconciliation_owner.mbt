///|
struct NodeEffectReconciliation {
  recorded : ClientNodeRunRequestFlights
}

///|
#export_name("clientOwnNodeEffectReconciliation")
pub fn client_own_node_effect_reconciliation() -> NodeEffectReconciliation {
  { recorded: client_node_run_request_flights_open(), }
}

///|
struct NodeEffectReconciliationSelection {
  saved : @publication_host.ClientLocalSavedRunOriginal
  checkpoint : ClientNodeCatalogEffectSelection?
  state : @publication.RunStateWire
  action : @publication.RunReconciliationObservation
}

///|
#external
pub type NodeEffectReconciliationTarget

///|
extern "js" fn checkpoint_reconciliation_target(
  checkpoint : ClientNodeCatalogEffectSelection,
) -> NodeEffectReconciliationTarget = "checkpoint => ({ checkpoint })"

///|
extern "js" fn direct_reconciliation_target(
  direct : ClientNodeDirectEffectCaptureObservation,
) -> NodeEffectReconciliationTarget = "direct => ({ direct })"

///|
#external
pub type NodeEffectReconciliationPublication

///|
extern "js" fn reconciliation_publication_absent(
  observation : NodeEffectReconciliationPublication,
) -> Bool = "observation => observation.stored.kind === 'not_found'"

///|
pub(all) struct NodeEffectReconciliationRead {
  journal : @node_journal.Journal
  access : ClientNodeEffectJournalAccess
  construction : (Int64) -> Bool
  read_saved : (
    (@publication_host.ClientLocalSavedRunOriginal) -> NodeEffectReconciliationSelection,
  ) -> NodeEffectReconciliationSelection
  live : () -> Bool
  publication : () -> NodeEffectReconciliationPublication
  record_stop : (
    @publication_host.ClientLocalSavedRunOriginal,
    FixedArray[String],
  ) -> Result[Unit, @node_journal.HostError]
  reconcile : (NodeEffectReconciliationTarget) -> NodeRunRequestPromise
}

///|
pub(all) struct NodeEffectReconciliationPorts {
  observe : (Bool) -> @js_async.Promise[NodeQueryValue]
  wire : (NodeQueryValue) -> String
  authorize : () -> @js_async.Promise[Bool]
  current : () -> Bool
  failure : (String) -> @node_journal.HostError
  begin : () -> Unit
  close : (@node_journal.HostError) -> Unit
  prepare : () -> NodeEffectReconciliationRead
  retain : (NodeRunRequestPromise) -> Unit
  observe_stop : () -> @js_async.Promise[Unit]
}

///|
extern "js" fn reconciliation_failure(
  issue : ClientNodeEffectResolutionIssue,
) -> @node_journal.HostError = "issue => Object.assign(new Error('MoonBitHostFailure', { cause: issue }), { code: 'MoonBitHostFailure' })"

///|
fn reconciliation_await(
  promise : NodeRunRequestPromise,
) -> @js_async.Promise[Unit] = "%identity"

///|
extern "js" fn throw_reconciliation_selection_failure(
  cause : @node_journal.HostError,
) -> NodeEffectReconciliationSelection = "cause => { throw cause; }"

///|
fn select_node_effect_reconciliation(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  wire : String,
  read : NodeEffectReconciliationRead,
  installed : Bool,
  failure : (String) -> @node_journal.HostError,
) -> NodeEffectReconciliationSelection {
  match
    select_node_combined_reconciliation(
      saved,
      wire,
      read.access.current,
      read.construction,
    ) {
    Ok((state, action)) => {
      let checkpoint = if installed &&
        action is @publication.ObserveRecordedEffectOutcome {
        match client_select_node_catalog_effect(saved) {
          Ok(checkpoint) => checkpoint
          Err(issue) =>
            return throw_reconciliation_selection_failure(
              reconciliation_failure(issue),
            )
        }
      } else {
        None
      }
      { saved, checkpoint, state, action, }
    }
    Err(code) => throw_reconciliation_selection_failure(failure(code))
  }
}

///|
fn select_recorded_effect_reconciliation(
  read : NodeEffectReconciliationRead,
  selection : NodeEffectReconciliationSelection,
  installed : Bool,
) -> NodeEffectReconciliationTarget? raise NodeEffectRestoreFailure {
  if selection.checkpoint is Some(checkpoint) {
    return Some(checkpoint_reconciliation_target(checkpoint))
  }
  guard installed && selection.state.status is @publication.NeedsReconciliation else {
    return None
  }
  match
    client_select_node_direct_effect_capture(
      read.journal,
      selection.saved,
      read.access,
    ) {
    Ok(capture) => capture.map(direct_reconciliation_target)
    Err(issue) =>
      raise NodeEffectRestoreHostFailure(reconciliation_failure(issue))
  }
}

///|
fn reconcile_original_physical_stop(
  read : NodeEffectReconciliationRead,
  selection : NodeEffectReconciliationSelection,
) -> Unit raise NodeEffectRestoreFailure {
  guard !restore_effect_port(read.live) &&
    reconciliation_publication_absent(restore_effect_port(read.publication)) else {
    return
  }
  let names = @identity.object_field(
      selection.state.value,
      "result_availability",
    )
    .bind(@identity.object_fields)
    .unwrap_or([])
    .map(field => field.0)
  match
    restore_effect_port(() => {
      (read.record_stop)(selection.saved, FixedArray::from_array(names))
    }) {
    Ok(_) => ()
    Err(cause) => raise NodeEffectRestoreHostFailure(cause)
  }
}

///|
fn NodeEffectReconciliation::reconcile_recorded(
  self : Self,
  key : String,
  reconcile : () -> NodeRunRequestPromise,
  retain : (NodeRunRequestPromise) -> Unit,
) -> NodeRunRequestPromise {
  match self.recorded.flights.get(key) {
    Some(active) => active
    None => self.recorded.retain(key, reconcile(), retain)
  }
}

///|
async fn NodeEffectReconciliation::reconcile_current(
  self : Self,
  key : String,
  observed : NodeQueryValue,
  installed : Bool,
  ports : NodeEffectReconciliationPorts,
) -> @publication.RunReconciliationObservation raise NodeEffectRestoreFailure {
  let read = restore_effect_port(ports.prepare)
  let selection = restore_effect_port(() => {
    (read.read_saved)(saved => {
      select_node_effect_reconciliation(
        saved,
        (ports.wire)(observed),
        read,
        installed,
        ports.failure,
      )
    })
  })
  if select_recorded_effect_reconciliation(read, selection, installed)
    is Some(target) {
    let promise = restore_effect_port(() => {
      self.reconcile_recorded(key, () => (read.reconcile)(target), ports.retain)
    })
    await_effect_restore_port(() => reconciliation_await(promise))
    return @publication.ObserveRecordedEffectOutcome
  }
  if selection.action is @publication.ObserveOriginalPhysicalStop {
    reconcile_original_physical_stop(read, selection)
  }
  selection.action
}

///|
/// Reconciliation can observe an original stop or a saved Effect outcome.
/// The existing Read and Write ports retain custody of their respective facts.
#export_name("clientRunNodeEffectReconciliation")
pub fn NodeEffectReconciliation::client_run_node_effect_reconciliation(
  self : Self,
  key : String,
  read_only : Bool,
  installed : Bool,
  ports : NodeEffectReconciliationPorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      if read_only {
        return await_effect_restore_port(() => (ports.observe)(true))
      }
      let observed = await_effect_restore_port(() => (ports.observe)(false))
      if !await_effect_restore_port(ports.authorize) ||
        !restore_effect_port(ports.current) {
        return reject_node_query((ports.failure)("RunStateAccessDenied"))
      }
      restore_effect_port(ports.begin)
      let action = self.reconcile_current(key, observed, installed, ports) catch {
        NodeEffectRestoreHostFailure(cause) => {
          restore_effect_port(() => (ports.close)(cause))
          return reject_node_query(cause)
        }
      }
      restore_effect_port(() => (ports.close)(no_node_query_failure()))
      if action is @publication.NoReconciliationObservation {
        return observed
      }
      if action is @publication.ObserveOriginalPhysicalStop {
        await_effect_restore_port(ports.observe_stop)
      }
      await_effect_restore_port(() => (ports.observe)(false))
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
pub(all) struct NodeRecordedEffectCleanupPort {
  release : () -> @js_async.Promise[NodeQueryValue]
  pending : () -> Bool
}

///|
#external
pub type NodeRecordedEffectReader

///|
struct NodeRecordedEffectCleanup {
  children : Array[NodeRecordedEffectCleanupPort]
  mut reader : NodeRecordedEffectReader?
  mut closed : Bool
}

///|
#export_name("clientOwnNodeRecordedEffectCleanup")
pub fn client_own_node_recorded_effect_cleanup() -> NodeRecordedEffectCleanup {
  { children: [], reader: None, closed: false, }
}

///|
#export_name("clientRetainNodeRecordedEffectCleanup")
pub fn NodeRecordedEffectCleanup::retain_child(
  self : Self,
  child : NodeRecordedEffectCleanupPort,
) -> Unit {
  self.children.push(child)
}

///|
#export_name("clientBorrowNodeRecordedEffectReader")
pub fn NodeRecordedEffectCleanup::borrow_reader(
  self : Self,
  prepare : () -> NodeRecordedEffectReader,
  release : (NodeRecordedEffectReader) -> @js_async.Promise[NodeQueryValue],
  pending : (NodeRecordedEffectReader) -> Bool,
) -> NodeRecordedEffectReader {
  if self.reader is Some(current) {
    return current
  }
  let reader = prepare()
  self.retain_child({
    release: () => release(reader),
    pending: () => pending(reader),
  })
  self.reader = Some(reader)
  reader
}

///|
#export_name("clientNodeRecordedEffectCleanupPending")
pub fn NodeRecordedEffectCleanup::pending(self : Self) -> Bool {
  !self.closed
}

///|
#export_name("clientCloseNodeRecordedEffectCleanup")
pub fn NodeRecordedEffectCleanup::close(
  self : Self,
  finish : () -> Unit,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      while self.children.last() is Some(child) {
        ignore(await_effect_restore_port(child.release))
        if restore_effect_port(child.pending) {
          return reject_node_query(
            @node_journal.coded_error("PublicationStoreCleanupPending"),
          )
        }
        ignore(self.children.pop())
      }
      restore_effect_port(finish)
      self.closed = true
      absent_node_query_value()
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}
