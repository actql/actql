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
  owner_observation_key(owner_observation_json(wire))
}

///|
fn owner_observation_key(owner : Json) -> String {
  match owner {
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
  owner_observation_position_valid(owner_observation_json(wire))
}

///|
fn owner_observation_position_valid(value : Json) -> Bool {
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
fn owner_observation_whole(
  value : Double,
  minimum : Double,
  maximum : Double,
) -> Bool {
  value >= minimum && value <= maximum && value == value.to_int64().to_double()
}

///|
pub fn client_owner_observation_limits(
  installed_entries : Double,
  installed_bytes : Double,
  requested_entries : Double,
  requested_bytes : Double,
) -> FixedArray[Int32] {
  guard owner_observation_whole(installed_entries, 1.0, 1000.0) &&
    owner_observation_whole(installed_bytes, 1024.0, 65536.0) else {
    return []
  }
  let entries = if requested_entries >= installed_entries {
    installed_entries
  } else {
    requested_entries
  }
  let bytes = if requested_bytes >= installed_bytes {
    installed_bytes
  } else {
    requested_bytes
  }
  guard owner_observation_whole(entries, 1.0, installed_entries) &&
    owner_observation_whole(bytes, 1024.0, installed_bytes) else {
    return []
  }
  [entries.to_int(), bytes.to_int()]
}

///|
pub fn client_owner_observation_snapshot_problem(
  fields : FixedArray[String],
  revision : () -> Double,
  limit : Int32,
  measure : () -> Double,
) -> String {
  let valid = match fields.length() {
    1 => fields[0] == "value"
    2 =>
      (
        (fields[0] == "value" && fields[1] == "revision") ||
        (fields[0] == "revision" && fields[1] == "value")
      ) &&
      owner_observation_whole(revision(), 0.0, 9007199254740991.0)
    _ => false
  }
  if !valid {
    "acquisition_failed"
  } else if measure() > limit.to_double() {
    "limit_exceeded"
  } else {
    ""
  }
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
/// Measure the intact projection, then remove a history page and finally a
/// snapshot, when present. Each operation updates the last measured projection.
pub fn client_owner_observation_fit(
  slot_bytes : Int32,
  has_history : Bool,
  has_snapshot : Bool,
  measure : (String) -> Double,
) -> Bool {
  let limit = slot_bytes.to_double()
  measure("full") <= limit ||
  (has_history && measure("drop_history") <= limit) ||
  (has_snapshot && measure("drop_snapshot") <= limit)
}

///|
pub fn client_owner_observation_snapshot_cid(canonical_wire : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(canonical_wire))
}

///|
/// The Host passes the already verified claim wire and its admitted Run scope.
/// Return a negative value on mismatch without requiring a clock read.
pub fn client_owner_observation_cursor_expiry(
  wire : String,
  domain : String,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  owner_key : String,
) -> Double {
  let claim = owner_observation_json(wire)
  guard claim is Object(fields) && fields.length() == 5 else { return -1.0 }
  guard owner_observation_field(claim, "version") == Json::string(domain) else {
    return -1.0
  }
  guard owner_observation_field(claim, "expiresAt") is Number(expires, ..) &&
    expires >= 0.0 &&
    expires <= 9007199254740991.0 &&
    expires == expires.to_int64().to_double() else {
    return -1.0
  }
  let run_ref = owner_observation_field(claim, "ref")
  guard owner_observation_field(run_ref, "namespaceId") ==
    Json::string(namespace_id) &&
    owner_observation_field(run_ref, "authorityScopeCid") ==
    Json::string(authority_scope_cid) &&
    owner_observation_field(run_ref, "runDefinitionCid") ==
    Json::string(run_definition_cid) &&
    owner_observation_key(owner_observation_field(claim, "owner")) == owner_key &&
    owner_observation_position_valid(owner_observation_field(claim, "position")) else {
    return -1.0
  }
  expires
}

///|
pub(all) struct ClientEffectOwnerStream {
  scope_cid : String
  stream_cid : String
  entries : Array[@effect.EffectLedgerEntry]
}

///|
pub(all) struct ClientEffectOwnerInventory {
  streams : FixedArray[ClientEffectOwnerStream]
  limited : Bool
}

///|
pub fn client_effect_owner_inventory(
  entries : ArrayView[@effect.EffectLedgerEntry],
  max_wire_bytes : Int32,
) -> ClientEffectOwnerInventory {
  let streams : Map[String, ClientEffectOwnerStream] = Map([])
  for entry in entries {
    let locator = entry.logical_item_locator_cid
    match streams.get(locator) {
      Some(stream) => stream.entries.push(entry)
      None =>
        streams[locator] = {
          scope_cid: entry.logical_request_scope_cid,
          stream_cid: locator,
          entries: [entry],
        }
    }
  }
  let ordered = streams.keys().collect()
  ordered.sort()
  let selected = Array(capacity=3)
  let mut available = max_wire_bytes
  for locator in ordered[:Int32::min(3, ordered.length())] {
    let stream = streams[locator]
    let head = stream.entries[stream.entries.length() - 1]
    guard client_effect_observation_wire_bytes(head.wire, available)
      is Some(bytes) else {
      return { streams: [], limited: true, }
    }
    available -= bytes
    selected.push(stream)
  }
  { streams: FixedArray::from_array(selected), limited: ordered.length() > 3, }
}

///|
pub fn ClientEffectOwnerStream::snapshot(self : Self) -> Json {
  let revision = self.entries.length()
  let state = match self.entries[revision - 1].state {
    @effect.Prepared => "prepared"
    @effect.Dispatching => "dispatching"
    @effect.Applied => "applied"
    @effect.Accepted => "accepted"
    @effect.Failed => "failed"
    @effect.Unknown => "unknown"
  }
  { "revision": revision, "value": { "state": state } }
}

///|
pub fn ClientEffectOwnerStream::history(
  stream : Self,
  previous : Json,
  max_entries : Int32,
  max_wire_bytes : Int32,
) -> Json {
  let revision = stream.entries.length()
  let generation = stream.entries[0].cid
  let start = match previous {
    Null => 0
    _ => {
      guard owner_history_head(previous) is Some(anchor) else {
        return { "kind": "cursor_mismatch" }
      }
      let position = anchor.revision
      guard owner_observation_field(previous, "generation") ==
        Json::string(generation) &&
        position > 0 &&
        position <= revision.to_int64() &&
        stream.entries[position.to_int() - 1].cid == anchor.entry_cid else {
        return { "kind": "cursor_mismatch" }
      }
      position.to_int()
    }
  }
  let mut available = max_wire_bytes
  if start > 0 {
    guard client_effect_observation_wire_bytes(
        stream.entries[start - 1].wire,
        available,
      )
      is Some(bytes) else {
      return { "kind": "limit_exceeded" }
    }
    available -= bytes
  }
  let count = Int32::min(revision - start, max_entries)
  let entries : Array[Json] = Array(capacity=count)
  for offset in 0..<count {
    let index = start + offset
    let entry = stream.entries[index]
    guard client_effect_observation_wire_bytes(entry.wire, available)
      is Some(bytes) else {
      return { "kind": "limit_exceeded" }
    }
    available -= bytes
    entries.push({
      "revision": index + 1,
      "entryCid": entry.cid,
      "entryJson": entry.wire,
    })
  }
  {
    "kind": "page",
    "generation": generation,
    "head": {
      "revision": revision,
      "entryCid": stream.entries[revision - 1].cid,
    },
    "previous": previous,
    "entries": entries,
  }
}

///|
const SAVED_OWNER_CURSOR_DOMAIN : String = "actql-owner-observation-cursor/0.1"

///|
pub(all) struct ClientSavedOwnerCursorKey {
  sign : (Bytes) -> String?
  verify : (Bytes, String) -> Bool
}

///|
fn signed_saved_owner_position(
  token : String,
  run_ref : Json,
  owner_key : String,
  now : Double,
  key : ClientSavedOwnerCursorKey,
) -> Result[Json, String] {
  guard token.length() <= 8192 && token.split(".").collect() is [body, seal] else {
    return Err("cursor_mismatch")
  }
  let bytes = @base64.decode(body, url_safe=true) catch {
    _ => return Err("cursor_mismatch")
  }
  let claim = @utf8.decode(bytes) catch { _ => return Err("cursor_mismatch") }
  guard @base64.encode(bytes, padding=false, url_safe=true) == body.to_owned() &&
    (key.verify)(bytes, seal.to_owned()) &&
    run_ref is Object(ref_fields) &&
    ref_fields.get("namespaceId") is Some(String(namespace_id)) &&
    ref_fields.get("authorityScopeCid") is Some(String(scope)) &&
    ref_fields.get("runDefinitionCid") is Some(String(run)) else {
    return Err("cursor_mismatch")
  }
  let expiry = client_owner_observation_cursor_expiry(
    claim,
    SAVED_OWNER_CURSOR_DOMAIN,
    namespace_id,
    scope,
    run,
    owner_key,
  )
  if expiry < 0.0 {
    Err("cursor_mismatch")
  } else if expiry <= now {
    Err("cursor_expired")
  } else {
    Ok(owner_observation_field(owner_observation_json(claim), "position"))
  }
}

///|
fn saved_effect_owner_history(
  stream : ClientEffectOwnerStream,
  owner : Json,
  run_ref : Json,
  cursor_keys : FixedArray[String],
  cursors : Array[Json],
  max_entries : Int32,
  available : Int32,
  now : Double,
  key : ClientSavedOwnerCursorKey?,
) -> Result[(Json, Json?), String] {
  let owner_key = owner_observation_key(owner)
  let index = client_owner_observation_match_cursor(
    cursor_keys,
    owner_key,
    key is Some(_),
  )
  guard index != -2 else { return Ok(({ "kind": "cursor_mismatch" }, None)) }
  guard key is Some(key) else { return Ok(({ "kind": "not_provided" }, None)) }
  let after = if index >= 0 {
    guard owner_observation_field(cursors[index], "value") is String(token) else {
      return Ok(({ "kind": "cursor_mismatch" }, None))
    }
    match signed_saved_owner_position(token, run_ref, owner_key, now, key) {
      Ok(value) => value
      Err(kind) => return Ok(({ "kind": kind }, None))
    }
  } else {
    Json::null()
  }
  let page = stream.history(after, max_entries, available)
  if owner_observation_field(page, "kind") is String(kind) &&
    client_owner_observation_history_problem(kind) {
    return Ok((page, None))
  }
  guard owner_history_page(page, after, max_entries) is Some(result) else {
    return Ok(({ "kind": "acquisition_failed" }, None))
  }
  let head = owner_observation_field(result, "head")
  let position = owner_observation_field(result, "position")
  let history : Json = {
    "kind": "page",
    "entries": owner_observation_field(result, "entries"),
  }
  if !(position is Null) && history is Object(fields) {
    let expiry = now.floor() + 300000.0
    guard expiry >= 0.0 && expiry <= 9007199254740991.0 else {
      return Err("ClientOperationUnavailable")
    }
    let claim : Json = {
      "version": SAVED_OWNER_CURSOR_DOMAIN,
      "expiresAt": expiry,
      "ref": run_ref,
      "owner": owner,
      "position": position,
    }
    let bytes = @utf8.encode(claim.stringify())
    guard (key.sign)(bytes) is Some(seal) else {
      return Err("ClientOperationUnavailable")
    }
    fields["cursor"] = {
      "owner": owner,
      "value": @base64.encode(bytes, padding=false, url_safe=true) + "." + seal,
    }
  }
  Ok((history, Some(head)))
}

///|
fn saved_owner_observation_projection(
  owner : Json,
  snapshot : Json,
  history : Json,
  head : Json?,
  run_ref : Json,
  slot_bytes : Int32,
) -> Result[(Json, Json), String] {
  let fields : Map[String, Json] = {
    "owner": owner_observation_field(owner, "kind"),
    "ownerRef": owner,
    "kind": "observed",
    "history": history,
  }
  let vector : Map[String, Json] = { "owner": owner }
  let digest : Json = {
    "version": "actql-owner-snapshot/0.1",
    "ref": run_ref,
    "owner": owner,
    "snapshot": snapshot,
  }
  let canonical = try {
    let value = @canonical.from_json(digest, 20000, 64, 65536, data_keys=true)
    Some(@canonical.stringify_value(value, 65536, 20000, 64))
  } catch {
    _ => None
  }
  if canonical is Some(value) {
    fields["snapshot"] = snapshot
    vector["snapshotCid"] = Json::string(
      client_owner_observation_snapshot_cid(value),
    )
  } else {
    fields["snapshotProblem"] = { "kind": "limit_exceeded" }
  }
  if head is Some(value) {
    vector["historyHead"] = value
  }
  guard client_owner_observation_fit(
    slot_bytes,
    owner_observation_field(history, "kind") == Json::string("page"),
    canonical is Some(_),
    step => {
      if step == "drop_history" {
        fields["history"] = { "kind": "limit_exceeded" }
        vector.remove("historyHead")
      }
      if step == "drop_snapshot" {
        fields.remove("snapshot")
        fields["snapshotProblem"] = { "kind": "limit_exceeded" }
        vector.remove("snapshotCid")
      }
      (@utf8.encode(Json::object(fields).stringify()).length() +
      @utf8.encode(Json::object(vector).stringify()).length()).to_double()
    },
  ) else {
    return Err("ClientOwnerObservationLimit")
  }
  Ok((Json::object(fields), Json::object(vector)))
}

///|
/// Project the existing Run and its original Effect streams. No event or
/// generation is written by observation, and a cursor grants no Read access.
pub fn client_saved_owner_observations(
  request : Json,
  state : Json,
  revision : Int64,
  entries : ArrayView[@effect.EffectLedgerEntry],
  now : Double,
  key : ClientSavedOwnerCursorKey?,
) -> Result[String, String] {
  let run_ref = owner_observation_field(request, "ref")
  guard owner_observation_field(run_ref, "authorityScopeCid") is String(scope) &&
    owner_observation_field(run_ref, "runDefinitionCid") is String(run) &&
    owner_observation_field(request, "maxEntries") is Number(entries_limit, ..) &&
    owner_observation_field(request, "maxWireBytes") is Number(bytes_limit, ..) else {
    return Err("InvalidClientOwnerObservationRequest")
  }
  guard client_owner_observation_limits(
      1000.0, 65536.0, entries_limit, bytes_limit,
    )
    is [max_entries, max_bytes] else {
    return Err("ClientOwnerObservationLimit")
  }
  let cursors = match owner_observation_get(request, "cursors") {
    None => []
    Some(Array(items)) if items.length() <= 5 => items
    _ => return Err("InvalidClientOwnerObservationRequest")
  }
  let cursor_keys = FixedArray::from_array(
    cursors.map(cursor => {
      owner_observation_key(owner_observation_field(cursor, "owner"))
    })[:],
  )
  let base : Map[String, Json] = {
    "ref": run_ref,
    "consistency": "non_atomic",
    "ordering": "owner_local",
    "owners": [],
    "revisionVector": [],
  }
  let available = client_owner_observation_acquisition_bytes(
    max_bytes,
    @utf8.encode(Json::object(base).stringify()).length(),
  )
  guard available != 0 else { return Err("ClientOwnerObservationLimit") }
  let inventory = client_effect_owner_inventory(entries, available)
  let run_owner : Json = { "kind": "run", "scopeCid": scope, "streamCid": run }
  let owners : Array[(Json, Json, Json, Json?)] = [
    (
      run_owner,
      { "revision": revision.to_double(), "value": state },
      {
        "kind": if cursor_keys.contains(owner_observation_key(run_owner)) {
          "cursor_mismatch"
        } else {
          "not_provided"
        },
      },
      None,
    ),
  ]
  for stream in inventory.streams {
    let owner : Json = {
      "kind": "effect",
      "scopeCid": stream.scope_cid,
      "streamCid": stream.stream_cid,
    }
    match
      saved_effect_owner_history(
        stream, owner, run_ref, cursor_keys, cursors, max_entries, available, now,
        key,
      ) {
      Ok((history, head)) =>
        owners.push((owner, stream.snapshot(), history, head))
      Err(issue) => return Err(issue)
    }
  }
  let unmatched : Array[Json] = []
  for index, cursor_key in cursor_keys {
    if !owners.any(owner => owner_observation_key(owner.0) == cursor_key) {
      unmatched.push({ "index": index, "kind": "unavailable" })
    }
  }
  if !unmatched.is_empty() {
    base["unmatchedCursors"] = Json::array(unmatched)
  }
  let views : Array[Json] = []
  let vector : Array[Json] = []
  if inventory.limited {
    views.push({
      "owner": "effect",
      "kind": "unavailable",
      "problem": { "kind": "limit_exceeded" },
    })
    base["owners"] = Json::array(views)
  }
  let slot = client_owner_observation_slot_bytes(
    max_bytes,
    @utf8.encode(Json::object(base).stringify()).length(),
    owners.length(),
  )
  for item in owners {
    match
      saved_owner_observation_projection(
        item.0,
        item.1,
        item.2,
        item.3,
        run_ref,
        slot,
      ) {
      Ok((view, version)) => {
        views.push(view)
        vector.push(version)
      }
      Err(issue) => return Err(issue)
    }
  }
  base["owners"] = Json::array(views)
  base["revisionVector"] = Json::array(vector)
  let reply = Json::object(base).stringify()
  if @utf8.encode(reply).length() <= max_bytes {
    Ok(reply)
  } else {
    Err("ClientOwnerObservationLimit")
  }
}
