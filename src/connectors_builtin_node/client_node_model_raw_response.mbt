///|
#external
priv type NodeModelRawValue

///|
extern "js" fn node_model_raw_absent() -> NodeModelRawValue = "() => undefined"

///|
extern "js" fn NodeModelRawValue::missing(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn NodeModelRawValue::nullish(self : Self) -> Bool = "value => value == null"

///|
extern "js" fn NodeModelRawValue::same(self : Self, other : Self) -> Bool = "(left, right) => left === right"

///|
extern "js" fn node_model_raw_save(
  persist : () -> @js_async.Promise[NodeModelRawValue],
  accept : (NodeModelRawValue) -> Unit,
  refuse : (NodeModelRawValue) -> Unit,
  settled : () -> Unit,
) -> Unit =
  #|(persist, accept, refuse, settled) => { void Promise.resolve().then(persist).then(accept).catch(refuse).finally(settled); }

///|
extern "js" fn node_model_raw_reconcile(
  persist : () -> @js_async.Promise[NodeModelRawValue],
  accept : (NodeModelRawValue) -> Unit,
  settled : () -> Unit,
) -> @js_async.Promise[NodeModelRawValue] =
  #|(persist, accept, settled) => Promise.resolve().then(persist).then(saved => { accept(saved); return saved; }).finally(settled)

///|
extern "js" fn node_model_raw_refused(
  code : String,
  type_error : Bool,
) -> @js_async.Promise[NodeModelRawValue] =
  #|(code, typeError) => Promise.reject(typeError ? new TypeError(code) : new Error(code))

///|
extern "js" fn node_model_raw_usage_refused(
  type_error : Bool,
) -> NodeModelRawValue =
  #|typeError => { throw typeError ? new TypeError("OriginalRawUsageUnavailable") : new Error("OriginalRawUsageUnavailable"); }

///|
priv enum NodeModelRawSave {
  Unobserved
  Saving
  Settled
}

///|
/// Own the one save and the one explicit reconciliation of a received body.
/// The original Model Call still owns the only permission to start transport.
priv struct NodeModelRawResponse {
  sdk : Bool
  structured : Bool
  mut call : NodeModelRawValue
  mut save : NodeModelRawSave
  mut response : NodeModelRawValue
  mut failed : Bool
  mut failure : NodeModelRawValue
  mut reconciliation : @js_async.Promise[NodeModelRawValue]?
  mut reconciliation_pending : Bool
  mut reconciled : NodeModelRawValue
  mut closed : Bool
}

///|
extern "js" fn node_model_raw_saved_field(
  saved : NodeModelRawValue,
) -> NodeModelRawValue =
  #|saved => saved?.response

///|
extern "js" fn node_model_raw_invalid_saved(
  code : String,
  type_error : Bool,
) -> NodeModelRawValue =
  #|(code, typeError) => { throw typeError ? new TypeError(code) : new Error(code); }

///|
fn NodeModelRawResponse::saved_response(
  self : Self,
  saved : NodeModelRawValue,
) -> NodeModelRawValue {
  let response = node_model_raw_saved_field(saved)
  if response.missing() {
    if self.sdk {
      node_model_raw_invalid_saved("MissingSavedRawChat", true)
    } else {
      node_model_raw_invalid_saved("MissingSavedHTTPChatRaw", false)
    }
  } else {
    response
  }
}

///|
fn bind_node_model_raw_call(
  owner : NodeModelRawResponse,
  call : NodeModelRawValue,
) -> Unit {
  if !owner.closed && owner.call.missing() {
    owner.call = call
  }
}

///|
fn save_node_model_raw_response(
  owner : NodeModelRawResponse,
  available : Bool,
  persist : () -> @js_async.Promise[NodeModelRawValue],
  confirm : (NodeModelRawValue) -> Unit,
  release : () -> Unit,
) -> Unit {
  if owner.closed || !available || !(owner.save is Unobserved) {
    return
  }
  owner.save = Saving
  node_model_raw_save(
    persist,
    saved => {
      if owner.structured {
        confirm(saved)
        owner.response = saved
      } else {
        owner.response = owner.saved_response(saved)
      }
    },
    failure => fail_node_model_raw_response(owner, failure, false),
    () => {
      owner.save = Settled
      release()
    },
  )
}

///|
fn fail_node_model_raw_response(
  owner : NodeModelRawResponse,
  failure : NodeModelRawValue,
  preserve : Bool,
) -> Unit {
  // A JavaScript rejection may carry no reason.
  owner.failed = true
  if !preserve || owner.failure.nullish() {
    owner.failure = failure
  }
}

///|
fn node_model_raw_busy(owner : NodeModelRawResponse) -> Bool {
  owner.save is Saving || owner.reconciliation_pending
}

///|
fn reconcile_node_model_raw_response(
  owner : NodeModelRawResponse,
  original : NodeModelRawValue,
  read_raw : () -> NodeModelRawValue,
  persist : (NodeModelRawValue) -> @js_async.Promise[NodeModelRawValue],
  release : () -> Unit,
) -> @js_async.Promise[NodeModelRawValue] {
  let raw = if owner.sdk { node_model_raw_absent() } else { read_raw() }
  if owner.closed ||
    owner.call.missing() ||
    !original.same(owner.call) ||
    !(owner.save is Settled) ||
    !owner.failed ||
    (!owner.sdk && raw.missing()) {
    return if owner.sdk {
      node_model_raw_refused("OriginalRawReconciliationUnavailable", true)
    } else {
      node_model_raw_refused("HTTPChatRawReconciliationUnavailable", false)
    }
  }
  if owner.reconciliation is Some(reconciliation) {
    return reconciliation
  }
  let raw = if owner.sdk { read_raw() } else { raw }
  if raw.missing() {
    return node_model_raw_refused("MissingOriginalRawObservation", true)
  }
  owner.reconciliation_pending = true
  let reconciliation = node_model_raw_reconcile(
    () => persist(raw),
    saved => {
      if !owner.structured {
        owner.reconciled = owner.saved_response(saved)
      }
    },
    () => {
      owner.reconciliation_pending = false
      release()
    },
  )
  owner.reconciliation = Some(reconciliation)
  reconciliation
}

///|
fn read_node_model_reconciled_raw_usage(
  owner : NodeModelRawResponse,
  original : NodeModelRawValue,
  quantum : Double,
  read : (NodeModelRawValue) -> NodeModelRawValue,
) -> NodeModelRawValue {
  if owner.closed ||
    !original.same(owner.call) ||
    owner.reconciled.missing() ||
    !node_model_raw_valid_quantum(quantum) {
    return node_model_raw_usage_refused(owner.sdk)
  }
  read(owner.reconciled)
}

///|
fn retire_node_model_raw_response(owner : NodeModelRawResponse) -> Unit {
  if node_model_raw_busy(owner) {
    return
  }
  let absent = node_model_raw_absent()
  owner.call = absent
  owner.response = absent
  owner.reconciled = absent
  owner.reconciliation = None
  owner.closed = true
}

///|
extern "js" fn node_model_raw_valid_quantum(quantum : Double) -> Bool =
  #|value => Number.isInteger(value) && value >= 1 && value <= 2147483647

///|
#external
pub type NodeModelRawResponsePort

///|
extern "js" fn node_model_raw_response_port(
  bind_call : (NodeModelRawValue) -> Unit,
  save : (
    Bool,
    () -> @js_async.Promise[NodeModelRawValue],
    (NodeModelRawValue) -> Unit,
  ) -> Unit,
  response : () -> NodeModelRawValue,
  failed : () -> Bool,
  failure : () -> NodeModelRawValue,
  fail : (NodeModelRawValue, Bool) -> Unit,
  save_started : () -> Bool,
  busy : () -> Bool,
  reconcile : (
    NodeModelRawValue,
    () -> NodeModelRawValue,
    (NodeModelRawValue) -> @js_async.Promise[NodeModelRawValue],
  ) -> @js_async.Promise[NodeModelRawValue],
  read_reconciled_usage : (
    NodeModelRawValue,
    Double,
    (NodeModelRawValue) -> NodeModelRawValue,
  ) -> NodeModelRawValue,
  retire : () -> Unit,
) -> NodeModelRawResponsePort =
  #|(bindCall, save, response, failed, failure, fail, saveStarted, busy, reconcile, readReconciledUsage, retire) =>
  #|  Object.freeze({bindCall, save, response, failed, failure, fail, saveStarted, busy, reconcile, readReconciledUsage, retire})

///|
#export_name("clientProgramOwnNodeModelRawResponse")
pub fn client_program_own_node_model_raw_response(
  sdk : Bool,
  structured : Bool,
  release : () -> Unit,
) -> NodeModelRawResponsePort {
  let absent = node_model_raw_absent()
  let owner : NodeModelRawResponse = {
    sdk,
    structured,
    call: absent,
    save: Unobserved,
    response: absent,
    failed: false,
    failure: absent,
    reconciliation: None,
    reconciliation_pending: false,
    reconciled: absent,
    closed: false,
  }
  node_model_raw_response_port(
    call => bind_node_model_raw_call(owner, call),
    (available, persist, confirm) => {
      save_node_model_raw_response(owner, available, persist, confirm, release)
    },
    () => owner.response,
    () => owner.failed,
    () => owner.failure,
    (failure, preserve) => {
      fail_node_model_raw_response(owner, failure, preserve)
    },
    () => !(owner.save is Unobserved),
    () => node_model_raw_busy(owner),
    (original, read_raw, persist) => {
      reconcile_node_model_raw_response(
        owner, original, read_raw, persist, release,
      )
    },
    (original, quantum, read) => {
      read_node_model_reconciled_raw_usage(owner, original, quantum, read)
    },
    () => retire_node_model_raw_response(owner),
  )
}
