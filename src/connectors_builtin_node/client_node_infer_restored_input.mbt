///|
#external
pub type NodeRestoredInferKeyedSource

///|
#external
pub type NodeRestoredInferStore

///|
#external
pub type NodeRestoredInferFrame

///|
#external
pub type NodeRestoredInferSourceRead

///|
#external
pub type NodeRestoredInferInputResult

///|
pub(all) struct NodeRestoredInferSourceContinuation {
  prepare : () -> @js_async.Promise[Unit]
  before_read : () -> @js_async.Promise[NodeRestoredInferSourceRead]
  has_retained : (NodeRestoredInferSourceRead) -> Bool
}

///|
pub(all) struct NodeRestoredInferSourcePorts {
  confirm_serialized : () -> Unit
  authorize_serialized : (() -> Unit) -> @js_async.Promise[
    NodeRestoredInferInputResult,
  ]
  has_saved : () -> Bool
  open_saved : (() -> Unit) -> @js_async.Promise[
    NodeRestoredInferSourceContinuation,
  ]
}

///|
pub(all) struct NodeRestoredInferInputPorts {
  retain : () -> Unit
  source_count : () -> Int32
  prepare_source : (Int32) -> NodeRestoredInferSourcePorts
  source_current : () -> Unit
  serialized : () -> Bool
  can_confirm_serialized : () -> Bool
  has_keyed : () -> Bool
  can_recover_keyed : () -> Bool
  prepare_keyed : () -> @js_async.Promise[NodeRestoredInferKeyedSource]
  borrow_content_store : () -> @js_async.Promise[NodeRestoredInferStore]
  recover_keyed : (NodeRestoredInferKeyedSource, NodeRestoredInferStore) -> @js_async.Promise[
    NodeRestoredInferFrame,
  ]
  retain_issuer : (NodeRestoredInferFrame) -> Unit
  restore_read : () -> Unit
  deferred_segments : () -> Bool
  model_current : () -> Unit
  lower_segments : () -> Unit
  use_composed_input : () -> Unit
}

///|
priv suberror NodeRestoredInferInputFailure {
  NodeRestoredInferHostFailure(@node_journal.HostError)
}

///|
extern "js" fn complete_node_restored_infer_input() -> NodeRestoredInferInputResult = "() => undefined"

///|
extern "js" fn reject_node_restored_infer_input(
  cause : @node_journal.HostError,
) -> NodeRestoredInferInputResult = "cause => Promise.reject(cause)"

///|
fn[T] call_node_restored_infer_input(
  action : () -> T,
) -> T raise NodeRestoredInferInputFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeRestoredInferHostFailure(cause)
  }
}

///|
async fn[T] await_node_restored_infer_input(
  action : () -> @js_async.Promise[T],
) -> T raise NodeRestoredInferInputFailure {
  let unavailable = NodeRestoredInferHostFailure(
    node_publication_plain_error("InstalledModelRecoveryPreparationUnavailable"),
  )
  let result = @node_journal.await_value(
    action,
    cause => NodeRestoredInferHostFailure(cause),
    unavailable,
  ) catch {
    _ => raise unavailable
  }
  match result {
    Ok(value) => value
    Err(cause) => raise cause
  }
}

///|
async fn restore_node_infer_source(
  ports : NodeRestoredInferInputPorts,
  count : Int32,
) -> Unit raise NodeRestoredInferInputFailure {
  let source = call_node_restored_infer_input(() => {
    (ports.prepare_source)(count)
  })
  let serialized = call_node_restored_infer_input(ports.serialized)
  if serialized && call_node_restored_infer_input(ports.can_confirm_serialized) {
    call_node_restored_infer_input(source.confirm_serialized)
    let _ = await_node_restored_infer_input(() => {
      (source.authorize_serialized)(ports.source_current)
    })
    return
  }
  let custody_unavailable = NodeRestoredInferHostFailure(
    node_publication_plain_error("ModelSourceClosureCustodyUnavailable"),
  )
  guard call_node_restored_infer_input(source.has_saved) else {
    raise custody_unavailable
  }
  let continuation = await_node_restored_infer_input(() => {
    (source.open_saved)(ports.source_current)
  })
  await_node_restored_infer_input(continuation.prepare)
  call_node_restored_infer_input(ports.source_current)
  let read = await_node_restored_infer_input(continuation.before_read)
  call_node_restored_infer_input(ports.source_current)
  guard call_node_restored_infer_input(() => (continuation.has_retained)(read)) else {
    raise custody_unavailable
  }
}

///|
async fn restore_node_infer_keyed_input(
  ports : NodeRestoredInferInputPorts,
) -> Unit raise NodeRestoredInferInputFailure {
  guard call_node_restored_infer_input(ports.can_recover_keyed) else {
    raise NodeRestoredInferHostFailure(
      node_publication_plain_error(
        "InstalledCapturedContentRecoveryUnavailable",
      ),
    )
  }
  let keyed_source = await_node_restored_infer_input(ports.prepare_keyed)
  let store = await_node_restored_infer_input(ports.borrow_content_store)
  let frame = await_node_restored_infer_input(() => {
    (ports.recover_keyed)(keyed_source, store)
  })
  if !call_node_restored_infer_input(ports.serialized) {
    call_node_restored_infer_input(() => (ports.retain_issuer)(frame))
  }
}

///|
fn finish_node_restored_infer_input(
  ports : NodeRestoredInferInputPorts,
) -> Unit raise NodeRestoredInferInputFailure {
  call_node_restored_infer_input(ports.restore_read)
  if call_node_restored_infer_input(ports.deferred_segments) {
    call_node_restored_infer_input(ports.model_current)
    call_node_restored_infer_input(ports.lower_segments)
    call_node_restored_infer_input(ports.model_current)
  }
  if !call_node_restored_infer_input(ports.serialized) {
    call_node_restored_infer_input(ports.use_composed_input)
  }
}

///|
fn pending_node_restored_infer_input(
  pending : @js_async.Promise[NodeRestoredInferInputResult],
) -> NodeRestoredInferInputResult = "%identity"

///|
#export_name("clientRestoreNodeInferInput")
pub fn client_restore_node_infer_input(
  ports : NodeRestoredInferInputPorts,
) -> NodeRestoredInferInputResult {
  try {
    call_node_restored_infer_input(ports.retain)
    let source_count = call_node_restored_infer_input(ports.source_count)
    if source_count == 0 && !call_node_restored_infer_input(ports.has_keyed) {
      finish_node_restored_infer_input(ports)
      complete_node_restored_infer_input()
    } else {
      pending_node_restored_infer_input(
        @js_async.Promise::from_async(() => {
          try {
            if source_count != 0 {
              restore_node_infer_source(ports, source_count)
            }
            if source_count == 0 ||
              call_node_restored_infer_input(ports.has_keyed) {
              restore_node_infer_keyed_input(ports)
            }
            finish_node_restored_infer_input(ports)
            complete_node_restored_infer_input()
          } catch {
            NodeRestoredInferHostFailure(cause) =>
              reject_node_restored_infer_input(cause)
          }
        }),
      )
    }
  } catch {
    NodeRestoredInferHostFailure(cause) => {
      @node_journal.abort_write(cause)
      panic()
    }
  }
}
