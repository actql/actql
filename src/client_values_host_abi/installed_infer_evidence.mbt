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
async fn InstalledEvaluation::publish(
  self : Self,
  work : @installed_host.NativeClientMockModelWork,
) -> Unit noraise {
  guard !self.pending &&
    work.evaluation_inventory() is Some(view) &&
    self.targets.contains(view.target) else {
    return
  }
  self.pending = true
  defer {
    self.pending = false
  }
  let subject : Json = {
    "runDefinitionCid": view.definition,
    "authorityScopeCid": view.authority,
  }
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
  let mut total = 0L
  for entry in view.slots {
    total += entry.geometry.0.to_int64()
  }
  let mut failure = if total > self.max_bytes.to_int64() {
    "EvaluationBudgetExceeded"
  } else if !work.evaluation_current() ||
    !self.allowed(scope) ||
    !work.evaluation_current() {
    "EvidenceReadDenied"
  } else if self.kind == "full" {
    "RequiredEvidenceUnavailable"
  } else {
    ""
  }
  let items : Array[Json] = []
  let mut remaining = self.max_bytes
  for entry in view.slots {
    let mut reason = failure
    if reason == "" {
      if remaining == 0 {
        reason = "EvaluationBudgetExceeded"
      } else if work.evaluation_wire(entry.index, self.kind, remaining)
        is Some((semantic, wire, size)) {
        remaining -= size
        let wires : Json = if self.kind == "usage" {
          { "usage": wire }
        } else {
          { "typedInput": wire }
        }
        let binding : Json = {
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
        try {
          let answer = invoke_evaluation(self.capture, binding.stringify()).wait()
          if !installed_local_option_is_record(answer) ||
            installed_local_option_text(
              installed_local_option_own(answer, "status"),
            ) !=
            "complete" {
            reason = "EvidenceSinkFailure"
          }
        } catch {
          _ => reason = "EvidenceSinkFailure"
        }
      } else {
        reason = "RequiredEvidenceUnavailable"
      }
    }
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
  let receipt : Json = {
    "subject": subject,
    "target": view.target,
    "manifest": manifest,
  }
  ignore(invoke_evaluation(self.record, receipt.stringify()).wait()) catch {
    _ => ()
  }
}
