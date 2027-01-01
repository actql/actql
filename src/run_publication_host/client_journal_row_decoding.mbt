///|
#derive(Eq, Debug)
pub(all) enum ClientJournalDecodingIssue {
  CustodyLost
}

///|
/// Construction geometry, never decoded authority or durable custody. Both
/// observations belong to the same preserving parse and original Read.
pub(all) enum ClientRunJournalConstruction {
  RunJournalParse(Int32)
  RunJournalCanonical(Int32, Int64, Int32, Int32)
  // Outer bytes, Definition bytes, longest quoted token, nodes and depth.
  RunJournalDefinition(Int32, Int32, Int32, Int32, Int32)
  // Successful exact-row output handoff, not another construction grant.
  RunJournalRetained(Int32, Int64, Int32, Int32)
}

///|
/// Original physical issuance count syntax and selected finite policy. This
/// does not prove a complete inventory: the journal must scan its same Store
/// transaction and validate every original row and custody relationship.
pub fn client_journal_issuance_count(
  bytes : Bytes,
  max_records : Int32,
) -> Result[Int32, ClientJournalDecodingIssue] {
  // A nonnegative Int has at most ten decimal digits. Bound parsing before
  // multiply/add; this is representation capacity, not another record policy.
  if max_records < 1 || bytes.length() > 10 {
    return Err(CustodyLost)
  }
  let text = @utf8.decode(bytes) catch { _ => return Err(CustodyLost) }
  if text.is_empty() {
    return Err(CustodyLost)
  }
  let mut count = 0
  for unit in text {
    let digit = unit.to_int() - 48
    if digit < 0 || digit > 9 {
      return Err(CustodyLost)
    }
    if count > max_records / 10 ||
      (count == max_records / 10 && digit > max_records % 10) {
      return Err(CustodyLost)
    }
    count = count * 10 + digit
  }
  if count > max_records || count.to_string() != text {
    return Err(CustodyLost)
  }
  Ok(count)
}

///|
/// The result of this exact pure row decoder, not a journal observation or
/// current grant. The existing Run/material Owner retains its bounded storage.
pub struct ClientRunJournalRowOriginal {
  body : Bytes
  decoded : (ClientRunJournalEncoding, String?, String?)
}

///|
/// Retain only the existing exact-wire decoder's original result. The caller
/// admits storage before this constructor and separately validates its purpose.
pub fn retain_client_run_journal_row_original(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  require_retained_identity~ : Bool = false,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientRunJournalRowOriginal, ClientJournalDecodingIssue] {
  decode_client_run_journal_row_with_retained_identity(
    body,
    request,
    definition,
    require_retained_identity~,
    before_construction~,
  ).map(decoded => { body, decoded, })
}

///|
/// An exact body comparison is only codec DATA correspondence.
pub fn client_run_journal_row_original_matches(
  original : ClientRunJournalRowOriginal,
  body : Bytes,
) -> Bool {
  original.body == body
}

///|
/// Decode the existing Run row's closed shape and original request/Definition.
/// Returned encoding fields are not a retained Run or committed admission.
/// Policy, Effect and Checkpoint originals still require their existing Owners;
/// count, epoch, current authority and transaction custody are separate facts.
pub fn decode_client_run_journal_row(
  body : Bytes,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientRunJournalEncoding, ClientJournalDecodingIssue] {
  decode_client_run_journal_row_originals(
    body,
    false,
    false,
    before_construction~,
  ).map(value => value.0)
}

///|
/// Additive raw-original projection for the existing acceptance transaction.
/// Nested finite-policy metadata, retained Run binding, current authority and
/// physical custody must still be validated by their existing Owners.
pub fn decode_client_run_journal_row_with_local_policy(
  body : Bytes,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[(ClientRunJournalEncoding, String?), ClientJournalDecodingIssue] {
  decode_client_run_journal_row_originals(
    body,
    true,
    false,
    before_construction~,
  ).map(value => (value.0, value.1))
}

///|
/// Raw private metadata in the same existing Native row. Authentication,
/// original compiled-evidence validation and current authority remain separate.
pub fn decode_client_run_journal_row_with_observation_originals(
  body : Bytes,
  original~ : ClientRunJournalRowOriginal? = None,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[
  (ClientRunJournalEncoding, String?, String?),
  ClientJournalDecodingIssue,
] {
  if original is Some(retained) &&
    retained.body == body &&
    before_construction is None {
    return Ok(retained.decoded)
  }
  decode_client_run_journal_row_originals(
    body,
    true,
    true,
    before_construction~,
  )
}

///|
/// Decode a changed row using the same already admitted immutable identity
/// when its exact canonical wire matches. Changed or foreign fields take the
/// existing full admission. This is DATA reuse, not a Run or current grant.
pub fn decode_client_run_journal_row_with_retained_identity(
  body : Bytes,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  require_retained_identity~ : Bool = false,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[
  (ClientRunJournalEncoding, String?, String?),
  ClientJournalDecodingIssue,
] {
  decode_client_run_journal_row_originals(
    body,
    true,
    true,
    retained_identity=Some((request, definition)),
    require_retained_identity~,
    before_construction~,
  )
}

///|
/// Native Journal opt-in. The final flag requires reading the Checkpoint
/// through original same-transaction companion validation. Hosts without that
/// reader continue to reject this persisted Run version before mutation.
pub fn decode_native_client_run_journal_row_with_checkpoint_companion(
  body : Bytes,
  retained_identity : (ClientRequestIdentity, @publication.PublicationContract)?,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[
  (ClientRunJournalEncoding, String?, String?, Bool, Bool?),
  ClientJournalDecodingIssue,
] {
  let companion = Ref(false)
  let legacy_cancellation = Ref(None)
  decode_client_run_journal_row_originals(
    body,
    true,
    true,
    retained_identity~,
    checkpoint_companion=Some(companion),
    legacy_cancellation=Some(legacy_cancellation),
    before_construction~,
  ).map(value => {
    (value.0, value.1, value.2, companion.val, legacy_cancellation.val)
  })
}

///|
fn decode_client_journal_request(
  wire : String,
  original : ClientRequestIdentity?,
  require_original : Bool,
) -> Result[(ClientRequestIdentity, String), ClientJournalDecodingIssue] {
  // The nested decoder encodes its input before parsing. Enforce its SAME
  // existing byte limit without allocating that copy on rejected outer rows.
  if @scalar.admit_utf8_length(wire, 4096) is Err(_) {
    return Err(CustodyLost)
  }
  if original is Some(value) &&
    client_request_identity_record_wire(value) is Ok(expected) &&
    expected == wire {
    return Ok((value, expected))
  }
  if require_original {
    return Err(CustodyLost)
  }
  let value = match admit_client_request_identity_record_wire(wire) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  // Request field admission checks its identities. Retain the original
  // canonical-wire requirement as well, including nested JSON whitespace.
  match client_request_identity_record_wire(value) {
    Ok(expected) if expected == wire => Ok((value, expected))
    _ => Err(CustodyLost)
  }
}

///|
fn decode_client_journal_definition(
  wire : String,
  original : @publication.PublicationContract?,
  require_original : Bool,
) -> Result[
  (@publication.PublicationContract, String),
  ClientJournalDecodingIssue,
] {
  if original is Some(value) &&
    @publication.publication_contract_name(value) == "run_definition" &&
    @publication.publication_contract_check_limits(value, 65536, 4096, 64)
    is Ok(_) &&
    @publication.publication_contract_json(value) == wire {
    return Ok((value, wire))
  }
  if require_original {
    return Err(CustodyLost)
  }
  let value = match
    @publication.admit_publication_contract(
      "run_definition", wire, 65536, 4096, 64,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  if @publication.publication_contract_json(value) != wire {
    return Err(CustodyLost)
  }
  Ok((value, wire))
}

///|
fn decode_client_run_journal_row_originals(
  body : Bytes,
  allow_local_policy : Bool,
  allow_observation_originals : Bool,
  retained_identity~ : (ClientRequestIdentity, @publication.PublicationContract)? = None,
  require_retained_identity~ : Bool = false,
  checkpoint_companion~ : Ref[Bool]? = None,
  legacy_cancellation~ : Ref[Bool?]? = None,
  before_construction~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[
  (ClientRunJournalEncoding, String?, String?),
  ClientJournalDecodingIssue,
] {
  let before_construction = before_construction.map(callback => {
    client_run_decode_invocation(
      callback,
      definition_required=!require_retained_identity,
    )
  })
  let keys = [
    "version", "request", "run_definition", "dispatch_reserved", "physical_start_claimed",
    "cancellation_head", "checkpoint", "publication_binding", "publication_policy_originals",
    "effect_material_originals", "task_materials_cid", "debug_park", "source_progress",
  ]
  if legacy_cancellation is Some(_) {
    keys.push("cancellation_requested")
  }
  if allow_local_policy {
    keys.push("local_run_policy_originals")
  }
  if allow_observation_originals {
    keys.push("run_observation_originals")
  }
  let observed = before_construction is Some(_)
  let row_bytes = if observed { body.length() } else { 131072 }
  if row_bytes <= 0 || row_bytes >= 2147483519 {
    return Err(CustodyLost)
  }
  if before_construction is Some(reserve) {
    match reserve(RunJournalParse(row_bytes)) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  let wire = @utf8.decode(body) catch { _ => return Err(CustodyLost) }
  let parser = match
    @source.start_json_parse(
      wire,
      { max_input_bytes: row_bytes, max_nodes: 32, max_depth: 4, },
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let parsed = while true {
    match @source.advance_json_parse(parser, 256) {
      Ok(@source.JsonParseContinue(_)) => continue
      Ok(@source.JsonParseComplete(value, ..)) => break value
      _ => return Err(CustodyLost)
    }
  } nobreak {
    return Err(CustodyLost)
  }
  if before_construction is Some(reserve) {
    match
      reserve(
        RunJournalCanonical(
          row_bytes,
          // The existing raw row plus its decoded immutable text are retained
          // through canonical comparison. UTF16 units cannot exceed input bytes.
          2L * parsed.usage.input_bytes.to_int64(),
          parsed.usage.nodes,
          parsed.usage.depth,
        ),
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  let source = parsed.node
  guard @decode.admit(source, {
      max_nodes: 32,
      max_depth: 4,
      max_string_bytes: row_bytes,
      max_total_string_bytes: row_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, keys) is Ok(object) else {
    return Err(CustodyLost)
  }
  if observed {
    for key in keys {
      if key != "run_observation_originals" &&
        @decode.lookup(object, key) is Some(value) &&
        @decode.text(value) is Ok(wire) &&
        @scalar.admit_utf8_length(wire, 131072) is Err(_) {
        return Err(CustodyLost)
      }
    }
  }
  let text = key => {
    @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
  }
  let flag = key => {
    @decode.lookup(object, key).bind(value => @decode.boolean(value).to_option())
  }
  let has_checkpoint_companion = match text("version") {
    Some("actql-native-client-run-row/0.1") => false
    Some("actql-native-client-run-row-with-effect-ledger/0.1") if checkpoint_companion
      is Some(_) => true
    _ => return Err(CustodyLost)
  }
  guard text("request") is Some(request_wire) &&
    text("run_definition") is Some(definition_wire) &&
    flag("dispatch_reserved") is Some(dispatch_reserved) &&
    flag("physical_start_claimed") is Some(physical_start_claimed) else {
    return Err(CustodyLost)
  }
  if !require_retained_identity && before_construction is Some(reserve) {
    guard client_journal_nested_json_preflight(
        definition_wire,
        max_input_bytes=65536,
        max_nodes=4096,
        max_depth=64,
      )
      is Some((bytes, longest, nodes, depth)) else {
      return Err(CustodyLost)
    }
    match
      reserve(RunJournalDefinition(row_bytes, bytes, longest, nodes, depth)) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  let (cancellation_head, legacy_request) = match
    (
      @decode.lookup(object, "cancellation_head"),
      @decode.lookup(object, "cancellation_requested"),
      legacy_cancellation,
    ) {
    (Some(head), None, _) if @decode.is_null(head) => (None, None)
    (Some(head), None, _) => {
      guard decode_client_accepted_cancellation_head(head) is Some(original) else {
        return Err(CustodyLost)
      }
      (Some(original), None)
    }
    (None, Some(requested), Some(_)) => {
      guard @decode.boolean(requested) is Ok(value) else {
        return Err(CustodyLost)
      }
      (None, Some(value))
    }
    _ => return Err(CustodyLost)
  }
  if physical_start_claimed && !dispatch_reserved {
    return Err(CustodyLost)
  }
  let (request, request_wire) = match
    decode_client_journal_request(
      request_wire,
      retained_identity.map(value => value.0),
      require_retained_identity,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (definition, definition_wire) = match
    decode_client_journal_definition(
      definition_wire,
      retained_identity.map(value => value.1),
      require_retained_identity,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let publication_binding = match
    @decode.lookup(object, "publication_binding") {
    Some(value) if @decode.is_null(value) => None
    Some(value) =>
      match @decode.text(value) {
        Ok(text) if text != "" && text.length() <= 4096 => Some(text)
        _ => return Err(CustodyLost)
      }
    None => return Err(CustodyLost)
  }
  let publication_policy_originals = match
    @decode.lookup(object, "publication_policy_originals") {
    None => None
    Some(value) =>
      match @decode.text(value) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(CustodyLost)
      }
  }
  let effect_material_originals = match
    @decode.lookup(object, "effect_material_originals") {
    None => None
    Some(value) =>
      match @decode.text(value) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(CustodyLost)
      }
  }
  let checkpoint = match @decode.lookup(object, "checkpoint") {
    Some(value) if @decode.is_null(value) => None
    Some(value) =>
      match @decode.text(value) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(CustodyLost)
      }
    None => return Err(CustodyLost)
  }
  let local_run_policy_originals = match
    @decode.lookup(object, "local_run_policy_originals") {
    None => None
    Some(value) =>
      match @decode.text(value) {
        Ok(wire) if @scalar.admit_utf8_length(wire, 8192) is Ok(_) => Some(wire)
        _ => return Err(CustodyLost)
      }
  }
  let run_observation_originals = match
    @decode.lookup(object, "run_observation_originals") {
    None => None
    Some(value) =>
      match @decode.text(value) {
        Ok(wire) => Some(wire)
        Err(_) => return Err(CustodyLost)
      }
  }
  let record : ClientRunJournalEncoding = {
    request,
    definition,
    dispatch_reserved,
    physical_start_claimed,
    cancellation_head,
    publication_binding,
    publication_policy_originals,
    effect_material_originals,
    task_materials_cid: match @decode.lookup(object, "task_materials_cid") {
      None => None
      Some(value) =>
        match @decode.text(value) {
          Ok(cid) if valid_client_request_cid(cid) => Some(cid)
          _ => return Err(CustodyLost)
        }
    },
    source_progress: match
      (physical_start_claimed, @decode.lookup(object, "source_progress")) {
      (false, None) => None
      (true, Some(value)) =>
        match @decode.text(value) {
          Ok(wire) if !wire.is_empty() => Some(wire)
          _ => return Err(CustodyLost)
        }
      _ => return Err(CustodyLost)
    },
    checkpoint,
    debug_park: match @decode.lookup(object, "debug_park") {
      None => None
      Some(value) =>
        match decode_client_debug_park(value) {
          Some(park) => Some(park)
          None => return Err(CustodyLost)
        }
    },
  }
  match
    client_run_journal_row_body_from_wires(
      record,
      request_wire,
      definition_wire,
      local_run_policy_originals~,
      run_observation_originals~,
      checkpoint_companion=has_checkpoint_companion,
      legacy_cancellation=legacy_request,
      comparison_bytes=if observed { Some(row_bytes) } else { None },
      // Canonical emission is covered by this same observed decode lifetime;
      // its resource callback has already run before any reconstruction.
      before_construction=if observed {
        Some((_, _, _) => Ok(()))
      } else {
        None
      },
    ) {
    Ok(original) if original == body => {
      if before_construction is Some(handoff) {
        match
          handoff(
            RunJournalRetained(
              row_bytes,
              2L * parsed.usage.input_bytes.to_int64(),
              parsed.usage.nodes,
              parsed.usage.depth,
            ),
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      }
      if checkpoint_companion is Some(format) {
        format.val = has_checkpoint_companion
      }
      if legacy_cancellation is Some(format) {
        format.val = legacy_request
      }
      Ok((record, local_run_policy_originals, run_observation_originals))
    }
    _ => Err(CustodyLost)
  }
}
