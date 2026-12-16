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
priv struct NodePublicationActivation {
  mut flight : @js_async.Promise[NodePublicationActivationValue]?
  mut active : NodePublicationActivationValue?
}

///|
fn client_own_node_publication_activation() -> NodePublicationActivation {
  { flight: None, active: None, }
}

///|
fn client_activate_node_publication(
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
fn client_probe_node_publication_activation(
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
fn client_read_node_active_publication(
  owner : NodePublicationActivation,
  read : (NodePublicationActivationValue) -> NodePublicationActivationValue,
) -> NodePublicationActivationValue {
  match owner.active {
    Some(active) => read(active)
    None => no_node_active_publication()
  }
}

///|
fn client_stop_node_publication_activation(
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
fn client_require_node_publication_answer(
  value : NodePublicationActivationValue,
) -> NodePublicationActivationValue {
  if node_publication_answer_missing(value) {
    @node_journal.abort_write(
      @node_journal.coded_error("CheckpointSignerUnavailable"),
    )
  }
  value
}

///|
pub(all) struct NodeHostPublicationSelection {
  deferred : Bool
  remote : Bool
  read_only : Bool
  configured_source_only : Bool
  checkpoint_signer : Bool
}

///|
type NodeHostPublicationRead = () -> NodePublicationActivationValue

///|
type NodeHostPublicationWork = (NodePublicationActivationValue) -> @js_async.Promise[
  NodePublicationActivationValue,
]

///|
type NodeStartHostPublicationWork = (
  NodePublicationActivationValue,
  NodeHostPublicationWork,
) -> @js_async.Promise[NodePublicationActivationValue]

///|
pub(all) struct NodeHostPublicationPorts {
  initialize : () -> @js_async.Promise[NodePublicationActivationValue]
  current : () -> Unit
  probe_retirement : () -> Bool
  bind_eager_local : (
    NodePublicationActivationValue,
    NodePublicationActivationValue,
  ) -> NodePublicationActivationValue
  bind_deferred_local : (
    NodeStartHostPublicationWork,
    NodeHostPublicationRead,
    NodePublicationActivationValue,
  ) -> NodePublicationActivationValue
  stop_model : () -> Unit
}

///|
extern "js" fn node_active_publication_field(
  active : NodePublicationActivationValue,
  field : String,
) -> NodePublicationActivationValue = "(active, field) => active[field]"

///|
extern "js" fn deny_node_publication_acquisition_inspection() -> NodePublicationActivationValue =
  #|() => async () => { throw new Error("AcquisitionInspectionDenied"); }

///|
extern "js" fn node_publication_remote_host(
  host : NodePublicationActivationValue,
  active : NodePublicationActivationValue,
  inspect : NodePublicationActivationValue,
) -> NodePublicationActivationValue =
  #|(host, active, inspectAcquisition) =>
  #|  Object.assign(host, active.lifespan, {hostOperations: active.hostOperations, inspectAcquisition})

///|
extern "js" fn node_publication_local_host(
  host : NodePublicationActivationValue,
  active : NodePublicationActivationValue,
  port : NodePublicationActivationValue,
) -> NodePublicationActivationValue = "(host, active, port) => Object.assign(host, active.lifespan, {port})"

///|
extern "js" fn node_publication_deferred_host(
  host : NodePublicationActivationValue,
  metadata : NodePublicationActivationValue,
  port : NodePublicationActivationValue,
  prepare : () -> @js_async.Promise[NodePublicationActivationValue],
  close : NodeHostPublicationRead,
) -> NodePublicationActivationValue =
  #|(host, metadata, port, prepareShutdown, closePublicationStore) => Object.assign(host, {
  #|  port, sourceProfile: metadata.sourceProfile, installedEffect: metadata.installedEffect,
  #|  observation: metadata.observation, initialControl: metadata.initialControl, retireModelRuntime: metadata.retireModelRuntime,
  #|  prepareShutdown, closeRequestJournal: metadata.closeRequestJournal, closePublicationStore, diagnostic: metadata.diagnostic,
  #|})

///|
extern "js" fn node_publication_deferred_answer(
  answer : (FixedArray[NodePublicationActivationValue]) -> @js_async.Promise[
    NodePublicationActivationValue,
  ],
) -> NodePublicationActivationValue = "answer => (...args) => answer(args)"

///|
extern "js" fn call_node_publication_answer(
  answer : NodePublicationActivationValue,
  args : FixedArray[NodePublicationActivationValue],
) -> @js_async.Promise[NodePublicationActivationValue] = "(answer, args) => answer(...args)"

///|
extern "js" fn prepare_node_active_publication_shutdown(
  active : NodePublicationActivationValue,
) -> @js_async.Promise[NodePublicationActivationValue] = "active => active.lifespan.prepareShutdown()"

///|
extern "js" fn close_node_active_publication_store(
  active : NodePublicationActivationValue,
) -> NodePublicationActivationValue = "active => active.lifespan.closePublicationStore()"

///|
fn run_node_host_publication_action(
  action : async () -> NodePublicationActivationValue raise NodeEffectRestoreFailure,
) -> @js_async.Promise[NodePublicationActivationValue] {
  @js_async.Promise::from_async(() => {
    action() catch {
      NodeEffectRestoreHostFailure(cause) =>
        refuse_node_publication_activation(cause)
    }
  })
}

///|
async fn node_publication_open_host(
  host : NodePublicationActivationValue,
  selection : NodeHostPublicationSelection,
  deferred_metadata : NodeHostPublicationRead,
  ports : NodeHostPublicationPorts,
) -> NodePublicationActivationValue raise NodeEffectRestoreFailure {
  if !selection.deferred {
    let active = await_effect_restore_port(ports.initialize)
    if selection.remote {
      let inspect = if selection.configured_source_only {
        node_active_publication_field(active, "inspectAcquisition")
      } else {
        deny_node_publication_acquisition_inspection()
      }
      return node_publication_remote_host(host, active, inspect)
    }
    let answer = if selection.read_only {
      no_node_active_publication()
    } else {
      node_active_publication_field(active, "answerScopedCheckpoint")
    }
    let port = restore_effect_port(() => {
      (ports.bind_eager_local)(
        node_active_publication_field(active, "ingress"),
        answer,
      )
    })
    return node_publication_local_host(host, active, port)
  }

  let owner = client_own_node_publication_activation()
  let activate = () => {
    client_activate_node_publication(owner, ports.current, ports.initialize)
  }
  await_effect_restore_port(() => {
    client_probe_node_publication_activation(ports.probe_retirement, activate)
  })
  |> ignore
  let start : NodeStartHostPublicationWork = (_, execute) => {
    run_node_host_publication_action(() => {
      let active = await_effect_restore_port(activate)
      await_effect_restore_port(() => {
        execute(node_active_publication_field(active, "ingress"))
      })
    })
  }
  let read = () => {
    client_read_node_active_publication(owner, active => {
      node_active_publication_field(active, "ingress")
    })
  }
  let answer = if selection.checkpoint_signer {
    node_publication_deferred_answer(args => {
      run_node_host_publication_action(() => {
        let active = await_effect_restore_port(activate)
        let answer = restore_effect_port(() => {
          client_require_node_publication_answer(
            node_active_publication_field(active, "answerScopedCheckpoint"),
          )
        })
        await_effect_restore_port(() => {
          call_node_publication_answer(answer, args)
        })
      })
    })
  } else {
    no_node_active_publication()
  }
  let port = restore_effect_port(() => {
    (ports.bind_deferred_local)(start, read, answer)
  })
  node_publication_deferred_host(
    host,
    deferred_metadata(),
    port,
    () => {
      client_stop_node_publication_activation(
        owner,
        ports.stop_model,
        prepare_node_active_publication_shutdown,
      )
    },
    () => {
      client_read_node_active_publication(
        owner, close_node_active_publication_store,
      )
    },
  )
}

///|
#export_name("clientOpenNodeHostPublication")
pub fn client_open_node_host_publication(
  host : NodePublicationActivationValue,
  selection : NodeHostPublicationSelection,
  deferred_metadata : NodeHostPublicationRead,
  ports : NodeHostPublicationPorts,
) -> @js_async.Promise[NodePublicationActivationValue] {
  run_node_host_publication_action(() => {
    node_publication_open_host(host, selection, deferred_metadata, ports)
  })
}
