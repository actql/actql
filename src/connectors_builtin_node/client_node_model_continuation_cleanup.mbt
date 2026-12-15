///|
#external
pub type NodeModelRawReadCleanup

///|
pub(all) struct NodeModelContinuationCleanupPorts {
  mark_unavailable : () -> Unit
  owner_available : () -> Bool
  token_available : () -> Bool
  gate_opening : () -> Bool
  original_save_pending : () -> Bool
  original_dispatch_pending : () -> Bool
  raw_originals_pending : () -> Bool
  raw_read : () -> NodeModelRawReadCleanup
  forget_raw_read : () -> Unit
  notify : () -> Unit
  gate : () -> NodeInferCleanupChild
  operation_pending : () -> Bool
  has_saved_cut : () -> Bool
  has_invalidation : () -> Bool
  has_cut_match : () -> Bool
  has_cut_document : () -> Bool
  retire_saved_cut : () -> Unit
  release_originals : () -> Unit
}

///|
pub struct NodeModelContinuationCleanup {
  priv mut raw_retry_running : Bool
  priv mut gate : NodeInferCloseProgress
}

///|
extern "js" fn NodeModelRawReadCleanup::present(self : Self) -> Bool =
  #| handle => handle !== undefined

///|
extern "js" fn NodeModelRawReadCleanup::pending(self : Self) -> Bool =
  #| handle => handle.status().pending === true

///|
extern "js" fn NodeModelRawReadCleanup::schedule_retry(
  self : Self,
  settled : () -> Unit,
) -> Unit =
  #| (handle, settled) => {
  #|   Promise.resolve().then(() => handle.retry()).catch(() => {}).finally(settled)
  #| }

///|
extern "js" fn close_node_model_gate(
  gate : NodeInferCleanupChild,
) -> NodeInferCleanupReply = "gate => gate.close()"

///|
extern "js" fn retry_node_model_gate_close(
  gate : NodeInferCleanupChild,
) -> NodeInferCleanupReply = "gate => gate.cleanup()"

///|
#export_name("clientCreateNodeModelContinuationCleanup")
pub fn client_create_node_model_continuation_cleanup() -> NodeModelContinuationCleanup {
  { raw_retry_running: false, gate: Unstarted, }
}

///|
#export_name("clientCleanupNodeModelContinuation")
pub fn NodeModelContinuationCleanup::cleanup_node_model_continuation(
  self : Self,
  ports : NodeModelContinuationCleanupPorts,
) -> Bool {
  (ports.mark_unavailable)()
  if (ports.gate_opening)() ||
    (ports.original_save_pending)() ||
    (ports.original_dispatch_pending)() ||
    (ports.raw_originals_pending)() ||
    self.raw_retry_running {
    return false
  }
  let raw_read = (ports.raw_read)()
  if raw_read.present() {
    if raw_read.pending() {
      self.raw_retry_running = true
      raw_read.schedule_retry(() => {
        self.raw_retry_running = false
        // A wake failure does not settle or release this physical read.
        ignore(@node_journal.attempt(ports.notify))
      })
      return false
    }
    (ports.forget_raw_read)()
  }
  let gate = (ports.gate)()
  if gate.present() && !(self.gate is Released) {
    let retry = self.gate is Retrying
    self.gate = Retrying
    let reply = if retry {
      retry_node_model_gate_close(gate)
    } else {
      close_node_model_gate(gate)
    }
    if !reply.is_false() && gate.cleanup_pending().is_false() {
      self.gate = Released
    }
  }
  if (gate.present() && !(self.gate is Released)) || (ports.operation_pending)() {
    return false
  }
  if (ports.has_saved_cut)() {
    // A child close does not retire unresolved cut users.
    if (ports.has_invalidation)() ||
      (ports.has_cut_match)() ||
      (ports.has_cut_document)() {
      return false
    }
    (ports.retire_saved_cut)()
  }
  (ports.release_originals)()
  true
}

///|
#export_name("clientNodeModelContinuationCleanupPending")
pub fn NodeModelContinuationCleanup::model_continuation_cleanup_pending(
  self : Self,
  ports : NodeModelContinuationCleanupPorts,
) -> Bool {
  (ports.owner_available)() ||
  (ports.gate_opening)() ||
  ((ports.gate)().present() && !(self.gate is Released)) ||
  (ports.token_available)()
}
