///|
extern "js" fn evaluation_field(
  value : InstalledLocalOptions,
  key : String,
) -> InstalledLocalOptions =
  #| (value,key) => {
  #|   const field = Object.getOwnPropertyDescriptor(value, key);
  #|   return field?.enumerable && Object.hasOwn(field, 'value') ? field.value : undefined;
  #| }

///|
extern "js" fn evaluation_false(value : InstalledLocalOptions) -> Bool =
  #| value => value === false

///|
fn InstalledEvaluation::receipt_record(
  self : Self,
  value : InstalledLocalOptions,
) -> Bool {
  !(self.is_proxy)(value) && installed_local_option_is_record(value)
}

///|
/// Visit only the fixed original reference fields. No callback-owned property
/// or prototype is used for encoding, even after another awaited callback.
fn InstalledEvaluation::matches_reference(
  self : Self,
  original : Json,
  observed : InstalledLocalOptions,
) -> Bool {
  match original {
    Object(fields) => {
      guard self.receipt_record(observed) else { return false }
      for key, child in fields {
        if !self.matches_reference(child, evaluation_field(observed, key)) {
          return false
        }
      }
      true
    }
    String(text) => installed_local_option_text(observed) == text
    Number(n, ..) => installed_local_option_integer(observed) == n
    False => evaluation_false(observed)
    _ => false
  }
}

///|
fn InstalledEvaluation::full_references(
  self : Self,
  binding : Json,
  answer : InstalledLocalOptions,
) -> (Json, Int64)? {
  guard binding is Object(fields) &&
    fields.get("wires") is Some(Object(wires)) &&
    fields.get("original") is Some(original) &&
    fields.get("subject") is Some(subject) &&
    fields.get("policy") is Some(policy) &&
    fields.get("attemptCid") is Some(attempt) else {
    return None
  }
  let returned = evaluation_field(answer, "references")
  guard self.receipt_record(returned) else { return None }
  let refs : Map[String, Json] = Map([])
  let mut earliest = 9223372036854775807L
  for
    part in [
      "typedInput", "typedOutput", "renderedInput", "contextManifest", "validation",
    ] {
    let observed = evaluation_field(returned, part)
    guard self.receipt_record(observed) && wires.get(part) is Some(String(wire)) else {
      return None
    }
    let content = evaluation_field(observed, "content")
    guard self.receipt_record(content) else { return None }
    let expiry = installed_local_option_text(
      evaluation_field(content, "expiresAt"),
    )
    guard @values.timestamp_epoch_milliseconds(expiry) is Some(until) &&
      @env.now().reinterpret_as_int64() < until else {
      return None
    }
    earliest = Int64::min(earliest, until)
    let bytes = @utf8.encode(wire)
    let body : Json = {
      "version": "evaluation-evidence-reference/0.1",
      "kind": "model_capture",
      "part": part,
      "attemptCid": attempt,
      "subject": subject,
      "original": original,
      "policy": policy,
      "content": {
        "cid": Json::string("sha256:" + @sha.hex(bytes)),
        "sizeBytes": bytes.length(),
        "truncated": false,
        "expiresAt": expiry,
      },
    }
    // Canonicalize the Host-owned closed body, never a sink-supplied graph.
    let encoded = try {
      let size = @utf8.encode(body.stringify()).length()
      let value = @identity.from_json(body, size, size, size)
      @identity.stringify_value(value, size, size, size)
    } catch {
      _ => return None
    }
    guard body is Object(parts) else { return None }
    parts["evidenceRefCid"] = Json::string(
      "sha256:" + @sha.hex(@utf8.encode(encoded)),
    )
    guard self.matches_reference(body, observed) else { return None }
    refs[part] = body
  }
  Some((Json::object(refs), earliest))
}
