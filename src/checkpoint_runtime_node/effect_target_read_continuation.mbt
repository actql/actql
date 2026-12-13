///|
priv enum TargetReadGate {
  Unopened
  Open(TargetReadHostValue)
  Closing(TargetReadHostValue)
  Released
}

///|
priv struct TargetReadSlot {
  target : TargetReadHostValue
  mut gate : TargetReadGate
  mut recorded : Bool
  mut checkpoint_cid : String?
  mut basis : TargetReadHostValue
}

///|
priv struct TargetReadContinuation {
  options : TargetReadHostValue
  ports : TargetReadHostPorts
  run_definition_cid : String
  unit_id : String
  principal_id : String
  inventory_cid : String
  targets : TargetReadHostValue
  submission : TargetReadHostValue
  slots : Array[TargetReadSlot]
  saved_resume : TargetReadHostValue
  mut resume_index : Int32?
  mut admission : TargetReadHostValue
  allow_defer : Bool
  mut pending_target : Int32?
  mut live : Bool
  mut ready : Bool
  mut entered : Bool
}

///|
fn TargetReadHostPorts::refuse(
  self : Self,
  code : String,
) -> TargetReadHostFailure {
  TargetReadFailed((self.refusal)(code))
}

///|
fn TargetReadContinuation::gate(
  self : Self,
  slot : TargetReadSlot,
) -> TargetReadHostValue raise TargetReadHostFailure {
  match slot.gate {
    Open(gate) | Closing(gate) => gate
    Unopened | Released =>
      raise self.ports.refuse("EffectTargetReadOwnerClosed")
  }
}

///|
fn TargetReadContinuation::cleanup_pending(self : Self) -> Bool {
  self.slots.any(slot => slot.gate is Open(_) || slot.gate is Closing(_))
}

///|
fn TargetReadContinuation::close(
  self : Self,
) -> Bool raise TargetReadHostFailure {
  // Revoking use is synchronous. Each original gate keeps its own retirement
  // progress until its physical close or cleanup acknowledges completion.
  self.live = false
  let mut failure : TargetReadHostValue? = None
  for slot in self.slots {
    let (gate, attempted) = match slot.gate {
      Open(gate) => (gate, false)
      Closing(gate) => (gate, true)
      Unopened | Released => continue
    }
    try {
      let retry = attempted &&
        target_read_attempt(() => gate.field("cleanup").callable())
      slot.gate = Closing(gate)
      let operation = if retry { "cleanup" } else { "close" }
      let result = target_read_attempt(() => gate.invoke(operation, []))
      if !result.is_false() &&
        target_read_attempt(() => {
          !gate.field("cleanupPending").callable() ||
          gate.invoke("cleanupPending", []).is_false()
        }) {
        slot.gate = Released
      }
    } catch {
      TargetReadFailed(cause) =>
        if failure is None || (failure is Some(previous) && previous.nullish()) {
          failure = Some(cause)
        }
    }
  }
  if failure is Some(cause) && !cause.missing() {
    raise TargetReadFailed(cause)
  }
  !self.cleanup_pending()
}

///|
fn TargetReadContinuation::original_current(
  self : Self,
) -> Unit raise TargetReadHostFailure {
  let current = self.options.field("assertOriginalCurrent")
  if !current.nullish() {
    ignore(target_read_attempt(() => current.call([])))
  }
}

///|
fn TargetReadContinuation::current(
  self : Self,
) -> Unit raise TargetReadHostFailure {
  guard self.live else {
    raise self.ports.refuse("EffectTargetReadOwnerClosed")
  }
  target_read_attempt(() => {
    let signal = self.options.field("signal")
    if !signal.nullish() {
      ignore(signal.invoke("throwIfAborted", []))
    }
    let current = self.options.field("assertCurrent")
    if !current.missing() {
      ignore(current.call([]))
    }
  })
  if !self.options.field("assertOriginalCurrent").missing() {
    for slot in self.slots {
      guard slot.gate is Open(gate) else { continue }
      guard target_read_attempt(() => gate.field("assertCurrent").callable()) else {
        raise self.ports.refuse("EffectTargetReadOwnerClosed")
      }
      let result = target_read_attempt(() => gate.invoke("assertCurrent", []))
      if target_read_attempt(() => result.field("then").callable()) {
        target_read_ignore_async(result)
        raise self.ports.refuse("EffectTargetReadOwnerClosed")
      }
    }
  }
  if !self.saved_resume.nullish() {
    ignore(
      target_read_attempt(() => self.saved_resume.invoke("assertCurrent", [])),
    )
  }
}

///|
fn TargetReadContinuation::approval_current(
  self : Self,
  checkpoint_cid : String,
) -> Bool raise TargetReadHostFailure {
  let retained = self.options.field("retainedApprovals")
  let key = target_read_string(checkpoint_cid)
  if !retained.missing() {
    return target_read_attempt(() => retained.invoke("current", [key]).truthy())
  }
  target_read_attempt(() => {
    self.options
    .field("checkpoints")
    .field("journal")
    .invoke("committedApprovalAt", [key])
    .field("current")
    .is_true()
  }) catch {
    TargetReadFailed(cause) =>
      if cause.field("code").text() == "ResolutionNotCommitted" {
        raise self.ports.refuse("ResolutionNotCommitted")
      } else {
        raise TargetReadFailed(cause)
      }
  }
}

///|
fn TargetReadContinuation::scope_current(
  self : Self,
  slot : TargetReadSlot,
) -> Unit raise TargetReadHostFailure {
  self.current()
  if slot.checkpoint_cid is Some(cid) && !self.approval_current(cid) {
    raise self.ports.refuse("ApprovalExpired")
  }
}

///|
fn TargetReadContinuation::same(
  self : Self,
  left : TargetReadHostValue,
  right : TargetReadHostValue,
) -> Bool raise TargetReadHostFailure {
  target_read_attempt(() => {
    (self.ports.encode)(left) == (self.ports.encode)(right)
  })
}

///|
fn TargetReadContinuation::saved_index(
  self : Self,
  saved : TargetReadHostValue,
) -> Int32 raise TargetReadHostFailure {
  guard saved.field("version").text() == self.ports.continuationVersion &&
    saved.field("run_definition_cid").text() == self.run_definition_cid &&
    saved.field("unit_id").text() == self.unit_id &&
    saved.field("inventory_cid").text() == self.inventory_cid &&
    self.same(saved.field("targets"), self.targets) &&
    self.same(saved.field("submission"), self.submission) else {
    raise self.ports.refuse("EffectTargetBindingChanged")
  }
  let index = saved.field("pending_target").index()
  guard index >= 0 && index < self.slots.length() else {
    raise self.ports.refuse("EffectTargetBindingChanged")
  }
  index
}

///|
fn TargetReadContinuation::continuation(
  self : Self,
) -> String raise TargetReadHostFailure {
  let pending = match self.pending_target {
    Some(index) => target_read_int(index)
    None => target_read_undefined()
  }
  target_read_attempt(() => {
    (self.ports.encode)(
      target_read_continuation_value(
        self.ports.continuationVersion,
        self.run_definition_cid,
        self.unit_id,
        self.submission,
        self.inventory_cid,
        self.targets,
        pending,
      ),
    )
  })
}

///|
fn TargetReadContinuation::read_binding(
  self : Self,
) -> TargetReadHostValue raise TargetReadHostFailure {
  target_read_attempt(() => {
    target_read_parse(
      (self.ports.encode)(
        target_read_binding_value(
          self.submission,
          self.inventory_cid,
          self.targets,
        ),
      ),
    )
  })
}

///|
fn TargetReadContinuation::before_defer(
  self : Self,
  slot : TargetReadSlot,
) -> Unit raise TargetReadHostFailure {
  self.current()
  guard self.allow_defer else {
    raise self.ports.refuse("EffectTargetReadRepeatDeferralUnsupported")
  }
  self.pending_target = Some(slot.target.field("index").index())
}

///|
fn TargetReadContinuation::retain_approval(
  self : Self,
  record : TargetReadHostValue,
  inspected : Bool,
) -> Unit raise TargetReadHostFailure {
  let index = self.saved_index(record.field("continuation"))
  let slot = self.slots[index]
  let original_view = record.field("view")
  let view = if inspected {
    target_read_checkpoint_view(original_view)
  } else {
    original_view
  }
  guard view.field("scope_cid").text() ==
    self.gate(slot).field("scopeCid").text() &&
    view.field("unit_id").text() == self.unit_id &&
    !slot.recorded else {
    raise self.ports.refuse("EffectTargetBindingChanged")
  }
  slot.recorded = true
  if view.field("approved").truthy() {
    let cid = view.field("checkpoint_cid").text()
    guard self.approval_current(cid) else {
      raise self.ports.refuse("ApprovalExpired")
    }
    slot.checkpoint_cid = Some(cid)
  }
}

///|
priv struct TargetReadCleanup {
  owner : TargetReadContinuation
  failure : TargetReadHostValue
  earlier : TargetReadHostValue
  mut earlier_released : Bool
  errors : Array[TargetReadHostValue]
}

///|
fn TargetReadCleanup::pending(self : Self) -> Bool {
  self.owner.cleanup_pending() || !self.earlier_released
}

///|
fn TargetReadCleanup::status(self : Self) -> TargetReadHostValue {
  target_read_cleanup_status(
    self.pending(),
    FixedArray::makei(self.errors.length(), index => self.errors[index]),
  )
}

///|
async fn TargetReadCleanup::retry(self : Self) -> TargetReadHostValue {
  ignore(self.owner.close()) catch {
    TargetReadFailed(cause) => self.errors.push(cause)
  }
  if !self.earlier_released {
    let earlier = self.earlier
    try {
      let has_retry = target_read_attempt(() => {
        earlier.field("retry").callable() && earlier.field("status").callable()
      })
      if !has_retry {
        raise TargetReadFailed(target_read_missing_cleanup_error())
      }
      let released = target_read_attempt(() => {
        earlier.invoke("status", []).field("pending").is_false()
      })
      if !released {
        ignore(target_read_await(() => earlier.invoke("retry", [])))
      }
      self.earlier_released = target_read_attempt(() => {
        earlier.invoke("status", []).field("pending").is_false()
      })
    } catch {
      TargetReadFailed(cause) => self.errors.push(cause)
      other => raise other
    }
  }
  target_read_attempt(() => {
    target_read_update_pending(self.failure, self.pending())
  })
  self.status()
}

///|
fn TargetReadContinuation::construction_failed(
  self : Self,
  original : TargetReadHostValue,
) -> TargetReadHostFailure raise TargetReadHostFailure {
  let errors = []
  ignore(self.close()) catch {
    TargetReadFailed(cause) => errors.push(cause)
  }
  if !self.cleanup_pending() {
    return TargetReadFailed(original)
  }
  // Construction cannot return an owner now. Transfer the same unfinished
  // gates and any earlier cleanup obligation through the original failure.
  let earlier = original.field("cleanupHandle")
  let failure = target_read_attempt(() => target_read_cleanup_failure(original))
  if (self.ports.isRefusal)(original) {
    (self.ports.rememberRefusal)(failure)
  }
  let cleanup : TargetReadCleanup = {
    owner: self,
    failure,
    earlier,
    earlier_released: earlier.missing() &&
    !original.field("cleanupPending").is_true(),
    errors,
  }
  target_read_attempt(() => {
    target_read_attach_cleanup(failure, () => cleanup.status(), () => {
      target_read_async(() => cleanup.retry())
    })
  })
  TargetReadFailed(failure)
}

///|
fn target_read_delegates(decision : TargetReadHostValue) -> Bool {
  decision.field("action").text() == "unsupported" &&
  decision.field("basis").text() == "delegate" &&
  (match decision.field("reason").text() {
    "decision_function_not_configured" | "checkpoint_journal_not_configured" =>
      true
    _ => false
  })
}

///|
fn TargetReadContinuation::enter(
  self : Self,
) -> Unit raise TargetReadHostFailure {
  // Both computation and the physical grant enter this same saved admission.
  if !self.entered && !self.saved_resume.missing() {
    guard !self.admission.missing() else {
      raise self.ports.refuse("EffectTargetResumeAdmissionUnavailable")
    }
    ignore(target_read_attempt(() => self.admission.invoke("enter", [])))
    self.entered = true
  }
}

///|
fn TargetReadContinuation::require_ready(
  self : Self,
) -> Unit raise TargetReadHostFailure {
  self.current()
  guard self.ready else {
    raise self.ports.refuse("EffectTargetReadNotPrepared")
  }
}

///|
async fn TargetReadContinuation::prepare(self : Self) -> TargetReadHostValue {
  let signal = self.options.field("signal")
  for index, slot in self.slots {
    self.current()
    let gate = self.gate(slot)
    let decision = if self.resume_index is Some(resumed) && resumed == index {
      let checkpoint = self.saved_resume
        .field("view")
        .field("checkpointCid")
        .text()
      let claim = self.saved_resume.field("claim")
      let decision = target_read_await(() => {
        gate.invoke("resume", [
          target_read_resume_option(signal, checkpoint, claim),
        ])
      })
      if decision.field("action").text() == "dispatch" {
        slot.checkpoint_cid = Some(checkpoint)
        self.admission = decision.field("admission")
      }
      decision
    } else if slot.checkpoint_cid is Some(_) {
      self.scope_current(slot)
      let decision = target_read_await(() => {
        gate.invoke("current", [target_read_signal_option(signal)])
      })
      if target_read_delegates(decision) {
        target_read_dispatch()
      } else {
        decision
      }
    } else {
      target_read_await(() => {
        gate.invoke("authorize", [target_read_signal_option(signal)])
      })
    }
    if decision.field("action").text() == "waiting" {
      guard self.allow_defer else {
        raise self.ports.refuse("EffectTargetReadRepeatDeferralUnsupported")
      }
      return target_read_waiting(decision.field("checkpoint"))
    }
    self.current()
    let error = decision.field("error")
    if (self.ports.isRefusal)(error) {
      raise TargetReadFailed(error)
    }
    guard decision.field("action").text() == "dispatch" else {
      raise TargetReadFailed((self.ports.denied)(decision))
    }
    slot.basis = decision.field("basis")
  }
  self.ready = true
  target_read_ready()
}

///|
async fn TargetReadContinuation::authorize(
  self : Self,
  tuple : TargetReadHostValue,
  options : TargetReadHostValue,
) -> TargetReadHostValue {
  self.require_ready()
  let mut matching = None
  for slot in self.slots {
    if self.same(slot.target.field("readTuple"), tuple) {
      matching = Some(slot)
      break
    }
  }
  guard matching is Some(slot) else {
    raise self.ports.refuse("EffectTargetBindingChanged")
  }
  self.scope_current(slot)
  let gate = self.gate(slot)
  let requested_signal = options.field("signal")
  let signal = if requested_signal.nullish() {
    self.options.field("signal")
  } else {
    requested_signal
  }
  let decision = target_read_await(() => {
    gate.invoke("current", [target_read_signal_option(signal)])
  })
  self.scope_current(slot)
  // The current authority can still refuse. Only a delegated read of this
  // exact target can consume its retained approval.
  let delegated = target_read_delegates(decision)
  if decision.field("action").text() != "dispatch" &&
    !(delegated &&
    (slot.checkpoint_cid is Some(_) || slot.basis.text() == "host_permit")) {
    return decision
  }
  let (checkpoint, basis) = match slot.checkpoint_cid {
    Some(cid) =>
      (target_read_string(cid), target_read_string("resumed_approval"))
    None =>
      (
        target_read_undefined(),
        if slot.basis.nullish() {
          decision.field("basis")
        } else {
          slot.basis
        },
      )
  }
  target_read_attempt(() => {
    let dispatch = target_read_approved_decision(
      decision,
      basis,
      tuple,
      self.principal_id,
      gate.field("scopeCid").text(),
    )
    let facts = target_read_approval_facts(
      self.principal_id,
      self.run_definition_cid,
      gate,
      self.inventory_cid,
      checkpoint,
      slot.target,
      () => target_read_sync(() => self.scope_current(slot)),
      () => {
        target_read_sync(() => {
          self.scope_current(slot)
          self.enter()
        })
      },
    )
    (self.ports.recordApproval)(dispatch, facts)
  })
}

///|
async fn open_target_read_continuation(
  options : TargetReadHostValue,
  ports : TargetReadHostPorts,
) -> TargetReadHostValue {
  let checkpoints = options.field("checkpoints")
  let first = options.field("firstTargetAuthorization")
  let open_target = if first.nullish() {
    checkpoints.field("effectTargetAuthorization")
  } else {
    first
  }
  let saved_resume = options.field("resume")
  guard !open_target.missing() &&
    (saved_resume.missing() || !checkpoints.missing()) else {
    raise ports.refuse("EffectTargetCheckpointUnavailable")
  }
  let submission = target_read_attempt(() => {
    target_read_parse((ports.encode)(options.field("submission")))
  })
  let bound = target_read_attempt(() => {
    (ports.bindInventory)(options.field("inventory"))
  })
  let targets = bound.field("targets")
  let slots = []
  for target in targets.values() {
    slots.push({
      target,
      gate: Unopened,
      recorded: false,
      checkpoint_cid: None,
      basis: target_read_undefined(),
    })
  }
  let allow_defer = options.field("allowDefer")
  let owner : TargetReadContinuation = {
    options,
    ports,
    run_definition_cid: options.field("runDefinitionCid").text(),
    unit_id: options.field("unitId").text(),
    principal_id: options.field("principalId").text(),
    inventory_cid: bound.field("inventoryCid").text(),
    targets,
    submission,
    slots,
    saved_resume,
    resume_index: None,
    admission: target_read_undefined(),
    allow_defer: allow_defer.missing() || allow_defer.truthy(),
    pending_target: None,
    live: true,
    ready: false,
    entered: false,
  }
  owner.original_current()
  let retained = options.field("retainedApprovals")
  let inspected = retained.missing() && first.missing()
  let run_id = options.field("runId")
  let records = if !retained.missing() {
    let indices = FixedArray::makei(slots.length(), index => {
      slots[index].target.field("index").index()
    })
    target_read_await(() => {
      retained.invoke("records", [run_id, target_read_indices(indices)])
    }).values()
  } else if inspected {
    target_read_await(() => {
      checkpoints.invoke("inspectEffectTargetApprovals", [
        run_id,
        options.field("runDefinitionCid"),
      ])
    }).values()
  } else {
    []
  }
  owner.original_current()
  let journal = if saved_resume.missing() {
    options.field("journalPort")
  } else {
    owner.resume_index = Some(
      owner.saved_index(saved_resume.field("continuation")),
    )
    target_read_attempt(() => {
      (ports.resumeJournal)(checkpoints, saved_resume.field("claim"))
    })
  }
  try {
    for slot in slots {
      owner.original_current()
      let gate = target_read_await(() => {
        open_target.call([
          target_read_opening(
            options,
            owner.inventory_cid,
            slot.target,
            () => target_read_sync(() => owner.continuation()),
            () => target_read_sync(() => owner.before_defer(slot)),
            journal,
          ),
        ])
      })
      slot.gate = Open(gate)
      owner.original_current()
    }
    for record in records {
      owner.retain_approval(record, inspected)
    }
  } catch {
    TargetReadFailed(cause) => raise owner.construction_failed(cause)
    other => raise other
  }
  target_read_owner_value(
    owner.inventory_cid,
    () => target_read_sync(() => owner.read_binding()),
    () => {
      target_read_sync(() => {
        owner.require_ready()
        owner.enter()
      })
    },
    () => target_read_async(() => owner.prepare()),
    (tuple, options) => target_read_async(() => owner.authorize(tuple, options)),
    () => target_read_sync(() => owner.close()),
    () => owner.cleanup_pending(),
  )
}

///|
#export_name("openEffectTargetReadContinuation")
pub fn open_effect_target_read_continuation(
  options : TargetReadHostValue,
  ports : TargetReadHostPorts,
) -> @js_async.Promise[TargetReadHostValue] {
  target_read_async(() => open_target_read_continuation(options, ports))
}
