///|
pub struct NodeInferOriginalReadCleanup {
  priv mut stopped : Bool
  priv mut close_attempted : Bool
  priv mut physical_released : Bool
  priv mut settled : Bool
  priv mut scope_released : Bool
}

///|
pub(all) struct NodeInferOriginalScopePorts {
  assert_original : (Bool) -> Unit
  clear_deferred_read : () -> Unit
  has_read : () -> Bool
  stop_read : () -> Unit
  read_child : () -> NodeInferCleanupChild
  settle_read : () -> Unit
  forget_read : () -> Unit
  finish_scope : () -> NodeInferCleanupReply
  forget_scope : () -> Unit
}

///|
pub(all) struct NodeInferOriginalReadPorts {
  has_restored : () -> Bool
  retire_restored : () -> @js_async.Promise[NodeInferCleanupReply]
  forget_restored : () -> Unit
  has_direct : () -> Bool
  retire_direct : () -> @js_async.Promise[NodeInferCleanupReply]
  forget_direct : () -> Unit
  has_scope : () -> Bool
  scope : () -> NodeInferOriginalScopePorts
}

///|
#export_name("clientCreateNodeInferOriginalReadCleanup")
pub fn client_create_node_infer_original_read_cleanup(
  has_preparation : Bool,
) -> NodeInferOriginalReadCleanup {
  {
    stopped: false,
    close_attempted: false,
    physical_released: !has_preparation,
    settled: !has_preparation,
    scope_released: !has_preparation,
  }
}

///|
#export_name("clientAbandonNodeInferOriginalReadScope")
pub fn NodeInferOriginalReadCleanup::client_abandon_node_infer_original_read_scope(
  self : NodeInferOriginalReadCleanup,
) -> Unit {
  self.physical_released = true
  self.settled = true
  self.scope_released = true
}

///|
#export_name("clientNodeInferOriginalScopeReleased")
pub fn NodeInferOriginalReadCleanup::client_node_infer_original_scope_released(
  self : NodeInferOriginalReadCleanup,
) -> Bool {
  self.scope_released
}

///|
#export_name("clientNodeInferOriginalReadStopping")
pub fn NodeInferOriginalReadCleanup::client_node_infer_original_read_stopping(
  self : NodeInferOriginalReadCleanup,
) -> Bool {
  self.scope_released || self.stopped
}

///|
#export_name("clientNodeInferOriginalReadPending")
pub fn NodeInferOriginalReadCleanup::client_node_infer_original_read_pending(
  self : NodeInferOriginalReadCleanup,
) -> Bool {
  !self.settled || !self.scope_released
}

///|
#export_name("clientNodeInferOriginalReadClosed")
pub fn NodeInferOriginalReadCleanup::client_node_infer_original_read_closed(
  self : NodeInferOriginalReadCleanup,
) -> Bool {
  self.stopped && self.scope_released
}

///|
async fn retire_node_infer_original_scope(
  state : NodeInferOriginalReadCleanup,
  ports : NodeInferOriginalScopePorts,
) -> Bool raise NodeInferCleanupFailure {
  let assert_original = () => {
    call_node_infer_cleanup(() => (ports.assert_original)(state.settled))
  }
  assert_original()
  (ports.clear_deferred_read)()
  if !(ports.has_read)() {
    // A failed admission left only the original Scope. No child stop or
    // confirmation is fabricated for the attempted read.
    state.stopped = true
    state.physical_released = true
    state.settled = true
  } else if !state.stopped {
    call_node_infer_cleanup(ports.stop_read)
    assert_original()
    state.stopped = true
  }
  if !state.physical_released {
    let child = (ports.read_child)()
    let retry = state.close_attempted
    state.close_attempted = true
    let reply = wait_node_infer_cleanup(() => {
      if retry {
        child.retry_close()
      } else {
        child.close_now()
      }
    })
    let complete = !reply.is_false() &&
      call_node_infer_cleanup(() => child.cleanup_pending()).is_false()
    assert_original()
    state.physical_released = complete
    guard complete else { return false }
  }
  if !state.settled {
    call_node_infer_cleanup(ports.settle_read)
    assert_original()
    state.settled = true
    (ports.forget_read)()
  }
  // The original Scope's census still owns acknowledgement of any other
  // outstanding children after this read has been settled.
  if !state.scope_released {
    state.scope_released = call_node_infer_cleanup(ports.finish_scope).is_true()
  }
  assert_original()
  if state.scope_released {
    (ports.forget_scope)()
  }
  state.settled && state.scope_released
}

///|
#export_name("clientRetireNodeInferOriginalRead")
pub fn client_retire_node_infer_original_read(
  state : NodeInferOriginalReadCleanup,
  ports : NodeInferOriginalReadPorts,
) -> @js_async.Promise[NodeInferCleanupReply] {
  @js_async.Promise::from_async(() => {
    try {
      let complete = if (ports.has_restored)() {
        if wait_node_infer_cleanup(ports.retire_restored).is_true() {
          (ports.forget_restored)()
          state.stopped = true
          state.client_abandon_node_infer_original_read_scope()
          true
        } else {
          false
        }
      } else if (ports.has_direct)() {
        if wait_node_infer_cleanup(ports.retire_direct).truthy() {
          (ports.forget_direct)()
          state.stopped = true
          state.client_abandon_node_infer_original_read_scope()
          true
        } else {
          false
        }
      } else if (ports.has_scope)() {
        retire_node_infer_original_scope(
          state,
          call_node_infer_cleanup(ports.scope),
        )
      } else {
        true
      }
      node_infer_cleanup_reply(complete)
    } catch {
      NodeInferCleanupHostFailure(cause) => reject_node_infer_cleanup(cause)
    }
  })
}
