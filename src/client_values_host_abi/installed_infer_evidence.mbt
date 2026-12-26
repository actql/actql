///|
struct InstalledEvaluation {
  targets : Array[String]
  destination : String
  max_bytes : Int32
  kind : String
  authorize : InstalledLocalOptions
  capture : InstalledLocalOptions
  record : InstalledLocalOptions
  mut pending : Bool
}

///|
extern "js" fn evaluation_array_length(value : InstalledLocalOptions) -> Int32 =
  #| value => Array.isArray(value) ? value.length : -1

///|
extern "js" fn evaluation_method(
  value : InstalledLocalOptions,
  key : String,
) -> InstalledLocalOptions =
  #| (value,key) => { const method = Object.getOwnPropertyDescriptor(value,key).value; return input => Reflect.apply(method,value,[input]); }

///|
fn installed_evaluation(value : InstalledLocalOptions) -> InstalledEvaluation? {
  guard installed_local_option_is_record(value) else { return None }
  let keys = installed_local_option_keys(value)
  for key in keys {
    match key {
      "target"
      | "destination"
      | "maxBytes"
      | "authorizeCapture"
      | "kind"
      | "sink" => ()
      _ => return None
    }
  }
  let get = key => installed_local_option_own(value, key)
  let kind = if keys.contains("kind") {
    installed_local_option_text(get("kind"))
  } else {
    "full"
  }
  let destination = installed_local_option_text(get("destination"))
  let limit = installed_local_option_integer(get("maxBytes"))
  let sink = get("sink")
  guard (
      kind == "usage" ||
      kind == "typed-input" ||
      (kind == "full" && !keys.contains("kind"))
    ) &&
    destination.length() > 0 &&
    destination.length() <= 1024 &&
    limit >= 1.0 &&
    limit <= 1048576.0 &&
    installed_local_option_is_callback(get("authorizeCapture")) &&
    installed_local_option_is_record(sink) &&
    installed_local_option_is_callback(
      installed_local_option_own(sink, "capture"),
    ) &&
    installed_local_option_is_callback(
      installed_local_option_own(sink, "record"),
    ) else {
    return None
  }
  let raw = get("target")
  let length = evaluation_array_length(raw)
  guard length != 0 && length <= 128 else { return None }
  let targets = []
  for i in 0..<Int32::max(1, length) {
    let target = installed_local_option_text(
      if length < 0 {
        raw
      } else {
        installed_local_option_own(raw, i.to_string())
      },
    )
    guard target.length() > 0 &&
      target.length() <= 256 &&
      !targets.contains(target) else {
      return None
    }
    targets.push(target)
  }
  Some({
    targets,
    destination,
    max_bytes: limit.to_int(),
    kind,
    authorize: evaluation_method(value, "authorizeCapture"),
    capture: evaluation_method(sink, "capture"),
    record: evaluation_method(sink, "record"),
    pending: false,
  })
}

///|
extern "js" fn invoke_evaluation(
  callback : InstalledLocalOptions,
  wire : String,
) -> @js_async.Promise[InstalledLocalOptions] =
  #| async (callback,wire) => callback(JSON.parse(wire))

///|
extern "js" fn evaluation_allowed(value : InstalledLocalOptions) -> Bool =
  #| value => value === true

///|
async fn InstalledEvaluation::allowed(
  self : Self,
  scope : Json,
) -> Bool noraise {
  let answer = invoke_evaluation(self.authorize, scope.stringify()).wait() catch {
    _ => return false
  }
  evaluation_allowed(answer)
}

///|
async fn InstalledEvaluation::record_publication(
  self : Self,
  subject : Json,
  target : String,
  publish : async (Bool, async (Json) -> Bool noraise) -> Unit noraise,
) -> Unit noraise {
  let owns_capture = !self.pending
  if owns_capture {
    self.pending = true
  }
  defer (if owns_capture { self.pending = false })
  publish(owns_capture, manifest => {
    let receipt : Json = {
      "subject": subject,
      "target": target,
      "manifest": manifest,
    }
    try {
      ignore(invoke_evaluation(self.record, receipt.stringify()).wait())
      true
    } catch {
      _ => false
    }
  })
}

///|
extern "js" fn evaluation_status(
  value : InstalledLocalOptions,
) -> InstalledLocalOptions =
  #| value => {
  #|   const field = Object.getOwnPropertyDescriptor(value, 'status');
  #|   return field?.enumerable && Object.hasOwn(field, 'value') ? field.value : undefined;
  #| }

///|
async fn InstalledEvaluation::capture_item(
  self : Self,
  binding : Json,
  current : () -> Bool,
) -> @model.ModelUsageObservation noraise {
  if !current() {
    return Denied
  }
  let complete = try {
    let answer = invoke_evaluation(self.capture, binding.stringify()).wait()
    installed_local_option_is_record(answer) &&
    installed_local_option_text(evaluation_status(answer)) == "complete"
  } catch {
    _ => false
  }
  if !current() {
    Denied
  } else if complete {
    CaptureComplete
  } else {
    CaptureIncomplete
  }
}

///|
fn evaluation_reason(status : @model.ModelUsageCompletion) -> String {
  match status {
    Complete => ""
    ReadDenied => "EvidenceReadDenied"
    SinkFailure => "EvidenceSinkFailure"
    RequiredUnavailable => "RequiredEvidenceUnavailable"
    BudgetExceeded => "EvaluationBudgetExceeded"
  }
}

///|
async fn InstalledEvaluation::publish(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
) -> Unit noraise {
  guard work.evaluation_inventory() is Some(view) &&
    self.targets.contains(view.target) else {
    return
  }
  let subject : Json = {
    "runDefinitionCid": view.definition,
    "authorityScopeCid": view.authority,
  }
  self.record_publication(subject, view.target, (owns_capture, record) => {
    self.publication_manifest(work, view, subject, owns_capture, record)
  })
}

///|
async fn InstalledEvaluation::publication_manifest(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
  view : @installed_host.NativeEvaluationInventory,
  subject : Json,
  owns_capture : Bool,
  record : async (Json) -> Bool noraise,
) -> Unit noraise {
  let policy : Json = {
    "kind": view.policy.0,
    "cid": view.policy.1,
    "wire": view.policy.2,
  }
  let calls : Array[Json] = view.slots.map(slot => {
    "modelCallSlotCid": slot.slot,
    "attemptCid": slot.attempt,
  })
  let scope : Json = {
    "runId": view.run_id,
    "subject": subject,
    "target": view.target,
    "destination": self.destination,
    "purpose": "capture",
    "kind": self.kind,
    "policy": policy,
    "calls": calls,
    "maxCalls": calls.length(),
    "maxBytes": self.max_bytes,
  }
  let current = () => work.evaluation_current()
  let binding = (index : Int32, semantic : String, wires : Json) => {
    let entry = view.slots[index]
    let value : Json = {
      "subject": subject,
      "kind": self.kind,
      "attemptCid": entry.attempt,
      "original": {
        "captureBundleCid": entry.bundle,
        "modelCallSlotCid": entry.slot,
        "semanticRequestCid": semantic,
        "modelTaskCid": view.task,
      },
      "policy": policy,
      "target": view.target,
      "destination": self.destination,
      "purpose": "capture",
      "wires": wires,
    }
    value
  }
  let statuses = FixedArray::make(
    view.slots.length(),
    @model.RequiredUnavailable,
  )
  let manifest = (fallback : @model.ModelUsageCompletion) => {
    let items : Array[Json] = []
    let mut failure = ""
    for index, entry in view.slots {
      let reason = evaluation_reason(statuses[index])
      if reason == "" {
        items.push({
          "modelCallSlotCid": entry.slot,
          "attemptCid": entry.attempt,
          "status": "complete",
        })
      } else {
        if failure == "" {
          failure = reason
        }
        items.push({
          "modelCallSlotCid": entry.slot,
          "attemptCid": entry.attempt,
          "status": "incomplete",
          "reason": reason,
        })
      }
    }
    if failure == "" {
      failure = evaluation_reason(fallback)
    }
    let manifest : Json = {
      "subject": subject,
      "target": view.target,
      "programCid": view.program,
      "modelTaskCid": view.task,
      "providerBindingCid": view.provider,
      "kind": self.kind,
      "items": items,
      "status": if failure == "" {
        "complete"
      } else {
        "incomplete"
      },
    }
    if manifest is Object(fields) && failure != "" {
      fields["reason"] = Json::string(failure)
    }
    manifest
  }
  if !owns_capture {
    ignore(record(manifest(RequiredUnavailable)))
    return
  }
  if self.kind == "usage" {
    guard work.begin_evaluation_usage(self.max_bytes) is Some((usage, capture)) else {
      ignore(record(manifest(RequiredUnavailable)))
      return
    }
    defer ignore(@model.release_verified_model_capture(capture))
    let mut recorded = false
    let mut revoked = false
    while @infer.next_original_infer_usage_action(usage) is Ok(Some(action)) {
      let observed : @model.ModelUsageObservation = match
        @model.original_model_usage_action_kind(action) {
        Some("retain") => CopyRetained
        Some("authorize") => {
          guard @model.original_model_usage_action_slot(action) is Some(index) &&
            view.slots.get(index) is Some(entry) &&
            @infer.original_infer_usage_binding_matches(
              usage,
              action,
              entry.slot,
              entry.attempt,
            ) else {
            ignore(
              @infer.observe_original_infer_usage_action(
                usage,
                action,
                Unavailable,
              ),
            )
            continue
          }
          if revoked || !current() || !self.allowed(scope) || !current() {
            Denied
          } else {
            Authorized
          }
        }
        Some("capture") =>
          if @model.original_model_usage_action_slot(action) is Some(index) &&
            @model.original_model_usage_action_wire(action) is Some(wire) &&
            work.evaluation_semantic(index) is Some(semantic) {
            let outcome = self.capture_item(
              binding(index, semantic, { "usage": wire }),
              current,
            )
            if outcome is Denied {
              revoked = true
            }
            outcome
          } else {
            CallbackFailed
          }
        Some("record") => {
          let completion = @infer.original_infer_usage_completion(usage)
          for i in 0..<@infer.original_infer_usage_item_count(usage) {
            if @infer.original_infer_usage_item(usage, i)
              is Some((index, status)) {
              statuses[index] = status
            }
          }
          recorded = true
          if record(manifest(completion)) {
            Recorded
          } else {
            CallbackFailed
          }
        }
        Some("retire") => CleanupComplete
        _ => CallbackFailed
      }
      if @infer.observe_original_infer_usage_action(usage, action, observed)
        is Err(_) {
        break
      }
    }
    if !recorded {
      ignore(record(manifest(RequiredUnavailable)))
    }
    return
  }
  let mut total = 0L
  for entry in view.slots {
    total += entry.geometry.0.to_int64()
  }
  let mut blocked : @model.ModelUsageCompletion = if total >
    self.max_bytes.to_int64() {
    BudgetExceeded
  } else if !current() || !self.allowed(scope) || !current() {
    ReadDenied
  } else {
    Complete
  }
  let mut remaining = self.max_bytes
  for index, entry in view.slots {
    if blocked != Complete {
      statuses[index] = blocked
      continue
    }
    if remaining == 0 {
      statuses[index] = BudgetExceeded
      continue
    }
    if work.evaluation_wire(entry.index, self.kind, remaining)
      is Some((semantic, wire, size)) {
      remaining -= size
      match
        self.capture_item(
          binding(index, semantic, { "typedInput": wire }),
          current,
        ) {
        CaptureComplete => statuses[index] = Complete
        Denied => {
          blocked = ReadDenied
          statuses[index] = ReadDenied
        }
        _ => statuses[index] = SinkFailure
      }
    }
  }
  ignore(record(manifest(Complete)))
}
