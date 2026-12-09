///|
extern "js" fn wire_function(value : WireValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn named_value(kind : String) -> WireValue = "kind => ({kind})"

///|
extern "js" fn wire_true(value : WireValue) -> Bool = "value => value === true"

///|
extern "js" fn snapshot_projection(
  snapshot : WireValue,
  problem : WireValue,
) -> WireValue = "(snapshot, snapshotProblem) => ({snapshot, snapshotProblem})"

///|
#export_name("projectOwnerSnapshot")
pub fn project_owner_snapshot(
  value : WireValue,
  limit : Int32,
  validate : (FixedArray[String], () -> Double, Int32, () -> Double) -> String,
  measure : () -> Double,
  capture : () -> WireValue,
) -> WireValue {
  let problem = validate(
    wire_object_keys(value),
    () => wire_number(wire_field(value, "revision")),
    limit,
    measure,
  )
  if problem == "" {
    snapshot_projection(capture(), missing_attachment())
  } else {
    snapshot_projection(missing_attachment(), named_value(problem))
  }
}

///|
#export_name("ownerDisclosure")
pub fn owner_disclosure(
  value : WireValue,
  cursor_keys : FixedArray[String],
  owner_key : (WireValue) -> String,
  select : (
    FixedArray[String],
    FixedArray[Int32],
    FixedArray[String],
    FixedArray[String],
  ) -> WireValue,
) -> WireValue {
  let kinds : Array[String] = []
  let dispositions : Array[Int32] = []
  let keys : Array[String] = []
  for record in wire_array(value) {
    let view = wire_field(record, "view")
    kinds.push(wire_string(wire_field(view, "owner")))
    dispositions.push(
      if wire_true(wire_field(record, "revoked")) {
        2
      } else if wire_undefined(wire_field(record, "source")) {
        1
      } else {
        0
      },
    )
    keys.push(
      if wire_string(wire_field(view, "kind")) == "observed" {
        owner_key(wire_field(view, "ownerRef"))
      } else {
        ""
      },
    )
  }
  select(
    FixedArray::from_array(kinds[:]),
    FixedArray::from_array(dispositions[:]),
    FixedArray::from_array(keys[:]),
    cursor_keys,
  )
}

///|
fn owner_wire_fields(value : WireValue, fields : FixedArray[String]) -> Bool {
  let actual = wire_object_keys(value)
  actual.length() == fields.length() &&
  actual.iter().all(key => fields.iter().any(field => field == key))
}

///|
#export_name("ownerHostKey")
pub fn owner_host_key(
  value : WireValue,
  admit : (WireValue) -> String,
) -> String {
  let fields : FixedArray[String] = ["kind", "scopeCid", "streamCid"]
  if owner_wire_fields(value, fields) &&
    fields.iter().all(key => wire_is_text(wire_field(value, key))) {
    admit(value)
  } else {
    ""
  }
}

///|
#export_name("validOwnerPosition")
pub fn valid_owner_position(
  value : WireValue,
  admit : (WireValue) -> Bool,
) -> Bool {
  owner_wire_fields(value, ["generation", "revision", "entryCid"]) &&
  wire_is_text(wire_field(value, "generation")) &&
  !wire_number(wire_field(value, "revision")).is_nan() &&
  wire_is_text(wire_field(value, "entryCid")) &&
  admit(value)
}

///|
#export_name("validOwnerHostCursors")
pub fn valid_owner_host_cursors(
  cursors : WireValue,
  owner_key : (WireValue) -> String,
) -> Bool {
  if wire_undefined(cursors) {
    return true
  }
  guard wire_is_array(cursors) else { return false }
  let cursors = wire_array(cursors)
  cursors.length() <= 5 &&
  cursors
  .iter()
  .all(cursor => {
    guard owner_wire_fields(cursor, ["owner", "value"]) &&
      owner_key(wire_field(cursor, "owner")) != "" else {
      return false
    }
    let value = wire_field(cursor, "value")
    wire_is_text(value) && wire_string(value).length() <= 8192
  })
}

///|
#export_name("prepareOwnerSources")
pub fn prepare_owner_sources(
  supplied : WireValue,
  codec_available : Bool,
  capture : (WireValue, Bool) -> WireValue,
  owner_key : (WireValue) -> String,
  sources_valid : (FixedArray[String], FixedArray[String], FixedArray[String]) -> Bool,
) -> WireValue {
  guard wire_is_array(supplied) else { return missing_attachment() }
  let sources = wire_array(supplied).map(source => {
    capture(source, wire_string(wire_field(source, "kind")) == "problem")
  })
  let kinds : Array[String] = []
  let keys : Array[String] = []
  let problems : Array[String] = []
  for source in sources {
    guard wire_function(wire_field(source, "authorize")) else {
      return missing_attachment()
    }
    if wire_string(wire_field(source, "kind")) == "problem" {
      kinds.push(wire_string(wire_field(source, "ownerKind")))
      keys.push("")
      problems.push(wire_string(wire_field(source, "problem")))
    } else {
      let history = wire_string(wire_field(source, "history"))
      guard wire_function(wire_field(source, "readSnapshot")) &&
        (
          history == "not_provided" ||
          (
            history == "formal" &&
            wire_function(wire_field(source, "readPage")) &&
            codec_available
          )
        ) else {
        return missing_attachment()
      }
      kinds.push("")
      keys.push(owner_key(wire_field(source, "owner")))
      problems.push("")
    }
  }
  if sources_valid(
      FixedArray::from_array(kinds[:]),
      FixedArray::from_array(keys[:]),
      FixedArray::from_array(problems[:]),
    ) {
    owner_source_array(sources)
  } else {
    missing_attachment()
  }
}

///|
extern "js" fn owner_source_array(values : FixedArray[WireValue]) -> WireValue = "values => values"

///|
extern "js" fn owner_null_value() -> WireValue = "() => null"

///|
extern "js" fn history_plan(
  history : WireValue,
  read : Bool,
  after : WireValue,
) -> WireValue = "(history, read, after) => ({history, read, after})"

///|
#export_name("planOwnerHistory")
pub fn plan_owner_history(
  formal : Bool,
  index : Int32,
  decode : () -> WireValue,
) -> WireValue {
  if index == -2 {
    return history_plan(
      named_value("cursor_mismatch"),
      false,
      owner_null_value(),
    )
  }
  if !formal {
    return history_plan(named_value("not_provided"), false, owner_null_value())
  }
  if index < 0 {
    return history_plan(named_value("not_provided"), true, owner_null_value())
  }
  let cursor = decode()
  let kind = wire_string(wire_field(cursor, "kind"))
  if kind == "matched" {
    history_plan(
      named_value("not_provided"),
      true,
      wire_field(cursor, "position"),
    )
  } else {
    history_plan(named_value(kind), false, owner_null_value())
  }
}

///|
extern "js" fn owner_history_result(
  history : WireValue,
  head : WireValue,
) -> WireValue = "(history, head) => ({history, head})"

///|
extern "js" fn owner_history_page(entries : WireValue) -> WireValue = "entries => ({kind: 'page', entries})"

///|
extern "js" fn set_owner_cursor(
  page : WireValue,
  owner : WireValue,
  value : WireValue,
) -> Unit = "(page, owner, value) => {page.cursor = {owner, value}}"

///|
#export_name("projectOwnerHistory")
pub fn project_owner_history(
  page : WireValue,
  owner : WireValue,
  problem : (String) -> Bool,
  project : () -> WireValue,
  sign_cursor : (WireValue) -> WireValue,
) -> WireValue {
  let kind = wire_string(optional_wire_field(page, "kind"))
  if problem(kind) {
    return owner_history_result(named_value(kind), missing_attachment())
  }
  let projection = project()
  let kind = wire_string(wire_field(projection, "kind"))
  if kind != "page" {
    return owner_history_result(named_value(kind), missing_attachment())
  }
  let history = owner_history_page(wire_field(projection, "entries"))
  let position = wire_field(projection, "position")
  if !wire_null(position) {
    set_owner_cursor(history, owner, sign_cursor(position))
  }
  owner_history_result(history, wire_field(projection, "head"))
}

///|
extern "js" fn wire_set(
  value : WireValue,
  key : String,
  data : WireValue,
) -> Unit = "(value, key, data) => {value[key] = data}"

///|
extern "js" fn wire_delete(value : WireValue, key : String) -> Unit = "(value, key) => {delete value[key]}"

///|
fn apply_owner_budget_drop(
  step : String,
  view : WireValue,
  vector : WireValue,
) -> Unit {
  match step {
    "drop_history" => {
      wire_set(view, "history", named_value("limit_exceeded"))
      wire_delete(vector, "historyHead")
    }
    "drop_snapshot" => {
      wire_delete(view, "snapshot")
      wire_set(view, "snapshotProblem", named_value("limit_exceeded"))
      wire_delete(vector, "snapshotCid")
    }
    _ => ()
  }
}

///|
extern "js" fn observed_owner_view(owner : WireValue) -> WireValue = "ownerRef => ({owner:ownerRef.kind, ownerRef, kind:'observed'})"

///|
extern "js" fn observed_owner_vector(owner : WireValue) -> WireValue = "owner => ({owner})"

///|
extern "js" fn observed_owner_record(
  view : WireValue,
  vector : WireValue,
) -> WireValue = "(view, vector) => ({view, vector})"

///|
#export_name("projectObservedOwner")
pub fn project_observed_owner(
  owner : WireValue,
  snapshot : WireValue,
  problem : WireValue,
  history : WireValue,
  head : WireValue,
  digest : () -> WireValue,
) -> WireValue {
  let view = observed_owner_view(owner)
  let vector = observed_owner_vector(owner)
  if wire_undefined(snapshot) {
    wire_set(view, "snapshotProblem", problem)
  } else {
    wire_set(view, "snapshot", snapshot)
    wire_set(vector, "snapshotCid", digest())
  }
  wire_set(view, "history", history)
  if !wire_undefined(head) {
    wire_set(vector, "historyHead", head)
  }
  observed_owner_record(view, vector)
}

///|
extern "js" fn unmatched_owner_cursors(
  indices : FixedArray[Int32],
) -> WireValue = "indices => indices.map(index => ({index, kind:'unavailable'}))"

///|
#export_name("setUnmatchedOwnerCursors")
pub fn set_unmatched_owner_cursors(
  envelope : WireValue,
  indices : FixedArray[Int32],
) -> Unit {
  if indices.length() == 0 {
    wire_delete(envelope, "unmatchedCursors")
  } else {
    wire_set(envelope, "unmatchedCursors", unmatched_owner_cursors(indices))
  }
}

///|
#export_name("fitOwnerProjection")
pub fn fit_owner_projection(
  view : WireValue,
  vector : WireValue,
  slot_bytes : Int32,
  fit : (Int32, Bool, Bool, (String) -> Double) -> Bool,
  measure : () -> Double,
  append_view : () -> Unit,
  append_vector : () -> Unit,
) -> Bool {
  if wire_string(wire_field(view, "kind")) == "unavailable" {
    append_view()
    return true
  }
  let has_history = wire_string(wire_field(wire_field(view, "history"), "kind")) ==
    "page"
  let has_snapshot = !wire_undefined(wire_field(view, "snapshot"))
  guard fit(slot_bytes, has_history, has_snapshot, step => {
    apply_owner_budget_drop(step, view, vector)
    measure()
  }) else {
    return false
  }
  append_view()
  append_vector()
  true
}

///|
#export_name("ownerCursorTime")
pub fn owner_cursor_time(expires_at : Double, now : () -> Double) -> String {
  if expires_at < 0.0 {
    "cursor_mismatch"
  } else if now() >= expires_at {
    "cursor_expired"
  } else {
    "matched"
  }
}

///|
#export_name("validOwnerCursorClock")
pub fn valid_owner_cursor_clock(value : WireValue) -> Bool {
  @policy.valid_wait_revision(wire_number(value))
}

///|
#export_name("ownerCursorExpiry")
pub fn owner_cursor_expiry(now : Double, max_age : Double) -> Double {
  let expiry = now + max_age
  if @policy.valid_wait_revision(expiry) {
    expiry
  } else {
    -1.0
  }
}
