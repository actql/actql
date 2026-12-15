///|
#external
pub type NodePublicationActivationValue

///|
extern "js" fn no_node_active_publication() -> NodePublicationActivationValue = "() => undefined"

///|
extern "js" fn refuse_node_publication_activation(
  cause : @node_journal.HostError,
) -> NodePublicationActivationValue = "cause => Promise.reject(cause)"

///|
pub struct NodePublicationActivation {
  mut flight : @js_async.Promise[NodePublicationActivationValue]?
  mut active : NodePublicationActivationValue?
}

///|
#export_name("clientOwnNodePublicationActivation")
pub fn client_own_node_publication_activation() -> NodePublicationActivation {
  { flight: None, active: None, }
}

///|
#export_name("clientActivateNodePublication")
pub fn client_activate_node_publication(
  owner : NodePublicationActivation,
  current : () -> Unit,
  initialize : () -> @js_async.Promise[NodePublicationActivationValue],
) -> @js_async.Promise[NodePublicationActivationValue] {
  current()
  match owner.flight {
    Some(flight) => flight
    None => {
      let flight = @js_async.Promise::from_async(() => {
        try {
          let active = await_effect_restore_port(initialize)
          owner.active = Some(active)
          active
        } catch {
          NodeEffectRestoreHostFailure(cause) =>
            refuse_node_publication_activation(cause)
        }
      })
      owner.flight = Some(flight)
      flight
    }
  }
}

///|
#export_name("clientProbeNodePublicationActivation")
pub fn client_probe_node_publication_activation(
  probe : () -> Bool,
  activate : () -> @js_async.Promise[NodePublicationActivationValue],
) -> @js_async.Promise[NodePublicationActivationValue] {
  @js_async.Promise::from_async(() => {
    try {
      if restore_effect_port(probe) {
        await_effect_restore_port(activate)
      } else {
        no_node_active_publication()
      }
    } catch {
      NodeEffectRestoreHostFailure(cause) =>
        refuse_node_publication_activation(cause)
    }
  })
}

///|
#export_name("clientReadNodeActivePublication")
pub fn client_read_node_active_publication(
  owner : NodePublicationActivation,
  read : (NodePublicationActivationValue) -> NodePublicationActivationValue,
) -> NodePublicationActivationValue {
  match owner.active {
    Some(active) => read(active)
    None => no_node_active_publication()
  }
}

///|
#export_name("clientStopNodePublicationActivation")
pub fn client_stop_node_publication_activation(
  owner : NodePublicationActivation,
  stop_model : () -> Unit,
  close : (NodePublicationActivationValue) -> @js_async.Promise[
    NodePublicationActivationValue,
  ],
) -> @js_async.Promise[NodePublicationActivationValue] {
  @js_async.Promise::from_async(() => {
    try {
      restore_effect_port(stop_model)
      if owner.flight is Some(flight) {
        // The caller of activate gets its original rejection. Shutdown still
        // awaits the custody transfer and closes the original Journal.
        let _ = await_effect_restore_port(() => flight) catch {
          NodeEffectRestoreHostFailure(_) => no_node_active_publication()
        }
      }
      if owner.active is Some(active) {
        await_effect_restore_port(() => close(active)) |> ignore
      }
      no_node_active_publication()
    } catch {
      NodeEffectRestoreHostFailure(cause) =>
        refuse_node_publication_activation(cause)
    }
  })
}

///|
pub(all) struct NodePublicationActivationRecovery {
  start_retirement : () -> @js_async.Promise[NodePublicationActivationValue]
  recover_approved : () -> Unit
  recover_models : () -> Unit
  start_clock : () -> Unit
}

///|
#export_name("clientStartNodePublicationActivationRecovery")
pub fn client_start_node_publication_activation_recovery(
  retained_checkpoints : Bool,
  read_only : Bool,
  ports : NodePublicationActivationRecovery,
) -> @js_async.Promise[NodePublicationActivationValue] {
  @js_async.Promise::from_async(() => {
    try {
      if !retained_checkpoints && !read_only {
        await_effect_restore_port(ports.start_retirement) |> ignore
        restore_effect_port(ports.recover_approved)
        restore_effect_port(ports.recover_models)
        restore_effect_port(ports.start_clock)
      }
      no_node_active_publication()
    } catch {
      NodeEffectRestoreHostFailure(cause) =>
        refuse_node_publication_activation(cause)
    }
  })
}

///|
extern "js" fn node_publication_answer_missing(
  value : NodePublicationActivationValue,
) -> Bool = "value => value === undefined"

///|
#export_name("clientRequireNodePublicationAnswer")
pub fn client_require_node_publication_answer(
  value : NodePublicationActivationValue,
) -> NodePublicationActivationValue {
  if node_publication_answer_missing(value) {
    @node_journal.abort_write(
      @node_journal.coded_error("CheckpointSignerUnavailable"),
    )
  }
  value
}
