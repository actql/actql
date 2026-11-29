///|
/// The ordered physical keys selected from the already prepared Capture.
/// This metadata does not authorize reads or admit an activation/page record.
pub(all) struct FileEffectProjectionSelection {
  batch_cid : String
  accounting_cid : String
  slots : Array[String]
}

///|
pub fn select_file_effect_projection_originals(
  captured : PreparedCapturedEffectRun,
) -> Result[FileEffectProjectionSelection, FileEffectProjectionIssue] {
  let slots : Array[(Int, String, String)] = []
  let mut accounting = None
  for body in captured.inventory.bodies {
    if body.node.kind == "lookup_accounting" {
      if accounting is Some(_) {
        return Err(InvalidOriginal)
      }
      accounting = Some(body.node.identity)
    }
    if body.node.kind != "native_file_lookup_call_slot" {
      continue
    }
    guard evidence_string(body.value, "batch_plan_cid") is Some(batch) &&
      file_effect_projection_index(body.value, "page_index") == Some(0) &&
      file_effect_projection_index(body.value, "batch_index") is Some(index) else {
      return Err(InvalidOriginal)
    }
    slots.push((index, body.node.identity, batch))
  }
  guard accounting is Some(accounting_cid) &&
    !slots.is_empty() &&
    slots.length() <= 4096 else {
    return Err(InvalidOriginal)
  }
  slots.sort_by((left, right) => left.0.compare(right.0))
  let batch_cid = slots[0].2
  let ordered = Array(capacity=slots.length())
  for ordinal, (index, cid, batch) in slots {
    if ordinal != index || batch != batch_cid {
      return Err(InvalidOriginal)
    }
    ordered.push(cid)
  }
  Ok({ batch_cid, accounting_cid, slots: ordered, })
}

///|
fn file_effect_projection_index(
  value : @json.CanonicalValue,
  field : String,
) -> Int? {
  guard @json.object_field(value, field) is Some(@json.Number(index)) &&
    index >= 0.0 &&
    index <= 4096.0 &&
    index.to_int().to_double() == index else {
    return None
  }
  Some(index.to_int())
}

///|
/// Native passes the independently bounded, generation-zero point reads in
/// selection order. The caller also checks the retained Run before and after.
pub(all) struct FileEffectProjectionPair {
  activation : String
  page : String
}

///|
pub(all) struct FileEffectProjectionStoreOriginal {
  holding : String
  wire : String
  digest : String
  bytes : Int
}

///|
fn file_effect_projection_field(
  value : @json.CanonicalValue,
  name : String,
) -> String raise @encode.EncodeFailure {
  match evidence_string(value, name) {
    Some(value) => value
    None => raise @encode.InvalidStructure
  }
}

///|
fn file_effect_projection_child(
  value : @json.CanonicalValue,
  name : String,
) -> @json.CanonicalValue raise @encode.EncodeFailure {
  match @json.object_field(value, name) {
    Some(value) => value
    None => raise @encode.InvalidStructure
  }
}

///|
fn file_effect_projection_parse(
  wire : String,
  limits : (Int, Int, Int),
) -> @json.CanonicalValue raise @encode.EncodeFailure {
  match parse_contract_wire(wire, limits.0, limits.1, limits.2) {
    Ok(value) => value
    Err(_) => raise @encode.InvalidStructure
  }
}

///|
fn file_effect_projection_canonical(
  value : @json.CanonicalValue,
  limits : (Int, Int, Int),
) -> String raise @encode.EncodeFailure {
  match canonical_value_wire(value, limits.0, limits.1, limits.2) {
    Some(value) => value
    None => raise @encode.OutputLimit
  }
}

///|
fn file_effect_projection_object(
  writer : @encode.Writer,
  fields : Array[(String, String)],
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  for (key, value) in fields {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  @encode.end_object(writer)
}

///|
fn file_effect_projection_holding(
  run : String,
  store : String,
  authority : String,
  role : String,
  field : String,
  identity : String,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.hashing_writer(2048, 64, 2)
  defer @encode.cancel_writer(writer)
  file_effect_projection_object(writer, [
    ("capture_authority_cid", authority),
    (field, identity),
    ("role", role),
    ("run_definition_cid", run),
    ("store_authority_cid", store),
    ("version", "actql-content-private-holding/0.1"),
  ])
  "sha256:" + @encode.finish_hash(writer)
}

///|
fn file_effect_projection_store_original(
  run : String,
  store : String,
  authority : String,
  role : String,
  field : String,
  identity : String,
  digest : String,
  bytes : @json.CanonicalValue,
  wire : String,
) -> FileEffectProjectionStoreOriginal raise @encode.EncodeFailure {
  guard valid_contract_cid(identity) &&
    valid_contract_cid(digest) &&
    bytes is @json.Number(count) &&
    count >= 0.0 &&
    count <= 1048576.0 &&
    count.to_int().to_double() == count else {
    raise @encode.InvalidStructure
  }
  {
    holding: file_effect_projection_holding(
      run, store, authority, role, field, identity,
    ),
    wire,
    digest,
    bytes: count.to_int(),
  }
}

///|
priv struct FileEffectPointRead {
  bodies : Array[(FileEffectProjectionRole, String)]
  row : @json.CanonicalValue
  sort : @json.CanonicalValue
  attempt : String
  lifecycle : Array[(String, String)]
  raw : FileEffectProjectionStoreOriginal
  content : FileEffectProjectionStoreOriginal
}

///|
fn file_effect_projection_contract(
  original : @json.CanonicalValue,
  name : String,
  limits : (Int, Int, Int),
) -> (String, @json.CanonicalValue) raise @encode.EncodeFailure {
  let wire = file_effect_projection_field(original, name)
  let value = file_effect_projection_parse(wire, limits)
  guard evidence_identity_valid(value, "self_cid", limits.0, limits.1, limits.2) &&
    file_effect_projection_canonical(value, limits) == wire else {
    raise @encode.InvalidStructure
  }
  (wire, value)
}

///|
fn file_effect_projection_pair(
  pair : FileEffectProjectionPair,
  selection : FileEffectProjectionSelection,
  ordinal : Int,
  run : String,
  request : String,
  authority : String,
  store : String,
  limits : (Int, Int, Int),
) -> FileEffectPointRead raise @encode.EncodeFailure {
  let a = file_effect_projection_parse(pair.activation, limits)
  let p = file_effect_projection_parse(pair.page, limits)
  guard evidence_string(a, "version") ==
    Some("actql-native-lookup-activation-original/0.1") &&
    evidence_string(p, "version") ==
    Some("actql-native-lookup-page-original/0.1") &&
    evidence_string(a, "run_definition_cid") == Some(run) &&
    evidence_string(p, "run_definition_cid") == Some(run) &&
    evidence_string(a, "request_scope_cid") == Some(request) &&
    evidence_string(p, "request_scope_cid") == Some(request) &&
    file_effect_projection_index(a, "batch_index") == Some(ordinal) &&
    file_effect_projection_index(a, "batch_count") ==
    Some(selection.slots.length()) else {
    raise @encode.InvalidStructure
  }
  let (slot_wire, slot) = file_effect_projection_contract(
    a, "call_slot", limits,
  )
  let (activation_wire, activation) = file_effect_projection_contract(
    a, "activation", limits,
  )
  let (request_wire, original_request) = file_effect_projection_contract(
    a, "request", limits,
  )
  let (event_wire, event) = file_effect_projection_contract(p, "event", limits)
  let (adoption_wire, adoption) = file_effect_projection_contract(
    p, "adoption", limits,
  )
  let (raw_wire, raw) = file_effect_projection_contract(p, "raw", limits)
  let slot_cid = selection.slots[ordinal]
  let raw_cid = file_effect_projection_field(raw, "self_cid")
  let activation_cid = file_effect_projection_field(activation, "self_cid")
  let event_cid = file_effect_projection_field(event, "self_cid")
  let adoption_cid = file_effect_projection_field(adoption, "self_cid")
  let semantic = file_effect_projection_field(original_request, "self_cid")
  guard evidence_string(slot, "self_cid") == Some(slot_cid) &&
    file_effect_projection_index(slot, "batch_index") == Some(ordinal) &&
    file_effect_projection_index(slot, "page_index") == Some(0) &&
    evidence_string(slot, "batch_plan_cid") == Some(selection.batch_cid) &&
    evidence_string(slot, "semantic_request_cid") == Some(semantic) &&
    evidence_string(activation, "call_slot_cid") == Some(slot_cid) &&
    evidence_string(event, "call_slot_cid") == Some(slot_cid) &&
    evidence_string(adoption, "call_slot_cid") == Some(slot_cid) &&
    evidence_string(raw, "call_slot_cid") == Some(slot_cid) &&
    evidence_string(adoption, "activation_cid") == Some(activation_cid) &&
    evidence_string(adoption, "capture_event_cid") == Some(event_cid) &&
    evidence_string(event, "raw_response_artifact_cid") == Some(raw_cid) &&
    evidence_string(adoption, "raw_response_artifact_cid") == Some(raw_cid) &&
    evidence_string(event, "outcome") == Some("captured") &&
    evidence_string(raw, "authority_scope_cid") == Some(authority) &&
    file_effect_projection_index(activation, "network_attempt") == Some(1) &&
    file_effect_projection_index(adoption, "network_attempt") == Some(1) &&
    file_effect_projection_index(event, "network_attempt") == Some(1) &&
    file_effect_projection_index(raw, "network_attempt") == Some(1) &&
    @json.object_field(adoption, "terminal") is Some(@json.Bool(true)) else {
    raise @encode.InvalidStructure
  }
  let page_wire = file_effect_projection_field(p, "page_value_wire")
  let page = file_effect_projection_parse(page_wire, limits)
  let schema_wire = file_effect_projection_field(p, "page_schema_wire")
  let row = match @json.object_field(page, "value") {
    Some(@json.Array(rows)) if @json.array_count(rows) == 1 =>
      @json.array_at(rows, 0).unwrap()
    _ => raise @encode.InvalidStructure
  }
  guard evidence_string(adoption, "page_value_cid") ==
    Some(@json.cid_value(page, limits.0, limits.1, limits.2)) else {
    raise @encode.InvalidStructure
  }
  let content = file_effect_projection_child(row, "content")
  let resource = file_effect_projection_child(row, "resource")
  let metadata = file_effect_projection_child(content, "metadata")
  let issuer = file_effect_projection_child(metadata, "issuer_evidence")
  let content_wire = file_effect_projection_canonical(content, limits)
  guard evidence_string(content, "$actql_ref") == Some("content") &&
    evidence_string(issuer, "issuer_kind") == Some("connector_capture") &&
    evidence_string(issuer, "content_store_cid") == Some(store) &&
    evidence_string(issuer, "capture_authority_cid") == Some(authority) &&
    evidence_string(issuer, "content_cid") ==
    evidence_string(metadata, "content_cid") else {
    raise @encode.InvalidStructure
  }
  let command = @encode.writer(limits.0, limits.1, limits.2)
  defer @encode.cancel_writer(command)
  @encode.begin_ordered_object(command)
  @encode.ordered_key(command, "content")
  @json.emit_value(content, command)
  @encode.ordered_key(command, "path")
  @encode.string_value(command, file_effect_projection_field(row, "path"))
  @encode.end_object(command)
  let attempt = @encode.writer(2048, 16, 4)
  defer @encode.cancel_writer(attempt)
  @encode.begin_object(attempt)
  for
    (field, value) in [
      ("call_slot_cid", slot_cid),
      ("outcome", "captured"),
      ("raw_response_artifact_cid", raw_cid),
      ("semantic_request_cid", semantic),
    ] {
    @encode.key(attempt, field)
    @encode.string_value(attempt, value)
  }
  for
    (field, value) in [
      ("batch_index", ordinal),
      ("network_attempt", 1),
      ("page_index", 0),
    ] {
    @encode.key(attempt, field)
    @encode.number_value(attempt, value.to_double())
  }
  @encode.end_object(attempt)
  let bodies = [
    (
      FileEffectProjectionRole::DependencyBody("native_file_lookup_activation"),
      activation_wire,
    ),
    (DependencyBody("native_file_lookup_call_slot"), slot_wire),
    (DependencyBody("native_file_lookup_request"), request_wire),
    (DependencyBody("native_file_lookup_attempt_event"), event_wire),
    (DependencyBody("native_file_lookup_adoption"), adoption_wire),
    (DependencyBody("native_file_lookup_raw_response"), raw_wire),
    (DependencyBody("relation_value"), page_wire),
    (DependencyBody("relation_schema"), schema_wire),
    (PageSchema, schema_wire),
    (PageResource, file_effect_projection_canonical(resource, limits)),
    (PageContent, content_wire),
    (CommandRow, @encode.finish(command)),
  ]
  if ordinal == 0 {
    for
      (field, kind) in [
        ("batch_plan", "native_file_lookup_batch_plan"),
        ("key_set", "request_key_set"),
        ("transport", "native_file_lookup_transport"),
      ] {
      let (wire, value) = file_effect_projection_contract(a, field, limits)
      if field == "batch_plan" &&
        evidence_string(value, "self_cid") != Some(selection.batch_cid) {
        raise @encode.InvalidStructure
      }
      bodies.push((DependencyBody(kind), wire))
    }
  } else {
    let (_, batch) = file_effect_projection_contract(a, "batch_plan", limits)
    if evidence_string(batch, "self_cid") != Some(selection.batch_cid) {
      raise @encode.InvalidStructure
    }
  }
  {
    bodies,
    row,
    sort: file_effect_projection_child(page, "sort"),
    attempt: @encode.finish(attempt),
    lifecycle: [
      ("activation", activation_cid),
      ("adoption", adoption_cid),
      ("attempt_event", event_cid),
    ],
    raw: file_effect_projection_store_original(
      run,
      store,
      authority,
      "lookup_raw_response_bytes",
      "raw_response_cid",
      raw_cid,
      file_effect_projection_field(raw, "content_cid"),
      file_effect_projection_child(raw, "size_bytes"),
      raw_wire,
    ),
    content: file_effect_projection_store_original(
      run,
      store,
      authority,
      "captured_content_bytes",
      "content_ref_cid",
      file_effect_projection_field(content, "content_ref_cid"),
      file_effect_projection_field(metadata, "content_cid"),
      file_effect_projection_child(metadata, "size_bytes"),
      content_wire,
    ),
  }
}

///|
/// The same bounded decode, ordinal, authenticated Source/Store checks and
/// codebook order serve capture and recovery. The callback uses the current
/// Store owner and keeps any physical cleanup failure there.
pub fn build_file_effect_projection_originals(
  pairs : Array[FileEffectProjectionPair],
  selection : FileEffectProjectionSelection,
  run : String,
  request : String,
  authority : String,
  store : String,
  limits : (Int, Int, Int),
  verify : (FileEffectProjectionStoreOriginal) -> Bool,
) -> Result[FileEffectProjectionOriginals, FileEffectProjectionIssue] {
  if pairs.is_empty() ||
    pairs.length() != selection.slots.length() ||
    pairs.length() > 4096 ||
    !valid_contract_cid(selection.accounting_cid) {
    return Err(InvalidOriginal)
  }
  try {
    let bodies = []
    let relation = @encode.writer(limits.0, limits.1, limits.2)
    let attempts = @encode.writer(limits.0, limits.1, limits.2)
    let lifecycle = @encode.writer(limits.0, limits.1, limits.2)
    defer @encode.cancel_writer(relation)
    defer @encode.cancel_writer(attempts)
    defer @encode.cancel_writer(lifecycle)
    @encode.begin_ordered_object(relation)
    @encode.begin_array(attempts)
    let members = [("accounting", selection.accounting_cid)]
    let seen : Map[String, Bool] = Map([])
    for ordinal, pair in pairs {
      if seen.contains(selection.slots[ordinal]) {
        return Err(InvalidOriginal)
      }
      seen[selection.slots[ordinal]] = true
      let observed = file_effect_projection_pair(
        pair, selection, ordinal, run, request, authority, store, limits,
      )
      if !verify(observed.raw) || !verify(observed.content) {
        return Err(InvalidOriginal)
      }
      if ordinal == 0 {
        @encode.ordered_key(relation, "sort")
        @json.emit_value(observed.sort, relation)
        @encode.ordered_key(relation, "value")
        @encode.begin_array(relation)
      }
      @json.emit_value(observed.row, relation)
      let attempt = file_effect_projection_parse(observed.attempt, limits)
      @json.emit_value(attempt, attempts)
      for body in observed.bodies {
        bodies.push(body)
      }
      for reference in observed.lifecycle {
        members.push(reference)
      }
    }
    members.sort_by((left, right) => {
      let kind = @canonical.compare_utf16(left.0, right.0)
      if kind == 0 {
        @canonical.compare_utf16(left.1, right.1)
      } else {
        kind
      }
    })
    @encode.begin_array(lifecycle)
    for (kind, cid) in members {
      file_effect_projection_object(lifecycle, [("cid", cid), ("kind", kind)])
    }
    @encode.end_array(lifecycle)
    @encode.end_array(relation)
    @encode.end_object(relation)
    @encode.end_array(attempts)
    bodies.push((DependencyBody("relation_value"), @encode.finish(relation)))
    bodies.push((OrderedAttempts, @encode.finish(attempts)))
    bodies.push((OrderedLifecycle, @encode.finish(lifecycle)))
    prepare_file_effect_projection_originals(
      bodies,
      limits.0,
      limits.1,
      limits.2,
    )
  } catch {
    @encode.OutputLimit => Err(InvalidExtent)
    _ => Err(InvalidOriginal)
  }
}
