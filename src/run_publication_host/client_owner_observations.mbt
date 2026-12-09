///|
fn owner_observation_json(wire : String) -> Json {
  @json.parse(wire) catch {
    _ => Json::null()
  }
}

///|
fn owner_observation_field(value : Json, key : String) -> Json {
  owner_observation_get(value, key).unwrap_or(Json::null())
}

///|
fn owner_observation_get(value : Json, key : String) -> Json? {
  match value {
    Object(fields) => fields.get(key)
    _ => None
  }
}

///|
fn client_owner_observation_kind(kind : String) -> Bool {
  match kind {
    "run" | "effect" | "publication" | "delivery" | "site" => true
    _ => false
  }
}

///|
pub fn client_owner_observation_key(wire : String) -> String {
  match owner_observation_json(wire) {
    Object(fields) if fields.length() == 3 =>
      match
        (fields.get("kind"), fields.get("scopeCid"), fields.get("streamCid")) {
        (Some(String(kind)), Some(String(scope)), Some(String(stream))) if client_owner_observation_kind(
            kind,
          ) &&
          valid_client_request_cid(scope) &&
          valid_client_request_cid(stream) => kind + ":" + scope + ":" + stream
        _ => ""
      }
    _ => ""
  }
}

///|
pub fn client_owner_observation_sources_valid(
  kinds : FixedArray[String],
  keys : FixedArray[String],
  problems : FixedArray[String],
) -> Bool {
  if keys.length() > 5 {
    return false
  }
  let seen : Set[String] = Set([])
  for index, key in keys {
    if kinds[index] != "" {
      guard client_owner_observation_kind(kinds[index]) else { return false }
      match problems[index] {
        "acquisition_failed"
        | "limit_exceeded"
        | "history_unrecoverable"
        | "cursor_mismatch" => ()
        _ => return false
      }
    } else {
      guard key != "" && !seen.contains(key) else { return false }
      seen.insert(key)
    }
  }
  true
}

///|
pub fn client_owner_observation_match_cursor(
  keys : FixedArray[String],
  owner : String,
  formal : Bool,
) -> Int32 {
  let mut selected = -1
  for index, key in keys {
    if key == owner {
      if !formal || selected >= 0 {
        return -2
      }
      selected = index
    }
  }
  selected
}

///|
pub fn client_owner_observation_history_problem(kind : String) -> Bool {
  match kind {
    "retention_expired"
    | "history_unrecoverable"
    | "cursor_mismatch"
    | "cursor_expired"
    | "limit_exceeded" => true
    _ => false
  }
}

///|
fn owner_history_revision(value : Json) -> Int64? {
  match value {
    Number(value, ..) if value > 0.0 &&
      value <= 9007199254740991.0 &&
      value == value.to_int64().to_double() => Some(value.to_int64())
    _ => None
  }
}

///|
priv struct OwnerHistoryHead {
  revision : Int64
  entry_cid : String
}

///|
fn owner_history_head(value : Json) -> OwnerHistoryHead? {
  guard owner_history_revision(owner_observation_field(value, "revision"))
    is Some(revision) else {
    return None
  }
  guard owner_observation_field(value, "entryCid") is String(entry_cid) else {
    return None
  }
  guard valid_client_request_cid(entry_cid) else { return None }
  Some({ revision, entry_cid, })
}

///|
pub fn client_owner_observation_position_valid(wire : String) -> Bool {
  let value = owner_observation_json(wire)
  guard value is Object(fields) && fields.length() == 3 else { return false }
  guard owner_observation_field(value, "generation") is String(generation) else {
    return false
  }
  valid_client_request_cid(generation) && owner_history_head(value) is Some(_)
}

///|
fn owner_history_position(generation : String, head : OwnerHistoryHead) -> Json {
  {
    "generation": generation,
    "revision": head.revision.to_double(),
    "entryCid": head.entry_cid,
  }
}

///|
fn owner_history_page(page : Json, after : Json, max_entries : Int32) -> Json? {
  guard owner_observation_field(page, "kind") is String("page") else {
    return None
  }
  guard owner_observation_get(page, "head") is Some(head) else { return None }
  guard owner_observation_get(page, "generation") is Some(generation) else {
    return None
  }
  guard owner_observation_field(page, "entries") is Array(rows) else {
    return None
  }
  guard rows.length() <= max_entries else { return None }
  if head is Null {
    guard generation is Null && rows.is_empty() && after is Null else {
      return None
    }
    return Some({
      "kind": "page",
      "entries": ([] : Array[Json]),
      "position": Json::null(),
      "head": Json::null(),
    })
  }
  guard head is Object(head_fields) else { return None }
  guard head_fields.length() == 2 else { return None }
  guard owner_history_head(head) is Some(head) else { return None }
  guard generation is String(generation_cid) else { return None }
  guard valid_client_request_cid(generation_cid) else { return None }
  let mut revision = 0L
  let mut position = after
  if !(after is Null) {
    guard owner_history_head(after) is Some(anchor) else { return None }
    guard owner_observation_field(after, "generation") == generation else {
      return None
    }
    guard owner_history_head(owner_observation_field(page, "previous"))
      is Some(previous) else {
      return None
    }
    guard anchor.revision == previous.revision &&
      anchor.entry_cid == previous.entry_cid else {
      return None
    }
    revision = anchor.revision
  }
  let entries : Array[Json] = []
  for row in rows {
    guard owner_history_head(row) is Some(entry) else { return None }
    guard entry.revision == revision + 1L &&
      entry.revision <= head.revision &&
      (entry.revision != head.revision || entry.entry_cid == head.entry_cid) &&
      (entry.revision != 1L || entry.entry_cid == generation_cid) else {
      return None
    }
    guard owner_observation_field(row, "entryJson") is String(entry_wire) else {
      return None
    }
    let state = owner_observation_field(
      owner_observation_json(entry_wire),
      "state",
    )
    guard state
      is String(
        "prepared"
        | "dispatching"
        | "applied"
        | "accepted"
        | "failed"
        | "unknown",
      ) else {
      return None
    }
    entries.push({
      "revision": entry.revision.to_double(),
      "entryCid": entry.entry_cid,
      "state": state,
    })
    revision = entry.revision
    position = owner_history_position(generation_cid, entry)
  }
  guard !rows.is_empty() || revision == head.revision else { return None }
  Some({
    "kind": "page",
    "entries": entries,
    "position": position,
    "head": owner_history_position(generation_cid, head),
  })
}

///|
pub fn client_owner_observation_history(
  page_wire : String,
  after_wire : String,
  max_entries : Int32,
  max_wire_bytes : Int32,
) -> String {
  let page : Json = if @utf8.encode(page_wire).length() > max_wire_bytes {
    { "kind": "limit_exceeded" }
  } else {
    owner_history_page(
      owner_observation_json(page_wire),
      owner_observation_json(after_wire),
      max_entries,
    ).unwrap_or({ "kind": "acquisition_failed" })
  }
  page.stringify()
}

///|
/// Disposition 0 keeps the observation, 1 records a generic unavailable
/// observation, and 2 replaces a revoked observation after acquisition.
/// Only the kept Owner keys participate in cursor disclosure.
pub fn client_owner_observation_disclose(
  kinds : FixedArray[String],
  dispositions : FixedArray[Int32],
  keys : FixedArray[String],
  cursor_keys : FixedArray[String],
) -> String {
  let selected : Array[Int32] = []
  let generic : Set[String] = Set([])
  let disclosed : Set[String] = Set([])
  for index, kind in kinds {
    match dispositions[index] {
      0 => {
        selected.push(index)
        if keys[index] != "" {
          disclosed.insert(keys[index])
        }
      }
      1 =>
        if !generic.contains(kind) {
          generic.insert(kind)
          selected.push(index)
        }
      _ => ()
    }
  }
  for index, kind in kinds {
    if dispositions[index] == 2 && !generic.contains(kind) {
      generic.insert(kind)
      selected.push(index)
    }
  }
  let unmatched : Array[Int32] = []
  for index, key in cursor_keys {
    if !disclosed.contains(key) {
      unmatched.push(index)
    }
  }
  ({ "selected": selected, "unmatched": unmatched } : Json).stringify()
}

///|
pub fn client_owner_observation_acquisition_bytes(
  limit : Int32,
  envelope_bytes : Int32,
) -> Int32 {
  let remaining = limit - envelope_bytes - 2 * 5
  if remaining < 256 {
    0
  } else {
    remaining
  }
}

///|
pub fn client_owner_observation_slot_bytes(
  limit : Int32,
  base_bytes : Int32,
  owners : Int32,
) -> Int32 {
  let bytes = limit - base_bytes - 2 * owners
  let count = Int32::max(1, owners)
  // Floor rather than truncate when the envelope is already over budget.
  if bytes < 0 {
    (bytes - count + 1) / count
  } else {
    bytes / count
  }
}

///|
/// Candidate 0 is the full projection. The next candidates drop a page and
/// then a snapshot, when present. Measure only until one fits.
pub fn client_owner_observation_fit(
  slot_bytes : Int32,
  candidates : Int32,
  measure : (Int32) -> Int32,
) -> Int32 {
  for index = 0; index < candidates; index = index + 1 {
    if measure(index) <= slot_bytes {
      return index
    }
  }
  -1
}

///|
pub fn client_owner_observation_snapshot_cid(canonical_wire : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(canonical_wire))
}
