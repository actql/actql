///|
priv struct NodeDirectModelSavedFailure {
  cause : @node_journal.HostError
  proof : ClientNodeStoppedModelSettlement
}

///|
priv struct NodeDirectModelDispatchState {
  failure_kind : NodeDirectModelSavedFailureKind
  mut original : @publication_host.ClientLocalNodeModelJournalOriginal?
  mut saved_failure : NodeDirectModelSavedFailure?
  mut wrapped_failure : @node_journal.HostError?
  mut stopped : ClientNodeStoppedModelSettlement?
  mut write_absent : Bool
  mut unresolved : Bool
}

///|
pub(all) struct ClientNodeDirectModelStopPorts {
  observe : () -> @js_async.Promise[Unit]
  begin : () -> Unit
  commit : (
    @publication_host.ClientLocalNodeModelJournalOriginal,
    ClientNodeStoppedModelSettlement?,
    FixedArray[ClientNodeRecoveredModelScope],
  ) -> NodeRestoredInferValue
  close : (@node_journal.HostError) -> Unit
}

///|
pub(all) struct ClientNodeDirectModelDispatch {
  retain_original : (@publication_host.ClientLocalNodeModelJournalOriginal) -> Unit
  reject_saved_stop : (ClientNodeStoppedModelSettlement) -> Unit
  execute : (() -> @js_async.Promise[NodeRestoredInferValue], () -> Bool) -> @js_async.Promise[
    NodeRestoredInferValue,
  ]
  observe_stop : (
    FixedArray[ClientNodeDirectModelInputHandle],
    ClientNodeDirectModelStopPorts,
  ) -> @js_async.Promise[Unit]
  returns_after_stop : (@node_journal.HostError) -> Bool
  retry_stop : () -> Bool
}

///|
#external
priv type NodeDirectModelFailureSet

///|
#external
priv type NodeDirectModelSavedFailureKind

///|
extern "js" fn new_direct_model_saved_failure_kind() -> NodeDirectModelSavedFailureKind = "() => class SavedModelStop extends Error {}"

///|
extern "js" fn NodeDirectModelSavedFailureKind::failure(
  self : Self,
) -> @node_journal.HostError = "kind => new kind('ModelSavedTerminalFailure')"

///|
extern "js" fn NodeDirectModelSavedFailureKind::contains(
  self : Self,
  cause : @node_journal.HostError,
) -> Bool = "(kind, cause) => cause instanceof kind"

///|
extern "js" fn new_direct_model_failure_set() -> NodeDirectModelFailureSet = "() => new Set()"

///|
extern "js" fn NodeDirectModelFailureSet::has(
  self : Self,
  cause : @node_journal.HostError,
) -> Bool = "(set, cause) => set.has(cause)"

///|
extern "js" fn NodeDirectModelFailureSet::keep(
  self : Self,
  cause : @node_journal.HostError,
) -> Unit = "(set, cause) => { set.add(cause); }"

///|
extern "js" fn direct_model_failure_is_error(
  cause : @node_journal.HostError,
) -> Bool = "cause => cause instanceof Error"

///|
extern "js" fn same_direct_model_failure(
  left : @node_journal.HostError,
  right : @node_journal.HostError,
) -> Bool = "(left, right) => left === right"

///|
extern "js" fn direct_model_primary_failure(
  cause : @node_journal.HostError,
) -> @node_journal.HostError = "cause => Object.getOwnPropertyDescriptor(cause, 'primaryFailure')?.value"

///|
extern "js" fn direct_model_failure_cleanup_pending(
  cause : @node_journal.HostError,
) -> Bool = "cause => Object.getOwnPropertyDescriptor(cause, 'cleanupPending')?.value === true"

///|
extern "js" fn direct_model_stop_write_absent(
  value : NodeRestoredInferValue,
) -> Bool = "value => value === false"

///|
extern "js" fn direct_model_recovered_scope(
  input : ClientNodeDirectModelInputHandle,
) -> ClientNodeRecoveredModelScope = "input => ({scope_cid: input.scopeCid, slots: input.inventory.slots.length})"

///|
fn NodeDirectModelDispatchState::reject_saved(
  self : Self,
  proof : ClientNodeStoppedModelSettlement,
) -> Unit {
  let cause = self.failure_kind.failure()
  self.saved_failure = Some({ cause, proof, })
  @node_journal.abort_write(cause)
}

///|
fn direct_model_has_saved_failure(
  cause : @node_journal.HostError,
  original : @node_journal.HostError,
  failure_kind : NodeDirectModelSavedFailureKind,
) -> Bool {
  let visited = new_direct_model_failure_set()
  for primary = cause; direct_model_failure_is_error(primary); {
    if failure_kind.contains(primary) {
      return same_direct_model_failure(primary, original)
    }
    if visited.has(primary) {
      return false
    }
    visited.keep(primary)
    continue direct_model_primary_failure(primary)
  }
  false
}

///|
fn NodeDirectModelDispatchState::remember_dispatch_failure(
  self : Self,
  cause : @node_journal.HostError,
) -> Result[NodeRestoredInferValue, @node_journal.HostError] {
  guard self.saved_failure is Some(failure) &&
    direct_model_has_saved_failure(cause, failure.cause, self.failure_kind) else {
    return Err(cause)
  }
  self.stopped = Some(failure.proof)
  // The pending cleanup remains attached to the exact outer failure.
  if direct_model_failure_cleanup_pending(cause) {
    self.wrapped_failure = Some(cause)
    return Err(cause)
  }
  Ok(restored_undefined())
}

///|
fn NodeDirectModelDispatchState::execute(
  self : Self,
  work : () -> @js_async.Promise[NodeRestoredInferValue],
  unresolved : () -> Bool,
) -> @js_async.Promise[NodeRestoredInferValue] {
  @js_async.Promise::from_async(() => {
    let result = match
      @node_journal.await_value(
        work,
        cause => cause,
        node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
      ) {
      Ok(value) => {
        self.stopped = None
        Ok(value)
      }
      Err(cause) =>
        match
          @node_journal.attempt(() => self.remember_dispatch_failure(cause)) {
          Ok(result) => result
          Err(issue) => Err(issue)
        }
    }
    match @node_journal.attempt(unresolved) {
      Err(cause) => reject_restored_input(cause)
      Ok(unfinished) => {
        self.unresolved = unfinished
        match result {
          Ok(value) => value
          Err(cause) => reject_restored_input(cause)
        }
      }
    }
  })
}

///|
fn NodeDirectModelDispatchState::commit_stop(
  self : Self,
  original : @publication_host.ClientLocalNodeModelJournalOriginal,
  inputs : FixedArray[ClientNodeDirectModelInputHandle],
  ports : ClientNodeDirectModelStopPorts,
) -> Result[Unit, @node_journal.HostError] {
  match @node_journal.attempt(ports.begin) {
    Err(cause) => return Err(cause)
    Ok(_) => ()
  }
  let result = @node_journal.attempt(() => {
    (ports.commit)(
      original,
      self.stopped,
      inputs.map(direct_model_recovered_scope),
    )
  }).bind(reply => {
    self.write_absent = direct_model_stop_write_absent(reply)
    if restored_true(reply) {
      Ok(())
    } else {
      Err(node_publication_coded_error("ModelStopWriteNotCommitted"))
    }
  })
  let cause = match result {
    Ok(_) => no_node_direct_model_recovery_failure()
    Err(cause) => cause
  }
  @node_journal.attempt(() => (ports.close)(cause)).bind(_ => result)
}

///|
fn NodeDirectModelDispatchState::observe_stop(
  self : Self,
  inputs : FixedArray[ClientNodeDirectModelInputHandle],
  ports : ClientNodeDirectModelStopPorts,
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    let unavailable = node_publication_coded_error(
      "ClientModelRecoveryOriginalUnavailable",
    )
    if self.stopped is None && !self.unresolved {
      return @node_journal.await_action(
        ports.observe,
        cause => cause,
        unavailable,
      )
    }
    guard self.original is Some(original) else { return Err(unavailable) }
    self.commit_stop(original, inputs, ports)
  })
}

///|
#export_name("clientOwnNodeDirectModelDispatch")
pub fn client_own_node_direct_model_dispatch() -> ClientNodeDirectModelDispatch {
  let state : NodeDirectModelDispatchState = {
    failure_kind: new_direct_model_saved_failure_kind(),
    original: None,
    saved_failure: None,
    wrapped_failure: None,
    stopped: None,
    write_absent: false,
    unresolved: false,
  }
  {
    retain_original: original => state.original = Some(original),
    reject_saved_stop: proof => state.reject_saved(proof),
    execute: (work, unresolved) => state.execute(work, unresolved),
    observe_stop: (inputs, ports) => state.observe_stop(inputs, ports),
    returns_after_stop: cause => {
      state.stopped is Some(_) &&
      state.wrapped_failure is Some(wrapped) &&
      same_direct_model_failure(cause, wrapped)
    },
    retry_stop: () => state.write_absent,
  }
}
