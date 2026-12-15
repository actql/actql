///|
#external
pub type NodeInferCleanupChild

///|
#external
pub type NodeInferCleanupReply

///|
pub(all) struct NodeInferCleanupPorts {
  evidence : () -> NodeInferCleanupChild
  forget_evidence : () -> Unit
  execution : () -> NodeInferCleanupChild
  capture : () -> NodeInferCleanupChild
  operation : () -> NodeInferCleanupChild
  publication_pending : () -> NodeInferCleanupReply
  retire_publication : () -> @js_async.Promise[NodeInferCleanupReply]
  release_publication : () -> NodeInferCleanupReply
  continuation : () -> NodeInferCleanupChild
  release_model_input : () -> Unit
  content : () -> NodeInferCleanupChild
  forget_content : () -> Unit
  keyed_content : () -> NodeInferCleanupChild
  forget_keyed_content : () -> Unit
  source : () -> NodeInferCleanupChild
  forget_source : () -> Unit
  has_original : () -> Bool
  original_pending : () -> Bool
  original_closed : () -> Bool
  retire_original : () -> @js_async.Promise[NodeInferCleanupReply]
}

///|
priv enum NodeInferCloseProgress {
  Unstarted
  Retrying
  Released
}

///|
pub struct NodeInferCleanup {
  priv mut capture : NodeInferCloseProgress
  priv mut continuation : NodeInferCloseProgress
  priv mut pending : @js_async.Promise[NodeInferCleanupReply]?
}

///|
priv suberror NodeInferCleanupFailure {
  NodeInferCleanupHostFailure(@node_journal.HostError)
}

///|
extern "js" fn NodeInferCleanupChild::present(self : Self) -> Bool = "child => child !== undefined"

///|
extern "js" fn NodeInferCleanupChild::close_now(
  self : Self,
) -> @js_async.Promise[NodeInferCleanupReply] = "child => child.close()"

///|
extern "js" fn NodeInferCleanupChild::retry_close(
  self : Self,
) -> @js_async.Promise[NodeInferCleanupReply] = "child => child.cleanup()"

///|
extern "js" fn NodeInferCleanupChild::cleanup_pending(
  self : Self,
) -> NodeInferCleanupReply = "child => child.cleanupPending()"

///|
extern "js" fn NodeInferCleanupReply::is_true(self : Self) -> Bool = "value => value === true"

///|
extern "js" fn NodeInferCleanupReply::is_false(self : Self) -> Bool = "value => value === false"

///|
extern "js" fn NodeInferCleanupReply::truthy(self : Self) -> Bool = "value => Boolean(value)"

///|
extern "js" fn node_infer_cleanup_reply(result : Bool) -> NodeInferCleanupReply = "result => result"

///|
extern "js" fn reject_node_infer_cleanup(
  cause : @node_journal.HostError,
) -> NodeInferCleanupReply = "cause => Promise.reject(cause)"

///|
extern "js" fn no_node_infer_cleanup() -> @js_async.Promise[
  NodeInferCleanupReply,
] = "() => undefined"

///|
extern "js" fn track_node_infer_cleanup(
  operation : @js_async.Promise[NodeInferCleanupReply],
  completed : (NodeInferCleanupReply) -> Unit,
  failed : () -> Unit,
) -> Unit = "(operation, completed, failed) => { operation.then(completed, failed) }"

///|
fn[T] call_node_infer_cleanup(
  action : () -> T,
) -> T raise NodeInferCleanupFailure {
  match @node_journal.attempt(action) {
    Ok(result) => result
    Err(cause) => raise NodeInferCleanupHostFailure(cause)
  }
}

///|
async fn wait_node_infer_cleanup(
  action : () -> @js_async.Promise[NodeInferCleanupReply],
) -> NodeInferCleanupReply raise NodeInferCleanupFailure {
  let unavailable = NodeInferCleanupHostFailure(
    @node_journal.type_error("InstalledInferOriginalCleanupUnavailable"),
  )
  let result = @node_journal.await_value(
    action,
    cause => NodeInferCleanupHostFailure(cause),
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
#export_name("clientCreateNodeInferCleanup")
pub fn client_create_node_infer_cleanup() -> NodeInferCleanup {
  { capture: Unstarted, continuation: Unstarted, pending: None, }
}

///|
#export_name("clientNodeInferCleanupPending")
pub fn NodeInferCleanup::client_node_infer_cleanup_pending(
  self : NodeInferCleanup,
  ports : NodeInferCleanupPorts,
) -> Bool {
  let evidence = (ports.evidence)()
  if evidence.present() && evidence.cleanup_pending().is_true() {
    return true
  }
  if !(self.capture is Released) ||
    ((ports.continuation)().present() && !(self.continuation is Released)) ||
    (ports.source)().present() {
    return true
  }
  let content = (ports.content)()
  if content.present() && content.cleanup_pending().is_true() {
    return true
  }
  let keyed_content = (ports.keyed_content)()
  if keyed_content.present() && keyed_content.cleanup_pending().is_true() {
    return true
  }
  (ports.original_pending)()
}

///|
async fn release_node_infer_borrow(
  read_child : () -> NodeInferCleanupChild,
  strict : Bool,
) -> Bool raise NodeInferCleanupFailure {
  if wait_node_infer_cleanup(() => read_child().retry_close()).is_false() {
    return false
  }
  let pending = call_node_infer_cleanup(() => read_child().cleanup_pending())
  if strict {
    pending.is_false()
  } else {
    !pending.truthy()
  }
}

///|
async fn close_node_infer_child(
  child : NodeInferCleanupChild,
  retry : Bool,
  pending : () -> NodeInferCleanupReply,
) -> NodeInferCloseProgress raise NodeInferCleanupFailure {
  guard child.present() else { return Released }
  let reply = wait_node_infer_cleanup(() => {
    if retry {
      child.retry_close()
    } else {
      child.close_now()
    }
  })
  if !reply.is_false() && call_node_infer_cleanup(pending).is_false() {
    Released
  } else {
    Retrying
  }
}

///|
async fn retire_node_infer_cleanup(
  state : NodeInferCleanup,
  ports : NodeInferCleanupPorts,
) -> Bool raise NodeInferCleanupFailure {
  let evidence = (ports.evidence)()
  if evidence.present() {
    guard release_node_infer_borrow(ports.evidence, false) else { return false }
    (ports.forget_evidence)()
  }
  let mut failure : NodeInferCleanupFailure? = None
  if !(state.capture is Released) {
    let retry = state.capture is Retrying
    state.capture = Retrying
    try {
      if call_node_infer_cleanup(ports.publication_pending).truthy() {
        guard wait_node_infer_cleanup(ports.retire_publication).truthy() &&
          call_node_infer_cleanup(ports.release_publication).truthy() else {
          return false
        }
      }
      let execution = (ports.execution)()
      let child = if execution.present() {
        execution
      } else {
        let capture = (ports.capture)()
        if capture.present() {
          capture
        } else {
          (ports.operation)()
        }
      }
      state.capture = close_node_infer_child(child, retry, () => {
        child.cleanup_pending()
      })
    } catch {
      cause => failure = Some(cause)
    }
  }
  let continuation = (ports.continuation)()
  if continuation.present() && !(state.continuation is Released) {
    let retry = state.continuation is Retrying
    state.continuation = Retrying
    try {
      state.continuation = close_node_infer_child(continuation, retry, () => {
        (ports.continuation)().cleanup_pending()
      })
    } catch {
      cause => if failure is None { failure = Some(cause) }
    }
  }
  if state.capture is Released && !(ports.continuation)().present() {
    call_node_infer_cleanup(ports.release_model_input)
  }
  if failure is Some(cause) {
    raise cause
  }
  guard state.capture is Released &&
    (!(ports.continuation)().present() || state.continuation is Released) else {
    return false
  }
  let content = (ports.content)()
  if content.present() {
    guard release_node_infer_borrow(ports.content, true) else { return false }
    (ports.forget_content)()
  }
  let keyed_content = (ports.keyed_content)()
  if keyed_content.present() {
    guard release_node_infer_borrow(ports.keyed_content, true) else {
      return false
    }
    (ports.forget_keyed_content)()
  }
  let source = (ports.source)()
  if source.present() {
    guard !wait_node_infer_cleanup(() => source.close_now()).is_false() else {
      return false
    }
    (ports.forget_source)()
  }
  if (ports.has_original)() &&
    state.capture is Released &&
    (!(ports.continuation)().present() || state.continuation is Released) {
    guard wait_node_infer_cleanup(ports.retire_original).truthy() else {
      return false
    }
  }
  !call_node_infer_cleanup(() => state.client_node_infer_cleanup_pending(ports))
}

///|
#export_name("clientCloseNodeInferCleanup")
pub fn NodeInferCleanup::client_close_node_infer_cleanup(
  self : NodeInferCleanup,
  ports : NodeInferCleanupPorts,
) -> @js_async.Promise[NodeInferCleanupReply] {
  if self.pending is Some(pending) {
    return pending
  }
  if (ports.original_closed)() {
    return no_node_infer_cleanup()
  }
  let operation = @js_async.Promise::from_async(() => {
    node_infer_cleanup_reply(retire_node_infer_cleanup(self, ports)) catch {
      NodeInferCleanupHostFailure(cause) => reject_node_infer_cleanup(cause)
    }
  })
  self.pending = Some(operation)
  track_node_infer_cleanup(
    operation,
    complete => if !complete.is_true() { self.pending = None },
    () => self.pending = None,
  )
  operation
}
