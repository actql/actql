///|
pub(all) struct ClientNodePublicationShutdownPorts {
  stop_decisions : () -> Unit
  stop_effect_retirement : () -> Unit
  drain_dispatch : () -> @js_async.Promise[Unit]
  drain_resumes : () -> @js_async.Promise[Unit]
  drain_effect_retirement : () -> @js_async.Promise[Unit]
  stop_model_runtime : () -> Unit
  authorization_cleanup_pending : () -> Bool
  close_reads_pending : () -> @js_async.Promise[Bool]
}

///|
extern "js" fn observe_node_lifecycle_result(
  pending : @js_async.Promise[Result[Unit, @node_journal.HostError]],
  complete : (Result[Unit, @node_journal.HostError]) -> Unit,
) -> @js_async.Promise[Unit] = "(pending, complete) => pending.then(complete)"

///|
fn finish_node_lifecycle(
  action : async () -> Result[Unit, @node_journal.HostError],
) -> @js_async.Promise[Unit] {
  observe_node_lifecycle_result(@js_async.Promise::from_async(action), result => {
    if result is Err(cause) {
      @node_journal.abort_write(cause)
    }
  })
}

///|
async fn prepare_node_publication_shutdown(
  dispatch : @js_async.Promise[Unit],
  sources : ClientNodeSourceCaptureRetirements,
  ports : ClientNodePublicationShutdownPorts,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "PublicationStoreCleanupPending",
  )
  for drain in [() => dispatch, ports.drain_resumes] {
    if @node_journal.await_action(drain, cause => cause, unavailable)
      is Err(cause) {
      return Err(cause)
    }
  }
  if sources.drain() is Err(cause) {
    return Err(cause)
  }
  if @node_journal.await_action(
      ports.drain_effect_retirement,
      cause => cause,
      unavailable,
    )
    is Err(cause) {
    return Err(cause)
  }
  match
    @node_journal.attempt(() => {
      (ports.stop_model_runtime)()
      (ports.authorization_cleanup_pending)()
    }) {
    Err(cause) => return Err(cause)
    Ok(true) =>
      return Err(
        node_publication_coded_error("ExecutionAuthorizationCleanupPending"),
      )
    Ok(false) => ()
  }
  let cleanup_pending = node_publication_coded_error("ResultReadCleanupPending")
  match
    @node_journal.await_value(
      ports.close_reads_pending,
      cause => cause,
      cleanup_pending,
    ) {
    Ok(false) => Ok(())
    Ok(true) => Err(cleanup_pending)
    Err(cause) => Err(cause)
  }
}

///|
#export_name("clientPrepareNodePublicationShutdown")
pub fn client_prepare_node_publication_shutdown(
  clock : ClientNodeCheckpointClock,
  sources : ClientNodeSourceCaptureRetirements,
  ports : ClientNodePublicationShutdownPorts,
) -> @js_async.Promise[Unit] {
  let dispatch = @node_journal.attempt(() => {
    (ports.stop_decisions)()
    clock.client_stop_node_checkpoint_clock()
    (ports.stop_effect_retirement)()
    (ports.drain_dispatch)()
  })
  finish_node_lifecycle(() => {
    match dispatch {
      Ok(dispatch) =>
        prepare_node_publication_shutdown(dispatch, sources, ports)
      Err(cause) => Err(cause)
    }
  })
}

///|
extern "js" fn node_host_publication_lifespan(
  original : NodeRunRequestValue,
  prepare : () -> @js_async.Promise[Unit],
  close_journal : NodeRunRequestValue,
  close_store : NodeRunRequestValue,
) -> NodeRunRequestValue =
  #|(original, prepareShutdown, closeRequestJournal, closePublicationStore) =>
  #|  ({...original, prepareShutdown, closeRequestJournal, closePublicationStore})

///|
#export_name("clientNodeHostPublicationLifespan")
pub fn client_node_host_publication_lifespan(
  clock : ClientNodeCheckpointClock,
  sources : ClientNodeSourceCaptureRetirements,
  original : NodeRunRequestValue,
  close_journal : NodeRunRequestValue,
  close_store : NodeRunRequestValue,
  ports : ClientNodePublicationShutdownPorts,
) -> NodeRunRequestValue {
  node_host_publication_lifespan(
    original,
    () => client_prepare_node_publication_shutdown(clock, sources, ports),
    close_journal,
    close_store,
  )
}
