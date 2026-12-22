///|
#external
pub type JsEffectRecipeValue

///|
#external
pub type JsEffectRecipeHost

///|
extern "js" fn JsEffectRecipeHost::is_proxy(
  self : Self,
  value : JsEffectRecipeValue,
) -> Bool = "(host, value) => host.isProxy(value)"

///|
extern "js" fn JsEffectRecipeHost::is_async_function(
  self : Self,
  value : JsEffectRecipeValue,
) -> Bool = "(host, value) => host.isAsyncFunction(value)"

///|
extern "js" fn JsEffectRecipeHost::refuse(self : Self) -> JsEffectRecipeValue = "host => host.refuse()"

///|
extern "js" fn JsEffectRecipeValue::is_object(self : Self) -> Bool = "value => value !== null && typeof value === 'object'"

///|
extern "js" fn JsEffectRecipeValue::is_undefined(self : Self) -> Bool = "value => value === undefined"

///|
extern "js" fn JsEffectRecipeValue::is_function(self : Self) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn JsEffectRecipeValue::is_string(self : Self) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn JsEffectRecipeValue::is_boolean(self : Self) -> Bool = "value => typeof value === 'boolean'"

///|
extern "js" fn JsEffectRecipeValue::is_true(self : Self) -> Bool = "value => value === true"

///|
extern "js" fn JsEffectRecipeValue::is_nonnegative_bigint(self : Self) -> Bool = "value => typeof value === 'bigint' && value >= 0n"

///|
extern "js" fn JsEffectRecipeValue::is_safe_integer(self : Self) -> Bool = "Number.isSafeInteger"

///|
extern "js" fn JsEffectRecipeValue::string(self : Self) -> String = "value => value"

///|
extern "js" fn JsEffectRecipeValue::number(self : Self) -> Double = "value => value"

///|
extern "js" fn JsEffectRecipeValue::is_array(self : Self) -> Bool = "Array.isArray"

///|
extern "js" fn JsEffectRecipeValue::length(self : Self) -> Double = "value => value.length"

///|
extern "js" fn JsEffectRecipeValue::at(self : Self, index : Double) -> Self = "(value, index) => value[index]"

///|
extern "js" fn JsEffectRecipeValue::push(self : Self, value : Self) -> Unit = "(array, value) => { array.push(value) }"

///|
extern "js" fn JsEffectRecipeValue::property(self : Self, key : String) -> Self = "(value, key) => value[key]"

///|
extern "js" fn JsEffectRecipeValue::is_frozen(self : Self) -> Bool = "Object.isFrozen"

///|
extern "js" fn JsEffectRecipeValue::freeze(self : Self) -> Self = "Object.freeze"

///|
extern "js" fn JsEffectRecipeValue::descriptors(self : Self) -> Self = "Object.getOwnPropertyDescriptors"

///|
extern "js" fn JsEffectRecipeValue::key_count(self : Self) -> Double = "value => Reflect.ownKeys(value).length"

///|
extern "js" fn JsEffectRecipeValue::has(self : Self, key : String) -> Bool = "Object.hasOwn"

///|
extern "js" fn JsEffectRecipeValue::set(
  self : Self,
  key : String,
  value : Self,
) -> Unit = "(object, key, value) => { Object.defineProperty(object, key, { value, enumerable: true }) }"

///|
extern "js" fn JsEffectRecipeValue::empty_object() -> Self = "() => ({})"

///|
extern "js" fn JsEffectRecipeValue::empty_array() -> Self = "() => []"

///|
extern "js" fn JsEffectRecipeValue::undefined() -> Self = "() => undefined"

///|
extern "js" fn JsEffectRecipeValue::index_key(index : Double) -> String = "index => String(index)"

///|
extern "js" fn JsEffectRecipeValue::well_formed(self : Self) -> Bool = "value => value.isWellFormed()"

///|
priv suberror EffectRecipeAdmissionIssue {
  InvalidEffectRecipe
}

///|
fn require_effect_recipe(
  condition : Bool,
) -> Unit raise EffectRecipeAdmissionIssue {
  guard condition else { raise InvalidEffectRecipe }
}

///|
fn JsEffectRecipeHost::plain_object(
  self : Self,
  value : JsEffectRecipeValue,
) -> Bool {
  value.is_object() && !self.is_proxy(value)
}

///|
fn effect_recipe_fields(
  host : JsEffectRecipeHost,
  value : JsEffectRecipeValue,
  required : FixedArray[String],
  optional : FixedArray[String],
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  require_effect_recipe(host.plain_object(value) && value.is_frozen())
  let fields = value.descriptors()
  let mut count = required.length()
  for key in required {
    require_effect_recipe(fields.has(key) && fields.property(key).has("value"))
  }
  for key in optional {
    if fields.has(key) {
      require_effect_recipe(fields.property(key).has("value"))
      count += 1
    }
  }
  require_effect_recipe(fields.key_count() == count.to_double())
  fields
}

///|
fn JsEffectRecipeValue::field(self : Self, name : String) -> Self {
  if self.has(name) {
    self.property(name).property("value")
  } else {
    JsEffectRecipeValue::undefined()
  }
}

///|
fn effect_recipe_record(
  fields : FixedArray[(String, JsEffectRecipeValue)],
) -> JsEffectRecipeValue {
  let record = JsEffectRecipeValue::empty_object()
  for field in fields {
    if !field.1.is_undefined() {
      record.set(field.0, field.1)
    }
  }
  record.freeze()
}

///|
fn bounded_effect_recipe_array(
  value : JsEffectRecipeValue,
  min : Double,
  max : Double,
) -> Double raise EffectRecipeAdmissionIssue {
  require_effect_recipe(value.is_array())
  let length = value.length()
  require_effect_recipe(length >= min && length <= max)
  length
}

///|
fn admit_effect_recipe_dense_array(
  host : JsEffectRecipeHost,
  value : JsEffectRecipeValue,
  length : Double,
  admit : (JsEffectRecipeValue) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  require_effect_recipe(host.plain_object(value) && value.is_frozen())
  let descriptors = value.descriptors()
  require_effect_recipe(
    descriptors.key_count() == length + 1.0 &&
    descriptors.property("length").has("value"),
  )
  let result = JsEffectRecipeValue::empty_array()
  for index = 0.0; index < length; index = index + 1.0 {
    let key = JsEffectRecipeValue::index_key(index)
    require_effect_recipe(
      descriptors.has(key) && descriptors.property(key).has("value"),
    )
    result.push(admit(descriptors.field(key)))
  }
  result.freeze()
}

///|
fn admit_effect_recipe_operations(
  host : JsEffectRecipeHost,
  value : JsEffectRecipeValue,
  max : Double,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  let length = bounded_effect_recipe_array(value, 0.0, max)
  admit_effect_recipe_dense_array(host, value, length, fn(
    entry,
  ) raise EffectRecipeAdmissionIssue {
    let fields = effect_recipe_fields(host, entry, ["operation", "extent"], [])
    let operation = fields.field("operation")
    let extent = fields.field("extent")
    require_effect_recipe(
      operation.is_string() &&
      !operation.string().is_empty() &&
      host.plain_object(extent),
    )
    effect_recipe_record([("operation", operation), ("extent", extent)])
  })
}

///|
fn effect_recipe_positive_integer(value : JsEffectRecipeValue) -> Bool {
  value.is_safe_integer() && value.number() > 0.0
}

///|
fn effect_recipe_index(
  value : JsEffectRecipeValue,
  count : Double,
) -> Double raise EffectRecipeAdmissionIssue {
  require_effect_recipe(
    value.is_safe_integer() && value.number() >= 0.0 && value.number() < count,
  )
  // Use the original JS value in the result; normalize negative zero only for
  // index comparisons and table keys.
  if value.number() == 0.0 {
    0.0
  } else {
    value.number()
  }
}

///|
fn check_effect_recipe_callback(
  host : JsEffectRecipeHost,
  callback : JsEffectRecipeValue,
) -> Unit raise EffectRecipeAdmissionIssue {
  require_effect_recipe(
    callback.is_function() &&
    !host.is_proxy(callback) &&
    !host.is_async_function(callback),
  )
}

///|
priv struct AdmittedEffectConstruction {
  body : JsEffectRecipeValue
  index : Double
  has_input_extent : Bool
}

///|
fn admit_effect_recipe_construction(
  host : JsEffectRecipeHost,
  parent : JsEffectRecipeValue,
  name : String,
  count : Double,
  allow_input_extent : Bool,
) -> AdmittedEffectConstruction? raise EffectRecipeAdmissionIssue {
  guard parent.has(name) else { return None }
  let original = parent.field(name)
  let fields = effect_recipe_fields(
    host,
    original,
    ["operationIndex"],
    if allow_input_extent && original.has("inputExtent") {
      ["inputExtent"]
    } else {
      []
    },
  )
  let index = fields.field("operationIndex")
  let numeric_index = effect_recipe_index(index, count)
  let extent = fields.field("inputExtent")
  if !extent.is_undefined() {
    check_effect_recipe_callback(host, extent)
  }
  Some({
    body: effect_recipe_record([
      ("operationIndex", index),
      ("inputExtent", extent),
    ]),
    index: numeric_index,
    has_input_extent: !extent.is_undefined(),
  })
}

///|
fn effect_recipe_construction_body(
  construction : AdmittedEffectConstruction?,
) -> JsEffectRecipeValue {
  match construction {
    Some(value) => value.body
    None => JsEffectRecipeValue::undefined()
  }
}

///|
fn effect_recipe_matches_construction(
  index : Double,
  construction : AdmittedEffectConstruction?,
) -> Bool {
  match construction {
    Some(value) => index == value.index
    None => false
  }
}

///|
fn admit_effect_recipe_owned_construction(
  host : JsEffectRecipeHost,
  parent : JsEffectRecipeValue,
  name : String,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  guard parent.has(name) else { return JsEffectRecipeValue::undefined() }
  let fields = effect_recipe_fields(
    host,
    parent.field(name),
    ["receiver", "method", "capacity"],
    [],
  )
  let receiver = fields.field("receiver")
  let callback = fields.field("method")
  let capacity = fields.field("capacity")
  require_effect_recipe(host.plain_object(receiver))
  check_effect_recipe_callback(host, callback)
  require_effect_recipe(host.plain_object(capacity))
  effect_recipe_record([
    ("receiver", receiver),
    ("method", callback),
    ("capacity", capacity),
  ])
}

///|
fn admit_effect_recipe_saved_control(
  host : JsEffectRecipeHost,
  parent : JsEffectRecipeValue,
  controls : JsEffectRecipeValue,
  entry_limit : Double,
  response_limit : Double,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  guard parent.has("savedControlCodec") else {
    return JsEffectRecipeValue::undefined()
  }
  let fields = effect_recipe_fields(
    host,
    parent.field("savedControlCodec"),
    ["maxEntryBytes", "fallbackCapacity"],
    ["maxResponseBytes"],
  )
  let entry = fields.field("maxEntryBytes")
  let response = fields.field("maxResponseBytes")
  let capacity = fields.field("fallbackCapacity")
  require_effect_recipe(
    !controls.is_undefined() &&
    effect_recipe_positive_integer(entry) &&
    entry.number() <= entry_limit &&
    host.plain_object(capacity) &&
    (
      !fields.has("maxResponseBytes") ||
      (
        effect_recipe_positive_integer(response) &&
        response.number() <= response_limit
      )
    ),
  )
  effect_recipe_record([
    ("maxEntryBytes", entry),
    ("fallbackCapacity", capacity),
    ("maxResponseBytes", response),
  ])
}

///|
fn effect_recipe_credential_text(value : JsEffectRecipeValue) -> Bool {
  if !value.is_string() || !value.well_formed() {
    return false
  }
  let text = value.string()
  if text.is_empty() {
    return false
  }
  for character in text {
    if character.to_int() < 32 || character.to_int() == 127 {
      return false
    }
  }
  true
}

///|
fn reserve_effect_recipe_index(
  indexes : Set[String],
  prefix : String,
  construction : AdmittedEffectConstruction?,
) -> Unit {
  if construction is Some(value) {
    indexes.insert(prefix + JsEffectRecipeValue::index_key(value.index))
  }
}

///|
fn admit_effect_recipe_credentials(
  host : JsEffectRecipeHost,
  parent : JsEffectRecipeValue,
  max : Double,
  members : JsEffectRecipeValue,
  rows : JsEffectRecipeValue,
  request : AdmittedEffectConstruction?,
  finalization : AdmittedEffectConstruction?,
  capture : AdmittedEffectConstruction?,
  recovery : AdmittedEffectConstruction?,
  footprint : AdmittedEffectConstruction?,
  admitted : Array[AdmittedEffectCredential],
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  guard parent.has("credentialOperations") else {
    return JsEffectRecipeValue::undefined()
  }
  let value = parent.field("credentialOperations")
  let length = bounded_effect_recipe_array(
    value,
    1.0,
    if max < members.length() + rows.length() {
      max
    } else {
      members.length() + rows.length()
    },
  )
  let phases : Map[EffectCredentialPhase, Bool] = Map([])
  let slots : Set[(EffectCredentialPhase, String)] = Set([])
  let indexes : Set[String] = Set([])
  reserve_effect_recipe_index(indexes, "row:", request)
  reserve_effect_recipe_index(indexes, "row:", finalization)
  reserve_effect_recipe_index(indexes, "member:", capture)
  reserve_effect_recipe_index(indexes, "member:", recovery)
  reserve_effect_recipe_index(indexes, "member:", footprint)
  let mut write_absent : Double? = None
  let mut write_present : Double? = None
  let result = admit_effect_recipe_dense_array(host, value, length, fn(
    item,
  ) raise EffectRecipeAdmissionIssue {
    let entry = effect_recipe_fields(
      host,
      item,
      ["phase", "operationIndex", "maxRequestBytes", "maxResponseBytes"],
      [
        "maxTargetBytes", "perRow", "slot", "resource", "responseExtent", "discardResponseProjection",
      ],
    )
    let phase_value = entry.field("phase")
    guard phase_value.is_string() &&
      effect_credential_phase(phase_value.string()) is Some(phase) else {
      raise InvalidEffectRecipe
    }
    let describe = phase.is_describe()
    let target = phase.is_target()
    let slot = entry.field("slot")
    let resource = entry.field("resource")
    let named = !slot.is_undefined()
    let slot_name = if slot.is_string() { slot.string() } else { "" }
    let write_branch = phase is Write &&
      (slot_name == "absent" || slot_name == "present")
    let max_target = entry.field("maxTargetBytes")
    if entry.has("maxTargetBytes") {
      require_effect_recipe(
        (
          phase is Write ||
          (target && slot_name == "target" && resource.is_undefined())
        ) &&
        effect_recipe_positive_integer(max_target) &&
        max_target.number() <= 2147483647.0,
      )
    }
    if named {
      require_effect_recipe(
        (describe || target || write_branch) &&
        effect_recipe_credential_text(slot),
      )
    }
    if !resource.is_undefined() {
      require_effect_recipe(
        !write_branch && named && effect_recipe_credential_text(resource),
      )
    }
    let per_row_value = entry.field("perRow")
    require_effect_recipe(!entry.has("perRow") || per_row_value.is_boolean())
    let per_row = !entry.has("perRow") || per_row_value.is_true()
    let phase_slot = (phase, slot_name)
    require_effect_recipe(
      describe != per_row &&
      (match phases.get(phase) {
        Some(previously_named) => named && previously_named
        None => true
      }) &&
      !slots.contains(phase_slot),
    )
    let index_value = entry.field("operationIndex")
    let index = effect_recipe_index(
      index_value,
      if per_row {
        rows.length()
      } else {
        members.length()
      },
    )
    let index_key = (if per_row { "row:" } else { "member:" }) +
      JsEffectRecipeValue::index_key(index)
    let request_bytes = entry.field("maxRequestBytes")
    let response_bytes = entry.field("maxResponseBytes")
    require_effect_recipe(
      !indexes.contains(index_key) &&
      effect_recipe_positive_integer(request_bytes) &&
      effect_recipe_positive_integer(response_bytes),
    )
    let extent = entry.field("responseExtent")
    let discard = entry.field("discardResponseProjection")
    if !extent.is_undefined() {
      check_effect_recipe_callback(host, extent)
    }
    if !discard.is_undefined() {
      require_effect_recipe(discard.is_true() && !extent.is_undefined())
    }
    phases[phase] = named
    slots.insert(phase_slot)
    indexes.insert(index_key)
    if write_branch {
      if slot_name == "absent" {
        write_absent = Some(index)
      } else {
        write_present = Some(index)
      }
    }
    let projection = effect_recipe_record([
      ("phase", phase_value),
      ("operationIndex", index_value),
      ("maxRequestBytes", request_bytes),
      ("maxResponseBytes", response_bytes),
      ("maxTargetBytes", max_target),
      ("perRow", per_row_value),
      ("slot", slot),
      ("resource", resource),
      ("responseExtent", extent),
      ("discardResponseProjection", discard),
    ])
    let operations = if per_row { rows } else { members }
    admitted.push({
      phase,
      slot: if named {
        Some(slot_name)
      } else {
        None
      },
      resource: if resource.is_undefined() {
        None
      } else {
        Some(resource.string())
      },
      operation: operations.at(index).property("operation").string(),
      operation_index: index.to_int(),
      has_response_extent: !extent.is_undefined(),
      projection,
    })
    projection
  })
  match phases.get(Write) {
    None => raise InvalidEffectRecipe
    Some(false) => ()
    Some(true) => {
      guard (write_absent, write_present) is (Some(absent), Some(present)) else {
        raise InvalidEffectRecipe
      }
      require_effect_recipe(
        rows.at(absent).property("operation").string() !=
        rows.at(present).property("operation").string(),
      )
    }
  }
  result
}

///|
fn admit_effect_recipe_physical_write(
  host : JsEffectRecipeHost,
  parent : JsEffectRecipeValue,
  rows : Double,
  request : AdmittedEffectConstruction?,
  credentials : JsEffectRecipeValue,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  guard parent.has("physicalWrite") else {
    return JsEffectRecipeValue::undefined()
  }
  let original = parent.field("physicalWrite")
  let fields = effect_recipe_fields(
    host,
    original,
    ["operationIndex", "transferBytes"],
    if original.has("inputExtent") {
      ["inputExtent"]
    } else {
      []
    },
  )
  let index = fields.field("operationIndex")
  let bytes = fields.field("transferBytes")
  let extent = fields.field("inputExtent")
  let index_number = effect_recipe_index(index, rows)
  require_effect_recipe(
    credentials.is_undefined() &&
    !effect_recipe_matches_construction(index_number, request) &&
    bytes.is_nonnegative_bigint(),
  )
  if fields.has("inputExtent") {
    check_effect_recipe_callback(host, extent)
  }
  effect_recipe_record([
    ("operationIndex", index),
    ("transferBytes", bytes),
    ("inputExtent", extent),
  ])
}

///|
fn admit_effect_recipe_owned_reads(
  host : JsEffectRecipeHost,
  parent : JsEffectRecipeValue,
  rows : Double,
  request : AdmittedEffectConstruction?,
  finalization : AdmittedEffectConstruction?,
  physical : JsEffectRecipeValue,
  credentials : JsEffectRecipeValue,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  guard parent.has("ownedReadOperations") else {
    return JsEffectRecipeValue::undefined()
  }
  let values = parent.field("ownedReadOperations")
  let length = bounded_effect_recipe_array(values, 1.0, 3.0)
  require_effect_recipe(credentials.is_undefined())
  let phases : Set[EffectCredentialPhase] = Set([])
  let indexes : Set[Double] = Set([])
  if request is Some(value) {
    indexes.insert(value.index)
  }
  if finalization is Some(value) {
    indexes.insert(value.index)
  }
  if !physical.is_undefined() {
    indexes.insert(
      effect_recipe_index(physical.property("operationIndex"), rows),
    )
  }
  admit_effect_recipe_dense_array(host, values, length, fn(
    value,
  ) raise EffectRecipeAdmissionIssue {
    let fields = effect_recipe_fields(
      host,
      value,
      ["phase", "operationIndex"],
      [],
    )
    let phase = fields.field("phase")
    guard phase.is_string() &&
      effect_credential_phase(phase.string()) is Some(admitted_phase) &&
      admitted_phase.is_target() &&
      !phases.contains(admitted_phase) else {
      raise InvalidEffectRecipe
    }
    let index_value = fields.field("operationIndex")
    let index = effect_recipe_index(index_value, rows)
    require_effect_recipe(!indexes.contains(index))
    phases.insert(admitted_phase)
    indexes.insert(index)
    effect_recipe_record([("phase", phase), ("operationIndex", index_value)])
  })
}

///|
fn admit_installed_effect_recipe(
  recipe : JsEffectRecipeValue,
  maximum : JsEffectRecipeValue,
  entry_limit : Double,
  response_limit : Double,
  host : JsEffectRecipeHost,
) -> JsEffectRecipeValue raise EffectRecipeAdmissionIssue {
  if recipe.is_undefined() {
    return recipe
  }
  require_effect_recipe(
    host.plain_object(recipe) && effect_recipe_positive_integer(maximum),
  )
  let max = maximum.number()
  let fields = effect_recipe_fields(
    host,
    recipe,
    ["memberOperations", "rowOperations"],
    [
      "controlsPerRow", "savedControlCodec", "requestConstruction", "requestFinalization",
      "captureConstruction", "recoveryConstruction", "footprintConstruction", "grantConstruction",
      "projectConstruction", "credentialOperations", "ownedReadOperations", "physicalWrite",
    ],
  )
  let members = admit_effect_recipe_operations(
    host,
    fields.field("memberOperations"),
    max,
  )
  let rows = admit_effect_recipe_operations(
    host,
    fields.field("rowOperations"),
    max,
  )
  let controls = fields.field("controlsPerRow")
  require_effect_recipe(
    !fields.has("controlsPerRow") || host.plain_object(controls),
  )
  let codec = admit_effect_recipe_saved_control(
    host, fields, controls, entry_limit, response_limit,
  )
  let total = members.length() + rows.length()
  require_effect_recipe(total > 0.0 && total <= max)
  let request = admit_effect_recipe_construction(
    host,
    fields,
    "requestConstruction",
    rows.length(),
    true,
  )
  let finalization = admit_effect_recipe_construction(
    host,
    fields,
    "requestFinalization",
    rows.length(),
    false,
  )
  if finalization is Some(value) {
    require_effect_recipe(
      request is Some(_) &&
      !effect_recipe_matches_construction(value.index, request),
    )
  }
  let capture = admit_effect_recipe_construction(
    host,
    fields,
    "captureConstruction",
    members.length(),
    true,
  )
  let recovery = admit_effect_recipe_construction(
    host,
    fields,
    "recoveryConstruction",
    members.length(),
    true,
  )
  let footprint = admit_effect_recipe_construction(
    host,
    fields,
    "footprintConstruction",
    members.length(),
    true,
  )
  let grant = admit_effect_recipe_owned_construction(
    host, fields, "grantConstruction",
  )
  let project = admit_effect_recipe_owned_construction(
    host, fields, "projectConstruction",
  )
  if footprint is Some(value) {
    require_effect_recipe(
      !value.has_input_extent &&
      !effect_recipe_matches_construction(value.index, capture) &&
      !effect_recipe_matches_construction(value.index, recovery) &&
      members
      .at(value.index)
      .property("operation")
      .string()
      .has_suffix(".footprint"),
    )
  }
  if recovery is Some(value) {
    require_effect_recipe(
      capture is Some(_) &&
      !effect_recipe_matches_construction(value.index, capture),
    )
  }
  let admitted_credentials = []
  let credentials = admit_effect_recipe_credentials(
    host, fields, max, members, rows, request, finalization, capture, recovery, footprint,
    admitted_credentials,
  )
  let physical = admit_effect_recipe_physical_write(
    host,
    fields,
    rows.length(),
    request,
    credentials,
  )
  let reads = admit_effect_recipe_owned_reads(
    host,
    fields,
    rows.length(),
    request,
    finalization,
    physical,
    credentials,
  )
  let projection = effect_recipe_record([
    ("memberOperations", members),
    ("rowOperations", rows),
    ("ownedReadOperations", reads),
    ("controlsPerRow", controls),
    ("savedControlCodec", codec),
    ("requestConstruction", effect_recipe_construction_body(request)),
    ("requestFinalization", effect_recipe_construction_body(finalization)),
    ("captureConstruction", effect_recipe_construction_body(capture)),
    ("recoveryConstruction", effect_recipe_construction_body(recovery)),
    ("footprintConstruction", effect_recipe_construction_body(footprint)),
    ("grantConstruction", grant),
    ("projectConstruction", project),
    ("credentialOperations", credentials),
    ("physicalWrite", physical),
  ])
  let catalog_constructors : RegisteredCatalogConstructors? = match
    (capture, recovery, request) {
    (Some(capture), Some(recovery), Some(request)) if recovery.has_input_extent &&
      physical.is_undefined() =>
      Some({
        capture: members.at(capture.index).property("operation").string(),
        recovery: members.at(recovery.index).property("operation").string(),
        request: rows.at(request.index).property("operation").string(),
        finalized: finalization is Some(_),
      })
    _ => None
  }
  admitted_effect_recipe_result(projection, {
    credentials: admitted_credentials,
    catalog_constructors,
  })
}

///|
/// Admit the recipe before a capability or physical operation uses it. Node
/// supplies reflection facts and retains the original opaque extents and callbacks.
pub fn admit(
  recipe : JsEffectRecipeValue,
  maximum : JsEffectRecipeValue,
  entry_limit : Double,
  response_limit : Double,
  host : JsEffectRecipeHost,
) -> JsEffectRecipeValue {
  admit_installed_effect_recipe(
    recipe, maximum, entry_limit, response_limit, host,
  ) catch {
    InvalidEffectRecipe => host.refuse()
  }
}
