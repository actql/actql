///|
extern "js" fn JsonData::plain(self : JsonData) -> Bool = "value => Object.getPrototypeOf(value) === Object.prototype"

///|
extern "js" fn throw_identity_error(code : String) -> String = "code => { throw new TypeError(code); }"

///|
fn[T] invalid_identity(code : String) -> T {
  abort(throw_identity_error(code))
}

///|
/// Only JS value access belongs here. Preserve undefined object member
/// omission without serializing through toJSON or coercing non-JSON values.
fn JsonData::identity_input(self : JsonData) -> Json {
  if self.is_string() {
    return Json::string(self.as_text())
  }
  if self.is_number() {
    return Json::number(self.as_number())
  }
  if self.is_boolean() {
    return Json(self.as_bool())
  }
  if self.absent() && !self.is_undefined() {
    return Json::null()
  }
  if self.is_array() {
    return Json::array(
      Array::makei(self.length().to_int(), i => self.element(i).identity_input()),
    )
  }
  guard self.is_object() && self.plain() else {
    return invalid_identity("InvalidCanonicalValue")
  }
  let fields = Map([])
  for key in self.keys() {
    let item = self.field(key)
    if !item.is_undefined() {
      fields[key] = item.identity_input()
    }
  }
  Json::object(fields)
}

///|
/// This is an SDK conversion of already captured values, not a Host
/// admission. The Host still enforces the selected request limits.
fn identity_value(value : Json, data_keys : Bool) -> @canonical.CanonicalValue {
  @canonical.from_json(
    value,
    @int.MAX_VALUE,
    @int.MAX_VALUE,
    @int.MAX_VALUE,
    data_keys~,
  ) catch {
    @canonical.DuplicateKey(_) => invalid_identity("CanonicalKeyCollision")
    @canonical.InvalidUnicode(_) => invalid_identity("InvalidCanonicalText")
    @canonical.InvalidNumber => invalid_identity("InvalidCanonicalNumber")
    _ => invalid_identity("InvalidCanonicalValue")
  }
}

///|
#export_name("canonicalJsonText")
pub fn canonical_json_text(value : JsonData, data_keys : Bool) -> String {
  @canonical.stringify_value(
    identity_value(value.identity_input(), data_keys),
    @int.MAX_VALUE,
    @int.MAX_VALUE,
    @int.MAX_VALUE,
  ) catch {
    _ => invalid_identity("InvalidCanonicalValue")
  }
}

///|
fn content_identity(value : Json, data_keys : Bool) -> String {
  @canonical.cid_value(
    identity_value(value, data_keys),
    @int.MAX_VALUE,
    @int.MAX_VALUE,
    @int.MAX_VALUE,
  ) catch {
    _ => invalid_identity("InvalidCanonicalValue")
  }
}

///|
#export_name("canonicalContentCid")
pub fn canonical_content_cid(value : JsonData, data_keys : Bool) -> String {
  content_identity(value.identity_input(), data_keys)
}

///|
#export_name("canonicalBytesCid")
pub fn canonical_bytes_cid(value : Bytes) -> String {
  "sha256:" + @sha.hex(value)
}

///|
/// An installed Source already owns the bounded preparation receipt. Never
/// walk its inputs again or substitute a fresh identity after refusal.
#export_name("submittedIntentCid")
pub fn submitted_intent_cid(body : JsonData, prepared : JsonData) -> String {
  if !prepared.is_undefined() {
    return prepared.as_text()
  }
  let fields = Map([])
  for
    name in [
      "kind", "input", "parameters", "stopBefore", "readOnly", "executionProfile",
    ] {
    let item = body.field(name)
    if !item.is_undefined() {
      fields[name] = item.identity_input()
    }
  }
  @publication.submitted_intent_cid(
    identity_value(Json::object(fields), true),
    @int.MAX_VALUE - 128,
    @int.MAX_VALUE - 4,
    @int.MAX_VALUE - 1,
  ) catch {
    _ => invalid_identity("InvalidCanonicalValue")
  }
}

///|
#export_name("resultDescriptionCidsMatch")
pub fn result_description_cids_match(answer : JsonData, name : String) -> Bool {
  guard @publication.prepare_result_definition(
      answer.field("programDefinitionCid").as_text(),
      name,
    )
    is Ok(definition) &&
    @publication.result_definition_cid(definition) ==
    answer.field("resultDefinitionCid").as_text() else {
    return false
  }
  let columns = answer.field("columns")
  let schema = Map([])
  for index in 0..<columns.length().to_int() {
    let column = columns.element(index)
    schema[column.field("name").as_text()] = column
      .field("contract")
      .identity_input()
  }
  content_identity(Json::object(schema), false) ==
  answer.field("resultSchemaCid").as_text()
}

///|
/// Only a shape-checked self-addressed document enters this operation.
/// Remove the top-level CID from a detached value, never the caller's view.
#export_name("selfCidMatches")
pub fn self_cid_matches(value : JsonData) -> Bool {
  guard value.identity_input() is Object(fields) &&
    fields.get("self_cid") is Some(String(expected)) else {
    return false
  }
  fields.remove("self_cid")
  content_identity(Json::object(fields), false) == expected
}

///|
#export_name("planIdentityMatches")
pub fn plan_identity_matches(plan : JsonData) -> Bool {
  let computation = plan.field("computation")
  let component = if computation.is_undefined() {
    plan
  } else {
    computation.field("plan_view")
  }
  let map = component.field("logical_map")
  map.field("compiled_plan_cid").as_text() ==
  component.field("compiled_plan_cid").as_text() &&
  (
    computation.is_undefined() ||
    map.field("program_definition_cid").as_text() ==
    plan.field("program_definition_cid").as_text()
  ) &&
  self_cid_matches(map)
}

///|
#export_name("explanationFactsMatch")
pub fn explanation_facts_match(facts : JsonData) -> Bool {
  guard self_cid_matches(facts) else { return false }
  let steps = facts.field("steps")
  for i in 0..<steps.length().to_int() {
    let step = steps.element(i)
    let key = step.field("key")
    guard step.field("step_id").as_text() == key.field("self_cid").as_text() &&
      key.field("compiled_plan_cid").as_text() ==
      facts.field("compiled_plan_cid").as_text() &&
      self_cid_matches(key) else {
      return false
    }
  }
  true
}
