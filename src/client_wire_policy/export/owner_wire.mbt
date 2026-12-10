///|
extern "js" fn wire_array(value : WireValue) -> FixedArray[WireValue] = "value => value"

///|
extern "js" fn wire_is_array(value : WireValue) -> Bool = "value => Array.isArray(value)"

///|
extern "js" fn wire_string(value : WireValue) -> String = "value => typeof value === 'string' ? value : ''"

///|
extern "js" fn wire_is_text(value : WireValue) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn wire_number(value : WireValue) -> Double = "value => typeof value === 'number' ? value : NaN"

///|
extern "js" fn wire_null(value : WireValue) -> Bool = "value => value === null"

///|
extern "js" fn wire_has(value : WireValue, field : String) -> Bool = "(value, field) => Object.hasOwn(value, field)"

///|
extern "js" fn wire_object_keys(value : WireValue) -> FixedArray[String] = "value => value !== null && typeof value === 'object' && !Array.isArray(value) ? Object.keys(value) : []"

///|
#derive(Eq)
struct OwnerIdentity {
  kind : String
  scope : String
  stream : String
}

///|
fn owner_identity(owner : WireValue) -> OwnerIdentity {
  {
    kind: wire_string(wire_field(owner, "kind")),
    scope: wire_string(wire_field(owner, "scopeCid")),
    stream: wire_string(wire_field(owner, "streamCid")),
  }
}

///|
fn owner_limits(entries : Double, bytes : Double) -> Bool {
  @policy.valid_wait_revision(entries) &&
  entries >= 1.0 &&
  entries <= OWNER_MAX_ENTRIES &&
  @policy.valid_wait_revision(bytes) &&
  bytes >= 1024.0 &&
  bytes <= OWNER_MAX_WIRE_BYTES
}

///|
const OWNER_MAX_ENTRIES : Double = 1000.0

///|
const OWNER_MAX_WIRE_BYTES : Double = 65536.0

///|
extern "js" fn owner_limit_object(
  entries : Double,
  bytes : Double,
) -> WireValue = "(maxEntries, maxWireBytes) => Object.freeze({maxEntries, maxWireBytes})"

///|
#export_name("ownerWireLimits")
pub fn owner_wire_limits() -> WireValue {
  owner_limit_object(OWNER_MAX_ENTRIES, OWNER_MAX_WIRE_BYTES)
}

///|
extern "js" fn owner_request_defaults(
  cursors : WireValue,
  entries : WireValue,
  bytes : WireValue,
) -> WireValue = "(cursors, maxEntries, maxWireBytes) => ({cursors, maxEntries, maxWireBytes})"

///|
extern "js" fn wire_number_value(value : Double) -> WireValue = "value => value"

///|
#export_name("defaultOwnerWireRequest")
pub fn default_owner_wire_request(
  cursors : WireValue,
  entries : WireValue,
  bytes : WireValue,
) -> WireValue {
  owner_request_defaults(
    if wire_undefined(cursors) {
      owner_source_array([])
    } else {
      cursors
    },
    if wire_undefined(entries) {
      wire_number_value(100.0)
    } else {
      entries
    },
    if wire_undefined(bytes) {
      wire_number_value(OWNER_MAX_WIRE_BYTES)
    } else {
      bytes
    },
  )
}

///|
#export_name("validOwnerWireRequest")
pub fn valid_owner_wire_request(
  body : WireValue,
  cursor_shape : (WireValue) -> Bool,
) -> Bool {
  let cursors = wire_field(body, "cursors")
  guard wire_is_array(cursors) else { return false }
  let cursors = wire_array(cursors)
  guard cursors.length() <= 5 && cursors.iter().all(cursor_shape) else {
    return false
  }
  let keys : Array[OwnerIdentity] = []
  for cursor in cursors {
    let owner = owner_identity(wire_field(cursor, "owner"))
    guard !keys.contains(owner) else { return false }
    keys.push(owner)
  }
  owner_limits(
    wire_number(wire_field(body, "maxEntries")),
    wire_number(wire_field(body, "maxWireBytes")),
  )
}

///|
#export_name("validOwnerWireReply")
pub fn valid_owner_wire_reply(
  value : WireValue,
  reference : WireValue,
  limits : WireValue,
  ref_shape : (WireValue) -> Bool,
  measure : (WireValue, Double) -> Bool,
  view_shape : (WireValue) -> Bool,
) -> Bool {
  guard ref_shape(reference) else { return false }
  let entries = wire_number(wire_field(limits, "maxEntries"))
  let bytes = wire_number(wire_field(limits, "maxWireBytes"))
  guard owner_limits(entries, bytes) &&
    measure(value, bytes) &&
    view_shape(value) &&
    run_reference_facts(wire_field(value, "ref")) ==
    run_reference_facts(reference) else {
    return false
  }
  let unmatched = wire_field(value, "unmatchedCursors")
  if !wire_undefined(unmatched) {
    let cursors = wire_field(limits, "cursors")
    let indices : Array[Double] = []
    for cursor in wire_array(unmatched) {
      let index = wire_number(wire_field(cursor, "index"))
      guard !indices.contains(index) &&
        (
          wire_undefined(cursors) ||
          index < wire_array(cursors).length().to_double()
        ) else {
        return false
      }
      indices.push(index)
    }
  }
  let vectors : Array[(OwnerIdentity, WireValue)] = []
  for vector in wire_array(wire_field(value, "revisionVector")) {
    let key = owner_identity(wire_field(vector, "owner"))
    guard !vectors.iter().any(entry => entry.0 == key) else { return false }
    vectors.push((key, vector))
  }
  let seen : Array[OwnerIdentity] = []
  for view in wire_array(wire_field(value, "owners")) {
    if wire_string(wire_field(view, "kind")) == "unavailable" {
      continue
    }
    let key = owner_identity(wire_field(view, "ownerRef"))
    guard wire_string(wire_field(view, "owner")) == key.kind &&
      !seen.contains(key) &&
      vectors.iter().find_first(entry => entry.0 == key) is Some((_, vector)) &&
      wire_has(view, "snapshot") == wire_has(vector, "snapshotCid") else {
      return false
    }
    seen.push(key)
    guard valid_owner_view_history(
      wire_field(view, "history"),
      vector,
      key,
      entries,
    ) else {
      return false
    }
  }
  seen.length() == vectors.length()
}

///|
fn valid_owner_view_history(
  history : WireValue,
  vector : WireValue,
  key : OwnerIdentity,
  max_entries : Double,
) -> Bool {
  if wire_string(wire_field(history, "kind")) != "page" {
    return !wire_has(vector, "historyHead")
  }
  let entries = wire_array(wire_field(history, "entries"))
  let cursor = wire_field(history, "cursor")
  guard wire_has(vector, "historyHead") &&
    entries.length().to_double() <= max_entries &&
    (
      wire_undefined(cursor) ||
      owner_identity(wire_field(cursor, "owner")) == key
    ) else {
    return false
  }
  let head = wire_field(vector, "historyHead")
  if wire_null(head) {
    return entries.length() == 0 && wire_undefined(cursor)
  }
  guard !wire_undefined(cursor) else { return false }
  let head_revision = wire_number(wire_field(head, "revision"))
  let mut previous = None
  for entry in entries {
    let revision = wire_number(wire_field(entry, "revision"))
    let cid = wire_field(entry, "entryCid")
    guard !(previous is Some(prior) && revision != prior + 1.0) &&
      revision <= head_revision &&
      (
        revision != head_revision ||
        wire_equal(cid, wire_field(head, "entryCid"))
      ) &&
      (revision != 1.0 || wire_equal(cid, wire_field(head, "generation"))) else {
      return false
    }
    previous = Some(revision)
  }
  true
}

///|
extern "js" fn make_snapshot_check(
  reference : WireValue,
  owner : WireValue,
  snapshot : WireValue,
  expected : WireValue,
) -> WireValue = "(ref, owner, snapshot, expected) => ({expected, claim: {version: 'actql-owner-snapshot/0.1', ref, owner, snapshot}})"

///|
#export_name("ownerSnapshotMatches")
pub fn owner_snapshot_matches(computed : String, expected : String) -> Bool {
  computed == expected
}

///|
#export_name("ownerSnapshotChecks")
pub fn owner_snapshot_checks(
  value : WireValue,
  reference : WireValue,
) -> FixedArray[WireValue] {
  let snapshots : Array[(OwnerIdentity, WireValue)] = []
  for view in wire_array(wire_field(value, "owners")) {
    if wire_string(wire_field(view, "kind")) == "observed" {
      snapshots.push(
        (
          owner_identity(wire_field(view, "ownerRef")),
          wire_field(view, "snapshot"),
        ),
      )
    }
  }
  let checks : Array[WireValue] = []
  for vector in wire_array(wire_field(value, "revisionVector")) {
    let expected = wire_field(vector, "snapshotCid")
    if !wire_undefined(expected) {
      let owner = wire_field(vector, "owner")
      let key = owner_identity(owner)
      guard snapshots.rev_iter().find_first(entry => entry.0 == key)
        is Some((_, snapshot)) else {
        // The caller admits a complete correlation before requesting checks.
        abort("Owner snapshot missing from the admitted projection")
      }
      checks.push(make_snapshot_check(reference, owner, snapshot, expected))
    }
  }
  FixedArray::from_array(checks[:])
}
