///|
let source_continuation_version = "actql-acquired-effect-continuation/0.1"

///|
let bound_source_continuation_version = "actql-acquired-effect-bound-continuation/0.1"

///|
let source_capture_version = "actql-host-source-capture/0.1"

///|
let source_original_input_version = "actql-host-source-original-input/0.1"

///|
let source_capture_limit = 2_000_000

///|
priv struct SourceReadSlot {
  base : TargetReadHostValue
  occurrence : TargetReadHostValue
  mut scope : TargetReadHostValue
  mut source : TargetReadHostValue
  mut adapter : TargetReadHostValue
  mut prepared : TargetReadHostValue
  gate : @checkpoint.EffectReadGate[TargetReadHostValue]
  mut checkpoint : TargetReadHostValue
  mut earlier : TargetReadHostValue
  mut decision : TargetReadHostValue
  mut entry : TargetReadHostValue
  mut captured : TargetReadHostValue
  mut evidence : TargetReadHostValue
  mut started : TargetReadHostValue
  mut completed : TargetReadHostValue
  mut capture_cid : TargetReadHostValue
  mut record : TargetReadHostValue
}

///|
priv struct RestoredSourceRead {
  handle : TargetReadHostValue
  mut released : Bool
}

///|
priv struct SourceReadContinuation {
  options : TargetReadHostValue
  ports : SourceReadHostPorts
  captures : TargetReadHostValue
  moon : TargetReadHostValue
  acquired : TargetReadHostValue
  checkpoints : TargetReadHostValue
  authorize_source : TargetReadHostValue
  retained_approval : TargetReadHostValue
  run_id : String
  definition : String
  unit_id : String
  principal : TargetReadHostValue
  original : TargetReadHostValue
  resumption : TargetReadHostValue
  restore : TargetReadHostValue
  journal : TargetReadHostValue
  slots : Array[SourceReadSlot]
  tasks : Map[String, SourceReadSlot]
  restorations : Array[RestoredSourceRead]
  lifetime : @checkpoint.EffectReadLifetime
  mut pending_task : TargetReadHostValue
  mut version : String
  mut started : TargetReadHostValue
  mut completed : TargetReadHostValue
}

///|
fn SourceReadHostPorts::refuse(
  self : Self,
  code : String,
) -> TargetReadHostFailure {
  TargetReadFailed((self.refusal)(code))
}

///|
fn SourceReadContinuation::same(
  self : Self,
  left : TargetReadHostValue,
  right : TargetReadHostValue,
) -> Bool raise TargetReadHostFailure {
  target_read_attempt(() => {
    (self.ports.encode)(left) == (self.ports.encode)(right)
  })
}

///|
fn SourceReadContinuation::optional_match(
  self : Self,
  left : TargetReadHostValue,
  right : TargetReadHostValue,
) -> Bool raise TargetReadHostFailure {
  if left.missing() || right.missing() {
    left.identical(right)
  } else {
    self.same(left, right)
  }
}

///|
fn SourceReadContinuation::call_moon(
  self : Self,
  operation : String,
  args : FixedArray[TargetReadHostValue],
) -> TargetReadHostValue raise TargetReadHostFailure {
  target_read_attempt(() => self.moon.invoke(operation, args))
}

///|
fn SourceReadContinuation::checked(
  self : Self,
  operation : String,
  args : FixedArray[TargetReadHostValue],
) -> TargetReadHostValue raise TargetReadHostFailure {
  target_read_attempt(() => {
    (self.ports.checked)(self.moon.invoke(operation, args))
  })
}

///|
fn SourceReadContinuation::original_current(
  self : Self,
) -> Unit raise TargetReadHostFailure {
  let signal = self.options.field("signal")
  if !signal.nullish() {
    ignore(target_read_attempt(() => signal.invoke("throwIfAborted", [])))
  }
  let current = self.options.field("currentRun")
  guard self.lifetime.is_live() &&
    (current.missing() || target_read_attempt(() => current.call([]).truthy())) else {
    raise self.ports.refuse("ClientRunCancellationRequested")
  }
  let original = self.options.field("assertUpdateSelectionCurrent")
  if original.missing() {
    return
  }
  guard original.callable() else {
    raise TargetReadFailed((self.ports.selection_changed)())
  }
  let result = target_read_attempt(() => original.call([]))
  if target_read_attempt(() => result.field("then").callable()) {
    target_read_ignore_async(result)
    raise TargetReadFailed((self.ports.selection_changed)())
  }
}

///|
fn SourceReadContinuation::current(
  self : Self,
) -> Unit raise TargetReadHostFailure {
  self.original_current()
  if !self.resumption.nullish() {
    ignore(
      target_read_attempt(() => self.resumption.invoke("assertCurrent", [])),
    )
  }
  let current = self.options.field("assertContinuationCurrent")
  if !current.nullish() {
    ignore(target_read_attempt(() => current.call([])))
  }
}

///|
fn SourceReadSlot::scope_cid(self : Self) -> TargetReadHostValue {
  match self.gate.original() {
    Some(gate) => gate.field("scopeCid")
    None => target_read_undefined()
  }
}

///|
fn SourceReadContinuation::approval_current(
  self : Self,
  checkpoint : TargetReadHostValue,
  scope : TargetReadHostValue,
) -> Bool raise TargetReadHostFailure {
  if checkpoint.missing() {
    return true
  }
  if !self.retained_approval.missing() {
    return !scope.missing() &&
      target_read_attempt(() => {
        self.retained_approval.call([checkpoint, scope]).truthy()
      })
  }
  target_read_attempt(() => {
    self.checkpoints
    .field("journal")
    .invoke("committedApprovalAt", [checkpoint])
    .field("current")
    .is_true()
  }) catch {
    TargetReadFailed(_) => false
  }
}

///|
fn SourceReadContinuation::all_approvals_current(
  self : Self,
  slot : SourceReadSlot,
) -> Bool raise TargetReadHostFailure {
  if !self.approval_current(slot.checkpoint, slot.scope_cid()) {
    return false
  }
  if !slot.earlier.nullish() {
    for checkpoint in slot.earlier.values() {
      let mut scope = target_read_undefined()
      if !self.retained_approval.missing() {
        for prior in self.slots {
          if prior.checkpoint.identical(checkpoint) {
            scope = prior.scope_cid()
            break
          }
        }
      }
      if !self.approval_current(checkpoint, scope) {
        return false
      }
    }
  }
  true
}

///|
fn SourceReadContinuation::source_original_current(
  self : Self,
  slot : SourceReadSlot,
) -> Unit raise TargetReadHostFailure {
  self.original_current()
  if !self.options.field("assertUpdateSelectionCurrent").missing() ||
    !self.retained_approval.missing() {
    if slot.gate.original() is Some(gate) {
      guard gate.field("assertCurrent").callable() else {
        raise self.ports.refuse("SourceCurrentAuthorityUnavailable")
      }
      ignore(target_read_attempt(() => gate.invoke("assertCurrent", [])))
    }
  }
  guard self.all_approvals_current(slot) else {
    raise self.ports.refuse("ApprovalExpired")
  }
  self.original_current()
}

///|
fn SourceReadContinuation::source_current(
  self : Self,
  slot : SourceReadSlot,
) -> Unit raise TargetReadHostFailure {
  self.current()
  self.source_original_current(slot)
  self.current()
}

///|
fn SourceReadContinuation::find(
  self : Self,
  occurrence : TargetReadHostValue,
) -> SourceReadSlot? {
  self.tasks.get(source_read_task_key(occurrence.field("task")))
}

///|
fn SourceReadContinuation::source_state(
  self : Self,
  source : TargetReadHostValue,
) -> SourceReadSlot raise TargetReadHostFailure {
  let occurrence = source.field("occurrence")
  let prepared = source.field("preparedSource")
  guard self.find(occurrence) is Some(slot) &&
    slot.source.identical(source) &&
    slot.adapter.identical(source.field("adapter")) &&
    slot.prepared.identical(prepared) &&
    self.same(slot.occurrence, occurrence) &&
    self.same(slot.occurrence, prepared.field("occurrence")) else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  slot
}

///|
fn source_read_nullable(value : TargetReadHostValue) -> TargetReadHostValue {
  if value.nullish() {
    source_read_null()
  } else {
    value
  }
}

///|
fn SourceReadContinuation::encode(
  self : Self,
  value : TargetReadHostValue,
) -> String raise TargetReadHostFailure {
  target_read_attempt(() => (self.ports.encode)(value))
}

///|
fn SourceReadContinuation::snapshot(
  self : Self,
  value : TargetReadHostValue,
) -> TargetReadHostValue raise TargetReadHostFailure {
  let wire = self.encode(value)
  target_read_attempt(() => target_read_parse(wire))
}

///|
fn SourceReadContinuation::continuation_wire(
  self : Self,
) -> String raise TargetReadHostFailure {
  self.current()
  let sources = FixedArray::makei(self.slots.length(), index => {
    let slot = self.slots[index]
    let entry = source_read_object([("scope", slot.scope)])
    if !slot.capture_cid.missing() {
      source_read_field(entry, "capture_cid", slot.capture_cid)
    }
    entry
  })
  self.encode(
    source_read_object([
      ("version", target_read_string(self.version)),
      ("run_definition_cid", target_read_string(self.definition)),
      ("unit_id", target_read_string(self.unit_id)),
      ("submission", self.options.field("submission")),
      ("pending_task", source_read_nullable(self.pending_task)),
      ("capture_started_at", source_read_nullable(self.started)),
      ("capture_completed_at", source_read_nullable(self.completed)),
      ("sources", source_read_values(sources)),
    ]),
  )
}

///|
fn SourceReadContinuation::binding(
  self : Self,
  scope : TargetReadHostValue,
  acquisition : TargetReadHostValue,
  evidence : TargetReadHostValue,
) -> String raise TargetReadHostFailure {
  self.encode(
    source_read_object([
      ("version", target_read_string(source_capture_version)),
      ("run_definition_cid", target_read_string(self.definition)),
      ("scope", scope),
      ("acquisition", source_read_nullable(acquisition)),
      ("source_evidence_wire", evidence),
    ]),
  )
}

///|
async fn SourceReadContinuation::persist(
  self : Self,
  slot : SourceReadSlot,
) -> Unit {
  self.source_current(slot)
  let acquisition = slot.captured.field("acquisition")
  guard slot.evidence.string() && slot.evidence.length() != 0 else {
    raise self.ports.refuse("SourceCaptureObservationUnavailable")
  }
  let binding = self.binding(slot.scope, acquisition, slot.evidence)
  let kind = slot.captured.field("inputKind")
  let whole = kind.text() == "whole-input"
  guard kind.missing() || whole else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  let requirement = slot.captured.field("requirement")
  let exported = if whole {
    let retained = target_read_attempt(() => {
      slot.adapter.invoke("retainedCapture", [slot.prepared])
    })
    guard retained.field("wholeInput").is_true() else {
      raise self.ports.refuse("HeldAcquisitionChanged")
    }
    self.checked("clientProgramExportWholeSourceCapture", [
      target_read_attempt(() => {
        slot.captured.field("capture").invoke("source", [])
      }),
      retained.field("capacity"),
      target_read_string(binding),
    ])
  } else {
    self.checked("clientProgramExportSourceCapture", [
      target_read_attempt(() => {
        slot.captured.field("capture").invoke("source", [])
      }),
      requirement,
      target_read_string(binding),
    ])
  }
  let record = source_read_object([
    ("version", target_read_string(source_capture_version)),
    ("run_definition_cid", target_read_string(self.definition)),
    ("scope", slot.scope),
    ("acquisition", source_read_nullable(acquisition)),
    ("binding", target_read_string(binding)),
    ("source_evidence_wire", slot.evidence),
    ("capture_started_at", slot.started),
    ("capture_completed_at", slot.completed),
  ])
  if whole {
    let fields = exported
    source_read_field(record, "input_kind", target_read_string("whole-input"))
    source_read_field(record, "source_identity", fields.field("_0"))
    source_read_field(record, "schema_cid", fields.field("_1"))
    source_read_field(record, "rows_cid", fields.field("_2"))
    source_read_field(record, "rows", fields.field("_3"))
  } else {
    source_read_field(
      record,
      "requirement_cid",
      self.call_moon("clientProgramSourceCaptureExportRequirement", [exported]),
    )
    source_read_field(
      record,
      "descriptor",
      self.call_moon("clientProgramSourceCaptureExportDescriptor", [exported]),
    )
    source_read_field(
      record,
      "rows",
      self.call_moon("clientProgramSourceCaptureExportRows", [exported]),
    )
    let capture = slot.captured.field("capture")
    let original = if capture.field("originalRead").nullish() {
      target_read_undefined()
    } else {
      target_read_attempt(() => capture.invoke("originalRead", []))
    }
    if !original.missing() {
      let fields = self.checked("clientProgramExportQuerySourceOriginalRead", [
        original, requirement,
      ])
      source_read_field(
        record,
        "original_input",
        source_read_object([
          ("version", target_read_string(source_original_input_version)),
          ("schema_cid", fields.field("_0")),
          ("rows_cid", fields.field("_1")),
          ("rows", fields.field("_2")),
        ]),
      )
    }
  }
  if !slot.checkpoint.missing() {
    source_read_field(record, "checkpoint_cid", slot.checkpoint)
  }
  if !slot.earlier.missing() {
    source_read_field(record, "earlier_checkpoint_cids", slot.earlier)
  }
  let wire = self.encode(record)
  guard source_read_byte_count(wire) <= source_capture_limit else {
    raise self.ports.refuse("SourceCaptureRetentionLimitExceeded")
  }
  slot.capture_cid = target_read_await(() => {
    self.captures.invoke("retainComputationSource", [
      target_read_string(self.run_id),
      target_read_string(self.definition),
      target_read_string(wire),
    ])
  })
  self.source_current(slot)
  slot.record = record
}

///|
async fn SourceReadContinuation::ensure_gate(
  self : Self,
  slot : SourceReadSlot,
) -> TargetReadHostValue {
  self.current()
  if slot.gate.original() is Some(gate) {
    return gate
  }
  guard !self.authorize_source.missing() else {
    raise self.ports.refuse("SourceCurrentAuthorityUnavailable")
  }
  let task = slot.scope.field("task")
  let unit_id = self.unit_id + "-source-" + task.text()
  let gate = target_read_await(() => {
    self.authorize_source.call([
      source_read_gate_input(
        self.run_id,
        self.definition,
        unit_id,
        slot.scope,
        self.options.field("declaredResults"),
        () => {
          target_read_async(() => {
            self.source_current(slot)
            self.pending_task = task
            for prior in self.slots {
              if !prior.captured.missing() && prior.capture_cid.missing() {
                self.persist(prior)
                self.current()
              }
            }
            target_read_undefined()
          })
        },
        () => {
          target_read_async(() => target_read_string(self.continuation_wire()))
        },
        self.journal,
      ),
    ])
  })
  slot.gate.install(gate)
  gate
}

///|
async fn SourceReadContinuation::authorize_access(
  self : Self,
  slot : SourceReadSlot,
  boundary : TargetReadHostValue,
  scope : TargetReadHostValue,
  options : TargetReadHostValue,
) -> TargetReadHostValue {
  let acquisition = boundary.text() == "acquisition"
  let assert_current = () => {
    if acquisition {
      self.source_current(slot)
    } else {
      self.source_original_current(slot)
    }
  }
  assert_current()
  let decision = target_read_await(() => {
    slot.base
    .field("authorization")
    .invoke("authorize", [boundary, scope, options])
  })
  assert_current()
  let action = decision.field("action").text()
  if action == "dispatch" ||
    action == "deny" ||
    !acquisition ||
    slot.decision.field("action").text() != "dispatch" ||
    !self.lifetime.is_live() ||
    !self.same(scope, slot.scope.field("readTuple")) ||
    !self.approval_current(slot.checkpoint, slot.scope_cid()) {
    return decision
  }
  let occurrence = source_read_object([
    ("stage", slot.scope.field("stage")),
    ("input", slot.scope.field("input")),
    ("task", slot.scope.field("task")),
  ])
  let facts = source_read_object([
    ("checkpointCid", slot.checkpoint),
    ("readTuple", slot.scope.field("readTuple")),
    ("checkedSource", slot.scope.field("checkedSource")),
    ("physicalBinding", slot.scope.field("physicalBinding")),
    ("occurrence", occurrence),
    ("principalId", self.principal),
    ("enter", slot.entry),
    (
      "assertCurrent",
      source_read_enters(() => target_read_sync(() => self.source_current(slot))),
    ),
  ])
  target_read_attempt(() => {
    (self.ports.record_approval)(
      source_read_approved_decision(slot.decision, boundary, scope),
      facts,
    )
  })
}

///|
fn SourceReadContinuation::access_for(
  self : Self,
  base : TargetReadHostValue,
  occurrence : TargetReadHostValue,
) -> TargetReadHostValue raise TargetReadHostFailure {
  self.current()
  let key = source_read_task_key(occurrence.field("task"))
  guard !self.tasks.contains(key) else {
    raise self.ports.refuse("DuplicateSourceContinuationOccurrence")
  }
  let missing = target_read_undefined()
  let slot : SourceReadSlot = {
    base,
    occurrence: self.snapshot(occurrence),
    scope: missing,
    source: missing,
    adapter: missing,
    prepared: missing,
    gate: @checkpoint.EffectReadGate::unopened(),
    checkpoint: missing,
    earlier: missing,
    decision: missing,
    entry: missing,
    captured: missing,
    evidence: missing,
    started: missing,
    completed: missing,
    capture_cid: missing,
    record: missing,
  }
  let access = source_read_access(
    base,
    () => target_read_sync(() => self.source_current(slot)),
    (boundary, scope, options) => {
      target_read_async(() => {
        self.authorize_access(slot, boundary, scope, options)
      })
    },
  )
  self.slots.push(slot)
  self.tasks.set(key, slot)
  access
}

///|
fn SourceReadContinuation::prepare_sources(
  self : Self,
  sources : TargetReadHostValue,
) -> Unit raise TargetReadHostFailure {
  guard sources.array() && sources.length() == self.slots.length() else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  let seen : Map[String, Bool] = Map([])
  let mut bound = false
  for source in sources.values() {
    let occurrence = source.field("occurrence")
    let key = source_read_task_key(occurrence.field("task"))
    let prepared = source.field("preparedSource")
    guard self.tasks.get(key) is Some(slot) &&
      !seen.contains(key) &&
      self.same(slot.occurrence, occurrence) &&
      self.same(slot.occurrence, prepared.field("occurrence")) else {
      raise self.ports.refuse("HeldAcquisitionChanged")
    }
    seen.set(key, true)
    let adapter = source.field("adapter")
    let scope = source_read_shaped_source(prepared)
    let scope = if adapter.field("ordinaryRecoveryBinding").callable() {
      let binding = target_read_attempt(() => {
        adapter.invoke("ordinaryRecoveryBinding", [
          prepared,
          source_read_binding_input(self.original, prepared.field("occurrence")),
        ])
      })
      guard target_read_attempt(() => {
        (self.ports.installation_binding_valid)(binding)
      }) else {
        raise self.ports.refuse("HeldAcquisitionChanged")
      }
      bound = true
      source_read_installation(scope, binding)
    } else {
      scope
    }
    slot.scope = self.snapshot(scope)
    slot.source = source
    slot.adapter = adapter
    slot.prepared = prepared
  }
  self.version = if bound {
    bound_source_continuation_version
  } else {
    source_continuation_version
  }
}

///|
fn source_read_string_list(value : TargetReadHostValue) -> Bool {
  value.array() && value.values().all(item => item.string())
}

///|
fn SourceReadContinuation::identify_saved(
  self : Self,
  saved : TargetReadHostValue,
) -> Unit raise TargetReadHostFailure {
  let sources = saved.field("sources")
  let pending = saved.field("pending_task")
  guard saved.field("version").text() == self.version &&
    saved.field("run_definition_cid").text() == self.definition &&
    saved.field("unit_id").text() == self.unit_id &&
    self.same(saved.field("submission"), self.options.field("submission")) &&
    sources.array() &&
    sources.length() == self.slots.length() &&
    (if self.restore.missing() {
      pending.safe_integer()
    } else {
      pending.identical(source_read_null())
    }) else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  let seen : Map[String, Bool] = Map([])
  for item in sources.values() {
    let scope = item.field("scope")
    let key = source_read_task_key(scope.field("task"))
    guard self.tasks.get(key) is Some(slot) &&
      !seen.contains(key) &&
      self.same(slot.scope, scope) else {
      raise self.ports.refuse("HeldAcquisitionChanged")
    }
    seen.set(key, true)
    slot.capture_cid = item.field("capture_cid")
  }
  self.started = if saved.field("capture_started_at").nullish() {
    target_read_undefined()
  } else {
    saved.field("capture_started_at")
  }
  self.completed = if saved.field("capture_completed_at").nullish() {
    target_read_undefined()
  } else {
    saved.field("capture_completed_at")
  }
}

///|
fn SourceReadContinuation::adopt_record(
  self : Self,
  record : TargetReadHostValue,
  capture_cid : TargetReadHostValue,
) -> Unit raise TargetReadHostFailure {
  let scope = record.field("scope")
  let earlier = record.field("earlier_checkpoint_cids")
  guard record.field("version").text() == source_capture_version &&
    record.field("run_definition_cid").text() == self.definition &&
    self.find(scope) is Some(slot) &&
    self.same(scope, slot.scope) &&
    slot.record.missing() &&
    (slot.capture_cid.missing() || slot.capture_cid.identical(capture_cid)) &&
    (earlier.missing() || source_read_string_list(earlier)) else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  slot.earlier = earlier
  slot.capture_cid = capture_cid
  slot.record = record
  slot.checkpoint = record.field("checkpoint_cid")
  let started = record.field("capture_started_at")
  let completed = record.field("capture_completed_at")
  if self.started.missing() || started.text() < self.started.text() {
    self.started = started
  }
  if self.completed.missing() || completed.text() > self.completed.text() {
    self.completed = completed
  }
}

///|
async fn SourceReadContinuation::prepared(
  self : Self,
  sources : TargetReadHostValue,
) -> TargetReadHostValue {
  self.current()
  self.prepare_sources(sources)
  let restoring = if self.resumption.nullish() {
    self.restore
  } else {
    self.resumption
  }
  if restoring.missing() {
    return target_read_undefined()
  }
  self.identify_saved(restoring.field("continuation"))
  // The checked source-free Program has no Source capture ledger.
  if !self.restore.missing() &&
    self.slots.is_empty() &&
    self
    .call_moon("clientProgramEffectAcquisitionCount", [
      self.acquired.field("prepared"),
    ])
    .identical(target_read_int(0)) {
    return target_read_undefined()
  }
  let view = restoring.field("view")
  let opened = target_read_await(() => {
    self.captures.invoke("openComputationSources", [view])
  })
  let refs = opened.field("references")
  self.current()
  guard refs.length() <= self.slots.length() else {
    raise self.ports.refuse("DuplicateRetainedSourceCapture")
  }
  for index, cid in refs.values() {
    let bytes = target_read_await(() => {
      opened.invoke("read", [
        target_read_int(index),
        target_read_int(source_capture_limit),
      ])
    })
    self.current()
    let record = target_read_attempt(() => {
      target_read_parse(source_read_utf8(bytes))
    })
    self.adopt_record(record, cid)
  }
  for slot in self.slots {
    guard (self.restore.missing() && slot.capture_cid.missing()) ||
      !slot.record.missing() else {
      raise self.ports.refuse("SourceCaptureCustodyUnavailable")
    }
    if !self.retained_approval.missing() && !slot.checkpoint.missing() {
      ignore(self.ensure_gate(slot))
    }
  }
  for slot in self.slots {
    guard self.all_approvals_current(slot) else {
      raise self.ports.refuse("HeldAcquisitionChanged")
    }
  }
  target_read_undefined()
}

///|
async fn SourceReadContinuation::before_read(
  self : Self,
  source : TargetReadHostValue,
) -> TargetReadHostValue {
  self.current()
  let slot = self.source_state(source)
  let gate = if self.authorize_source.missing() {
    target_read_undefined()
  } else {
    self.ensure_gate(slot)
  }
  self.source_current(slot)
  let requested : FixedArray[TargetReadHostValue] = [
    target_read_string("acquisition"),
    slot.scope.field("readTuple"),
  ]
  if !slot.record.missing() {
    let decision = target_read_await(() => {
      slot.base.field("authorization").invoke("authorize", requested)
    })
    self.source_current(slot)
    let action = decision.field("action").text()
    guard action == "dispatch" ||
      (
        action != "deny" &&
        !slot.checkpoint.missing() &&
        self.approval_current(slot.checkpoint, slot.scope_cid())
      ) else {
      raise TargetReadFailed((self.ports.denied)(decision))
    }
    return source_read_object([("retained", slot.record)])
  }
  guard self.restore.missing() else {
    raise self.ports.refuse("SourceCaptureCustodyUnavailable")
  }
  let resumed = !self.resumption.missing() &&
    source
    .field("occurrence")
    .field("task")
    .identical(self.resumption.field("continuation").field("pending_task"))
  let checkpoint = if resumed {
    self.resumption.field("view").field("checkpointCid")
  } else {
    target_read_undefined()
  }
  let decision = if gate.missing() {
    target_read_await(() => {
      slot.base.field("authorization").invoke("authorize", requested)
    })
  } else if resumed {
    target_read_await(() => {
      gate.invoke("resume", [
        source_read_resume_option(checkpoint, self.resumption.field("claim")),
      ])
    })
  } else {
    target_read_await(() => gate.invoke("authorize", []))
  }
  if !gate.missing() && decision.field("action").text() == "waiting" {
    self.source_original_current(slot)
    return source_read_object([("waiting", decision.field("checkpoint"))])
  }
  self.source_current(slot)
  guard decision.field("action").text() == "dispatch" else {
    raise TargetReadFailed((self.ports.denied)(decision))
  }
  slot.decision = decision
  slot.checkpoint = checkpoint
  let admission = EffectReadAdmission::new(decision.field("admission"))
  slot.entry = source_read_enters(() => {
    target_read_sync(() => {
      self.source_current(slot)
      admission.enter(required=false)
    })
  })
  source_read_object([("enter", slot.entry)])
}

///|
fn SourceReadContinuation::close_restored(
  self : Self,
  owner : RestoredSourceRead,
) -> Unit raise TargetReadHostFailure {
  if !self.call_moon("clientProgramCloseSourceCapture", [owner.handle]).truthy() {
    raise self.ports.refuse("SourceCaptureCleanupPending")
  }
  owner.released = true
}

///|
fn SourceReadContinuation::restore_capture(
  self : Self,
  source : TargetReadHostValue,
  record : TargetReadHostValue,
  ledger : TargetReadHostValue,
) -> TargetReadHostValue raise TargetReadHostFailure {
  let slot = self.source_state(source)
  self.source_current(slot)
  let retained = target_read_attempt(() => {
    slot.adapter.invoke("retainedCapture", [slot.prepared])
  })
  let requirement = retained.field("requirement")
  let capacity = retained.field("capacity")
  let issuer = retained.field("referenceIssuer")
  let whole_input = retained.field("wholeInput")
  let kind = record.field("input_kind")
  let whole = kind.text() == "whole-input"
  let acquisition = record.field("acquisition")
  let evidence = record.field("source_evidence_wire")
  let binding = self.binding(slot.scope, acquisition, evidence)
  let input = record.field("original_input")
  guard (
      (whole_input.missing() && !whole) ||
      whole_input.identical(source_read_bool(whole))
    ) &&
    (kind.missing() || whole) &&
    (
      !whole ||
      (
        !record.has_own("requirement_cid") &&
        !record.has_own("descriptor") &&
        !record.has_own("original_input") &&
        source_read_string_list(record.field("source_identity")) &&
        record.field("schema_cid").string() &&
        record.field("rows_cid").string() &&
        source_read_string_list(record.field("rows"))
      )
    ) &&
    (
      input.missing() ||
      (
        source_read_exact_original_input(input) &&
        input.field("version").text() == source_original_input_version &&
        input.field("schema_cid").string() &&
        input.field("rows_cid").string() &&
        source_read_string_list(input.field("rows"))
      )
    ) else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  let available = source_read_availability(() => {
    try {
      self.source_current(slot)
      true
    } catch {
      TargetReadFailed(_) => false
    }
  })
  let saved = record.field("binding")
  let handle = if whole {
    self.checked("clientProgramRestoreWholeSourceCapture", [
      capacity,
      target_read_string(binding),
      saved,
      record.field("source_identity"),
      record.field("schema_cid"),
      record.field("rows_cid"),
      record.field("rows"),
      ledger,
      available,
      issuer,
    ])
  } else {
    let original = if input.missing() {
      input
    } else {
      source_read_legacy_input(
        input.field("schema_cid"),
        input.field("rows_cid"),
        input.field("rows"),
      )
    }
    self.checked("clientProgramRestoreSourceCapture", [
      requirement,
      record.field("requirement_cid"),
      target_read_string(binding),
      saved,
      record.field("descriptor"),
      record.field("rows"),
      ledger,
      capacity,
      available,
      issuer,
      original,
    ])
  }
  let owner = self.retain_restoration(handle)
  let captured_source = self.call_moon("clientProgramSourceCaptureSource", [
    handle,
  ])
  guard !captured_source.missing() else {
    raise self.ports.refuse("SourceCaptureCustodyUnavailable")
  }
  let prepared = self.acquired.field("prepared")
  let occurrence = source.field("occurrence")
  let task = occurrence.field("task")
  let pure = self.acquired.field("kind").text() == "infer"
  if pure && !whole {
    guard self
      .call_moon("clientProgramCapturedTaskSourceMatches", [
        prepared, captured_source, task,
      ])
      .is_true() else {
      raise self.ports.refuse("HeldAcquisitionChanged")
    }
  }
  let identity_operation = match (whole, pure) {
    (true, true) => "clientProgramIdentifyWholeCapturedSourceRelation"
    (true, false) => "clientProgramIdentifyWholeCapturedEffectSourceRelation"
    (false, true) => "clientProgramIdentifyQueryCapturedSourceRelation"
    (false, false) => "clientProgramIdentifyQueryCapturedEffectSourceRelation"
  }
  let identity = self.checked(identity_operation, [
    captured_source,
    if whole {
      capacity
    } else {
      requirement
    },
  ])
  let logical_operation = match (whole, pure) {
    (true, true) => "clientProgramIssueWholeSourceInputLogical"
    (true, false) => "clientProgramIssueEffectWholeSourceInputLogical"
    (false, true) => "clientProgramIssueCapturedTaskSourceLogical"
    (false, false) => "clientProgramEffectIssueCapturedSourceLogicalAt"
  }
  let logical_input = self.checked(
    logical_operation,
    if whole {
      [prepared, captured_source, identity, capacity]
    } else {
      [prepared, captured_source, identity, requirement, task]
    },
  )
  let close = () => {
    target_read_async(() => {
      self.close_restored(owner)
      target_read_undefined()
    })
  }
  let capture = source_read_restored_capture(
    () => {
      target_read_sync(() => {
        self.call_moon("clientProgramSourceCaptureSource", [handle])
      })
    },
    () => {
      target_read_sync(() => {
        self.call_moon("clientProgramSourceCaptureOriginalRead", [handle])
      })
    },
    close,
  )
  if whole {
    source_read_capture_original_input(capture, receiver => {
      target_read_sync(() => {
        guard receiver.identical(capture) else {
          raise self.ports.refuse("SourceCaptureCustodyUnavailable")
        }
        self.checked("clientProgramRestoredWholeSourceCaptureInput", [handle])
      })
    })
  }
  let retain = if whole {
    "clientProgramSourceCaptureRetainInput"
  } else {
    "clientProgramSourceCaptureRetainTask"
  }
  source_read_capture_retain(capture, (dag, task) => {
    target_read_sync(() => self.checked(retain, [handle, dag, task]))
  })
  let captured = source_read_object([
    ("identity", identity),
    ("logicalInput", logical_input),
    ("capturedSource", captured_source),
    ("checkedSource", slot.scope.field("checkedSource")),
    ("occurrence", occurrence),
    ("acquisition", acquisition),
    ("capture", source_read_this_object(capture)),
    ("close", source_read_async_operation(close)),
  ])
  if whole {
    source_read_field(captured, "inputKind", target_read_string("whole-input"))
    source_read_field(captured, "wholeCapacity", capacity)
  } else {
    source_read_field(captured, "requirement", requirement)
  }
  slot.captured = source_read_this_object(captured)
  source_read_object([
    ("captured", slot.captured),
    ("sourceEvidenceWire", evidence),
  ])
}

///|
fn SourceReadContinuation::retain_restoration(
  self : Self,
  handle : TargetReadHostValue,
) -> RestoredSourceRead {
  for owner in self.restorations {
    if !owner.released && owner.handle.identical(handle) {
      return owner
    }
  }
  let owner : RestoredSourceRead = { handle, released: false, }
  self.restorations.push(owner)
  owner
}

///|
fn SourceReadContinuation::retain_original_approval(
  self : Self,
  slot : SourceReadSlot,
  source : TargetReadHostValue,
  approval : TargetReadHostValue,
) -> Unit raise TargetReadHostFailure {
  let facts = target_read_attempt(() => (self.ports.approval_facts)(approval))
  let checkpoint = facts.field("checkpointCid")
  let earlier = facts.field("earlierCheckpointCids")
  let installation = facts.field("installationBinding")
  let occurrence = facts.field("occurrence")
  guard approval.field("action").text() == "dispatch" &&
    approval.field("boundary").text() == "acquisition" &&
    !facts.missing() &&
    checkpoint.string() &&
    facts.field("principalId").identical(self.principal) &&
    self.optional_match(facts.field("readTuple"), slot.scope.field("readTuple")) &&
    self.optional_match(
      facts.field("checkedSource"),
      slot.scope.field("checkedSource"),
    ) &&
    self.optional_match(
      facts.field("physicalBinding"),
      slot.scope.field("physicalBinding"),
    ) &&
    (
      installation.missing() ||
      self.optional_match(installation, slot.scope.field("installationBinding"))
    ) &&
    (earlier.missing() || source_read_string_list(earlier)) else {
    raise self.ports.refuse("HeldAcquisitionChanged")
  }
  if !occurrence.missing() {
    let expected = source.field("occurrence")
    for name in ["stage", "input", "task"] {
      guard occurrence.field(name).identical(expected.field(name)) else {
        raise self.ports.refuse("HeldAcquisitionChanged")
      }
    }
  }
  slot.checkpoint = checkpoint
  slot.earlier = earlier
  if !facts.field("assertCurrent").nullish() {
    ignore(target_read_attempt(() => facts.invoke("assertCurrent", [])))
  }
  self.source_current(slot)
}

///|
async fn SourceReadContinuation::captured(
  self : Self,
  source : TargetReadHostValue,
  captured : TargetReadHostValue,
  evidence : TargetReadHostValue,
  started : TargetReadHostValue,
  completed : TargetReadHostValue,
  approval : TargetReadHostValue,
) -> TargetReadHostValue {
  let slot = self.source_state(source)
  self.source_current(slot)
  if !approval.missing() {
    self.retain_original_approval(slot, source, approval)
  }
  slot.captured = captured
  slot.evidence = evidence
  slot.started = started
  slot.completed = completed
  if self.started.nullish() {
    self.started = started
  }
  self.completed = completed
  if self.resumption.field("active").truthy() {
    self.persist(slot)
    self.current()
  }
  target_read_undefined()
}

///|
async fn SourceReadContinuation::retain_all(self : Self) -> TargetReadHostValue {
  self.current()
  for slot in self.slots {
    guard !slot.captured.missing() else {
      raise self.ports.refuse("SourceCaptureCustodyUnavailable")
    }
    if slot.capture_cid.missing() {
      self.persist(slot)
    }
    self.source_current(slot)
    guard !slot.record.missing() else {
      raise self.ports.refuse("SourceCaptureCustodyUnavailable")
    }
  }
  self.pending_task = target_read_undefined()
  let wire = self.continuation_wire()
  target_read_attempt(() => target_read_parse(wire))
}

///|
async fn SourceReadContinuation::close(self : Self) -> TargetReadHostValue {
  for owner in self.restorations {
    if !owner.released {
      self.close_restored(owner)
    }
  }
  self.lifetime.stop()
  for slot in self.slots {
    close_effect_read_gate(slot.gate, acknowledge_completion=false)
  }
  ignore(
    target_read_await(() => {
      self.captures.invoke("retireComputationSources", [
        target_read_string(self.run_id),
      ])
    }),
  )
  target_read_undefined()
}

///|
fn open_source_read_continuation(
  options : TargetReadHostValue,
  ports : SourceReadHostPorts,
) -> TargetReadHostValue raise TargetReadHostFailure {
  let checkpoints = options.field("checkpoints")
  let captures = options.field("sourceCaptures")
  let captures = if captures.missing() { checkpoints } else { captures }
  let missing = target_read_undefined()
  if captures.missing() {
    return missing
  }
  let resumption = options.field("resume")
  let restore = options.field("restore")
  let authorize_source = options.field("authorizeSource")
  let authorize_source = if authorize_source.missing() && !checkpoints.nullish() {
    source_read_bound_method(checkpoints, "computationSourceAuthorization")
  } else {
    authorize_source
  }
  guard resumption.missing() || restore.missing() else {
    raise ports.refuse("ConflictingSourceContinuation")
  }
  guard resumption.missing() || !authorize_source.missing() else {
    raise ports.refuse("SourceCurrentAuthorityUnavailable")
  }
  let acquired = options.field("acquired")
  let run_definition = acquired.field("runDefinition")
  let run_id = target_read_attempt(() => {
    acquired.field("control").invoke("runDefinitionRunId", [run_definition])
  }).text()
  let journal = if resumption.missing() || checkpoints.missing() {
    missing
  } else {
    let journal = checkpoints.field("journal")
    source_read_continuation_journal(journal, checkpoint => {
      target_read_sync(() => {
        target_read_attempt(() => {
          if resumption.field("active").truthy() {
            journal.invoke("completeResume", [
              resumption.field("claim"),
              source_read_checkpoint_wrapper(checkpoint),
            ])
          } else {
            journal.invoke("persistCheckpoint", [checkpoint])
          }
        })
      })
    })
  }
  let owner : SourceReadContinuation = {
    options,
    ports,
    captures,
    moon: options.field("moon"),
    acquired,
    checkpoints,
    authorize_source,
    retained_approval: options.field("sourceApprovalCurrent"),
    run_id,
    definition: run_definition.field("identity").text(),
    unit_id: options.field("unitId").text(),
    principal: options.field("principalId"),
    resumption,
    restore,
    journal,
    original: source_read_this_object(
      source_read_object([
        ("checkedOwner", acquired.field("prepared")),
        ("requestIdentity", acquired.field("requestIdentity")),
      ]),
    ),
    slots: [],
    tasks: Map([]),
    restorations: [],
    lifetime: @checkpoint.EffectReadLifetime::open(),
    pending_task: missing,
    version: source_continuation_version,
    started: missing,
    completed: missing,
  }
  source_read_owner_value(
    !restore.missing(),
    journal,
    (base, occurrence) => {
      target_read_sync(() => owner.access_for(base, occurrence))
    },
    sources => target_read_async(() => owner.prepared(sources)),
    source => target_read_async(() => owner.before_read(source)),
    (source, record, ledger) => {
      target_read_sync(() => owner.restore_capture(source, record, ledger))
    },
    (source, capture, evidence, started, completed, approval) => {
      target_read_async(() => {
        owner.captured(source, capture, evidence, started, completed, approval)
      })
    },
    () => target_read_async(() => owner.retain_all()),
    () => {
      source_read_object([
        ("captureStartedAt", owner.started),
        ("captureCompletedAt", owner.completed),
      ])
    },
    () => target_read_async(() => owner.close()),
  )
}

///|
#export_name("openAcquiredSourceReadContinuation")
pub fn open_acquired_source_read_continuation(
  options : TargetReadHostValue,
  ports : SourceReadHostPorts,
) -> TargetReadHostValue {
  target_read_sync(() => open_source_read_continuation(options, ports))
}
