///|
struct InstalledEvaluation {
  targets : Array[String]
  destination : String
  max_bytes : Int32
  kind : String
  authorize : InstalledLocalOptions
  capture : InstalledLocalOptions
  is_proxy : (InstalledLocalOptions) -> Bool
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
fn installed_evaluation(
  value : InstalledLocalOptions,
  is_proxy : (InstalledLocalOptions) -> Bool,
) -> InstalledEvaluation? {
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
    is_proxy,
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
async fn InstalledEvaluation::authorize_prepared(
  self : Self,
  scope : Json,
) -> Bool noraise {
  if self.pending {
    return false
  }
  self.pending = true
  defer {
    self.pending = false
  }
  self.allowed(scope)
}

///|
async fn InstalledEvaluation::capture_item(
  self : Self,
  binding : Json,
  current : () -> Bool,
  retain : ((Json, Int64)) -> Unit,
) -> @model.ModelUsageObservation noraise {
  if !current() {
    return Denied
  }
  let answer = invoke_evaluation(self.capture, binding.stringify()).wait() catch {
    _ => return if current() { CaptureIncomplete } else { Denied }
  }
  guard current() else { return Denied }
  guard self.receipt_record(answer) &&
    installed_local_option_text(evaluation_field(answer, "status")) ==
    "complete" else {
    return CaptureIncomplete
  }
  if self.kind == "full" {
    guard self.full_references(binding, answer) is Some(refs) else {
      return CaptureIncomplete
    }
    retain(refs)
  }
  if current() {
    CaptureComplete
  } else {
    Denied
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
fn installed_evaluation_capture_policy(
  kind : String,
  max_bytes : Int32,
  original : () -> (Int32, @model.ModelUsageCompletion?),
) -> (Int32, @model.ModelUsageCompletion?) {
  if kind == "full" {
    original()
  } else {
    (max_bytes, None)
  }
}

///|
async fn InstalledEvaluation::publish(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
  issuer : @installed_host.NativeClientMockModelWork,
  entered : @installed_host.NativeClientMockModelWork,
) -> Unit noraise {
  guard work.evaluation_subject(fresh=Some(entered))
    is Some((target, definition, authority)) &&
    self.targets.contains(target) else {
    return
  }
  let subject : Json = {
    "runDefinitionCid": definition,
    "authorityScopeCid": authority,
  }
  self.record_publication(subject, target, (owns_capture, record) => {
    guard work.evaluation_inventory(issuer) is Some(view) else {
      ignore(
        record({
          "status": "incomplete",
          "reason": "RequiredEvidenceUnavailable",
        }),
      )
      return
    }
    self.publication_manifest(
      work,
      view,
      target,
      subject,
      owns_capture,
      record,
      authority_scope_cid=authority,
    )
  })
}

///|
async fn InstalledEvaluation::publication_manifest(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
  view : @installed_host.NativeEvaluationInventory,
  target : String,
  subject : Json,
  owns_capture : Bool,
  record : async (Json) -> Bool noraise,
  authority_scope_cid~ : String,
) -> Unit noraise {
  let requested_audience : @host.ClientModelEvaluationAudience = {
    authority_scope_cid,
    target,
    destination: self.destination,
    policy_cid: view.policy.1,
    max_bytes: self.max_bytes,
  }
  let (max_bytes, decision) = installed_evaluation_capture_policy(
    self.kind,
    self.max_bytes,
    () => work.original_evaluation_policy(requested_audience),
  )
  let audience = { ..requested_audience, max_bytes, }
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
    "target": target,
    "destination": self.destination,
    "purpose": "capture",
    "kind": self.kind,
    "policy": policy,
    "calls": calls,
    "maxCalls": calls.length(),
    "maxBytes": max_bytes,
  }
  let current = () => work.evaluation_current(view)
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
      "target": target,
      "destination": self.destination,
      "purpose": "capture",
      "wires": wires,
    }
    value
  }
  let receipts : FixedArray[(Json, Int64)?]? = if self.kind == "full" {
    Some(FixedArray::make(view.slots.length(), None))
  } else {
    None
  }
  let statuses = FixedArray::make(
    view.slots.length(),
    @model.RequiredUnavailable,
  )
  let manifest = (fallback : @model.ModelUsageCompletion) => {
    let items : Array[Json] = []
    let mut failure = ""
    let permitted = receipts is None || current()
    for index, entry in view.slots {
      let mut reason = evaluation_reason(statuses[index])
      let item : Json = {
        "modelCallSlotCid": entry.slot,
        "attemptCid": entry.attempt,
        "status": "complete",
      }
      if reason == "" && receipts is Some(retained) {
        if !permitted {
          reason = evaluation_reason(ReadDenied)
        } else if retained[index] is Some((refs, until)) &&
          @env.now().reinterpret_as_int64() < until &&
          item is Object(fields) {
          fields["references"] = refs
        } else {
          reason = evaluation_reason(RequiredUnavailable)
        }
      }
      if reason == "" {
        items.push(item)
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
      "target": target,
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
  if !owns_capture || decision is Some(RequiredUnavailable) {
    ignore(record(manifest(RequiredUnavailable)))
    return
  }
  if self.kind != "usage" {
    let mut total = 0L
    for entry in view.slots {
      total += entry.geometry.0.to_int64()
    }
    if total > max_bytes.to_int64() {
      statuses.fill(BudgetExceeded)
      ignore(record(manifest(BudgetExceeded)))
      return
    }
  }
  guard work.begin_evaluation_usage(max_bytes) is Some((usage, capture)) else {
    ignore(record(manifest(RequiredUnavailable)))
    return
  }
  defer ignore(@model.release_verified_model_capture(capture))
  let mut recorded = false
  let permission = Ref(decision.map(value => value is Complete))
  let borrow_input = if self.kind == "usage" {
    None
  } else {
    Some((index, remaining) => {
      work.evaluation_wire(view, capture, index, self.kind, remaining, audience)
    })
  }
  while @infer.next_original_infer_usage_action(usage, borrow_input?)
        is Ok(Some(action)) {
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
        self.authorize_item(scope, permission, current)
      }
      Some("capture") =>
        if @model.original_model_usage_action_slot(action) is Some(index) &&
          @model.original_model_usage_action_wires(action) is Some(wires) &&
          work.evaluation_semantic(index) is Some(semantic) {
          let outcome = self.capture_item(
            binding(
              index,
              semantic,
              match wires {
                UsageWire(wire) => { "usage": wire }
                InputWire(wire) => { "typedInput": wire }
                FullWires(input, output, rendered, context, validation) =>
                  {
                    "typedInput": input,
                    "typedOutput": output,
                    "renderedInput": rendered,
                    "contextManifest": context,
                    "validation": validation,
                  }
              },
            ),
            current,
            refs => {
              if receipts is Some(retained) {
                retained[index] = Some(refs)
              }
            },
          )
          if outcome is Denied {
            permission.val = Some(false)
          }
          outcome
        } else {
          CallbackFailed
        }
      Some("record") => {
        let completion = @infer.original_infer_usage_completion(usage)
        for i in 0..<@infer.original_infer_usage_item_count(usage) {
          if @infer.original_infer_usage_item(usage, i) is Some((index, status)) {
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
}

///|
async fn InstalledEvaluation::authorize_item(
  self : Self,
  scope : Json,
  permission : Ref[Bool?],
  current : () -> Bool,
) -> @model.ModelUsageObservation noraise {
  if !current() {
    permission.val = Some(false)
  } else if permission.val is None {
    let allowed = self.allowed(scope)
    permission.val = Some(current() && allowed)
  }
  if permission.val == Some(true) {
    Authorized
  } else {
    Denied
  }
}
