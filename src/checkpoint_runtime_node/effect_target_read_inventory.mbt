///|
priv struct TargetReadInventory {
  targets : TargetReadHostValue
  cid : String
}

///|
priv struct TargetReadInventoryGroup {
  tuple : TargetReadHostValue
  bindings : Array[TargetReadHostValue]
}

///|
extern "js" fn TargetReadHostValue::array_length(self : Self) -> Double = "value => Array.isArray(value) ? value.length : -1"

///|
extern "js" fn TargetReadHostValue::is_record(self : Self) -> Bool = "value => value !== null && typeof value === 'object' && !Array.isArray(value)"

///|
extern "js" fn TargetReadHostValue::key_count(self : Self) -> Int32 = "value => Object.keys(value).length"

///|
extern "js" fn TargetReadHostValue::object_values(
  self : Self,
) -> FixedArray[Self] = "value => value !== null && typeof value === 'object' ? Object.values(value) : []"

///|
extern "js" fn TargetReadHostValue::freeze(self : Self) -> Unit = "value => { Object.freeze(value); }"

///|
extern "js" fn target_read_coded_error(code : String) -> TargetReadHostValue = "code => Object.assign(new Error(code), {code})"

///|
extern "js" fn target_read_inventory_target(
  index : Int32,
  tuple : TargetReadHostValue,
  bindings : FixedArray[TargetReadHostValue],
) -> TargetReadHostValue = "(index, readTuple, physicalBindings) => ({index, readTuple, physicalBindings})"

///|
extern "js" fn target_read_inventory_preimage(
  version : String,
  targets : TargetReadHostValue,
) -> TargetReadHostValue = "(version, targets) => ({version, targets})"

///|
fn invalid_target_read_inventory() -> TargetReadHostFailure {
  TargetReadFailed(target_read_coded_error("InvalidEffectTargetReadInventory"))
}

///|
fn target_read_inventory_text(
  value : TargetReadHostValue,
) -> String raise TargetReadHostFailure {
  guard value.string() else { raise invalid_target_read_inventory() }
  let text = value.text()
  guard text.length() > 0 && text.length() <= 512 else {
    raise invalid_target_read_inventory()
  }
  text
}

///|
fn freeze_target_read_inventory(targets : TargetReadHostValue) -> Unit {
  let pending = [targets]
  while pending.pop() is Some(value) {
    for item in value.object_values() {
      pending.push(item)
    }
    value.freeze()
  }
}

///|
fn bind_target_read_inventory(
  inventory : TargetReadHostValue,
  encode : (TargetReadHostValue) -> String,
) -> TargetReadInventory raise TargetReadHostFailure {
  let count = inventory.array_length()
  guard count > 0.0 && count <= 1000.0 else {
    raise invalid_target_read_inventory()
  }
  let wire = target_read_attempt(() => encode(inventory))
  guard @scalar.admit_utf8_length(wire, 256 * 1024) is Ok(_) else {
    raise invalid_target_read_inventory()
  }
  let snapshot = target_read_attempt(() => target_read_parse(wire))
  let indices : Map[(String, String), Int32] = Map([])
  let groups : Array[TargetReadInventoryGroup] = []
  for item in snapshot.values() {
    let tuple = item.field("readTuple")
    let connection = target_read_inventory_text(tuple.field("connection"))
    let resource = target_read_inventory_text(tuple.field("resource"))
    let operation = tuple.field("operation")
    let binding = item.field("physicalBinding")
    guard operation.string() &&
      operation.text() == "read" &&
      tuple.key_count() == 3 &&
      tuple.has_own("connection") &&
      tuple.has_own("resource") &&
      tuple.has_own("operation") &&
      binding.is_record() else {
      raise invalid_target_read_inventory()
    }
    target_read_inventory_text(binding.field("version")) |> ignore
    let key = (connection, resource)
    match indices.get(key) {
      Some(index) => groups[index].bindings.push(binding)
      None => {
        indices[key] = groups.length()
        groups.push({ tuple, bindings: [binding], })
      }
    }
  }
  let targets = target_read_erase(
    FixedArray::makei(groups.length(), index => {
      let group = groups[index]
      target_read_inventory_target(
        index,
        group.tuple,
        FixedArray::makei(group.bindings.length(), item => group.bindings[item]),
      )
    }),
  )
  freeze_target_read_inventory(targets)
  // Bind the retained values exactly. Opaque provider data is not a
  // configuration identity and its text and keys must not be normalized.
  let preimage = target_read_attempt(() => {
    encode(
      target_read_inventory_preimage(
        "actql-effect-target-read-inventory/0.1", targets,
      ),
    )
  })
  guard @sha.text_hex(preimage) is Ok(digest) else {
    raise invalid_target_read_inventory()
  }
  { targets, cid: "sha256:" + digest, }
}
