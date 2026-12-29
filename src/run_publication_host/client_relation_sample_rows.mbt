///|
pub const CLIENT_RELATION_SAMPLE_STARTS = "client_relation_sample_starts"

///|
pub const CLIENT_RELATION_SAMPLE_ADOPTIONS = "client_relation_sample_adoptions"

///|
const SAMPLE_CID_BYTES = 71

///|
const SAMPLE_START_HEADER_BYTES = 363

///|
const SAMPLE_ADOPTION_HEADER_BYTES = 407

///|
pub const CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES = 478

///|
#derive(Eq)
pub(all) struct ClientRelationSampleStart {
  run_definition_cid : String
  authority_scope_cid : String
  submitted_intent_cid : String
  control_admission_cid : String
  resolved_profile_cid : String
  namespace_id : String
  start_revision : Int32
}

///|
fn read_sample_cid(body : BytesView, index : Int32) -> String? {
  let value = @utf8.decode(body[index:index + SAMPLE_CID_BYTES]) catch {
    _ => return None
  }
  if valid_client_request_cid(value) {
    Some(value)
  } else {
    None
  }
}

///|
pub fn encode_client_relation_sample_start(
  value : ClientRelationSampleStart,
) -> Bytes? {
  let cids = [
    value.run_definition_cid,
    value.authority_scope_cid,
    value.submitted_intent_cid,
    value.control_admission_cid,
    value.resolved_profile_cid,
  ]
  guard value.start_revision > 0 && cids.all(valid_client_request_cid) else {
    return None
  }
  let namespace_bytes = @utf8.encode(value.namespace_id)
  guard !namespace_bytes.is_empty() else { return None }
  let body = @buffer.Buffer(
    capacity=SAMPLE_START_HEADER_BYTES + namespace_bytes.length(),
  )
  for cid in cids {
    body.write_bytesview(@utf8.encode(cid))
  }
  body.write_int_be(value.start_revision)
  body.write_int_be(namespace_bytes.length())
  body.write_bytesview(namespace_bytes)
  Some(body.to_bytes())
}

///|
pub fn decode_client_relation_sample_start(
  body : BytesView,
) -> ClientRelationSampleStart? {
  guard body.length() > SAMPLE_START_HEADER_BYTES &&
    body.unsafe_read_uint32_be(359).reinterpret_as_int() ==
    body.length() - SAMPLE_START_HEADER_BYTES else {
    return None
  }
  let start_revision = body.unsafe_read_uint32_be(355).reinterpret_as_int()
  guard start_revision > 0 &&
    read_sample_cid(body, 0) is Some(run_definition_cid) &&
    read_sample_cid(body, 71) is Some(authority_scope_cid) &&
    read_sample_cid(body, 142) is Some(submitted_intent_cid) &&
    read_sample_cid(body, 213) is Some(control_admission_cid) &&
    read_sample_cid(body, 284) is Some(resolved_profile_cid) else {
    return None
  }
  let namespace_id = @utf8.decode(body[SAMPLE_START_HEADER_BYTES:]) catch {
    _ => return None
  }
  Some({
    run_definition_cid,
    authority_scope_cid,
    submitted_intent_cid,
    control_admission_cid,
    resolved_profile_cid,
    namespace_id,
    start_revision,
  })
}

///|
/// The checked driver's Sample start shares the physical claim's Write.
/// A dispatch reservation alone cannot supply the start revision.
pub fn client_relation_sample_start_write(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  intent : ClientSubmittedIntent,
  revision : Int64,
  control_admission_cid : String,
  resolved_profile_cid : String,
  fund : (Int32, Int32, Int32) -> Bool,
) -> ClientJournalPhysicalMutation? {
  guard revision > 0L &&
    revision <= 2147483647L &&
    @publication.run_definition_namespace(definition) is Some(namespace_id) &&
    fund(SAMPLE_START_HEADER_BYTES + @utf8.encode(namespace_id).length(), 1, 1) &&
    encode_client_relation_sample_start({
      run_definition_cid: @publication.publication_contract_identity(definition),
      authority_scope_cid: client_request_authority_scope_cid(request),
      submitted_intent_cid: client_submitted_intent_cid(intent),
      control_admission_cid,
      resolved_profile_cid,
      namespace_id,
      start_revision: revision.to_int(),
    })
    is Some(body) else {
    return None
  }
  Some({
    target: {
      namespace_name: CLIENT_RELATION_SAMPLE_STARTS,
      key: client_request_scope_cid(request),
    },
    expected_revision: None,
    body,
  })
}

///|
pub struct ClientRelationSampleStartFacts {
  original : ClientRelationSampleStart
  compiled_plan_cid : String
  valid_until : String
  lookup_expires_at : String?
  cancellation_requested : Bool
  terminal : Bool
}

///|
/// The original Submission and physical claim select the same point whether
/// this Read belongs to the active driver or a later process.
pub fn[E] ClientJournalDebugObservation::sample_start(
  self : Self,
  reference : ClientSubmissionReferenceRecord,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  absent : E,
  include_lookup_expiry : Bool,
) -> Result[ClientRelationSampleStartFacts, E] {
  let run = self.run
  let key = client_request_scope_cid(run.request)
  guard run.physical_start_claimed &&
    @publication.run_definition_namespace(run.definition) is Some(namespace_id) &&
    @publication.run_definition_compiled_plan_cid(run.definition)
    is Some(compiled_plan_cid) &&
    @publication.run_definition_lifetime(run.definition)
    is Some((_, valid_until)) else {
    return Err(absent)
  }
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let extent = (SAMPLE_START_HEADER_BYTES + @utf8.encode(namespace_id).length()).to_int64()
  let selected = match read(CLIENT_RELATION_SAMPLE_STARTS, key, extent) {
    Ok(Some(row)) => row
    Ok(None) => return Err(absent)
    Err(issue) => return Err(issue)
  }
  guard selected.key == key &&
    selected.revision == 0L &&
    selected.body.length().to_int64() == extent &&
    decode_client_relation_sample_start(selected.body) is Some(original) &&
    original.run_definition_cid == definition_cid &&
    original.namespace_id == namespace_id &&
    original.authority_scope_cid ==
    client_request_authority_scope_cid(run.request) &&
    original.submitted_intent_cid == client_submitted_intent_cid(self.intent) &&
    original.start_revision.to_int64() <= self.revision else {
    return Err(absent)
  }
  let lookup_expires_at = if include_lookup_expiry {
    let target = self.deadline_point()
    let deadline = match
      read(target.key.namespace_name, target.key.key, target.max_body_bytes) {
      Ok(Some(row)) => row
      Ok(None) => return Err(absent)
      Err(issue) => return Err(issue)
    }
    guard deadline.key == key &&
      deadline.revision == 0L &&
      client_request_lookup_deadline_expiry(reference, definition_cid, deadline)
      is Some(expires) else {
      return Err(absent)
    }
    Some(expires)
  } else {
    None
  }
  let terminal = match self.state {
    Some(state) => @checkpoint.run_outcome_terminal(state.status)
    None => false
  }
  Ok({
    original,
    compiled_plan_cid,
    valid_until,
    lookup_expires_at,
    cancellation_requested: run.cancellation_requested(),
    terminal,
  })
}

///|
#derive(Eq)
pub(all) struct ClientRelationSampleAdoption {
  run_definition_cid : String
  sample_ref_cid : String
  source_generation_cid : String
  original_capture_cid : String
  emission_provenance_cid : String
  output_port_id : String
  expires_at : Int64
  journal_receipt_ordinal : Int64
  run_receipt_ordinal : Int64
}

///|
#derive(Eq)
pub(all) struct ClientRelationSamplePayload {
  source_generation : Bytes
  capture : Bytes
  emission : Bytes
  reference : Bytes
  relation : Bytes
}

///|
/// The receipt is first after the port so an expired observation can lend
/// only the receipt. All five payload extents are zero after retirement.
#derive(Eq)
pub(all) struct ClientRelationSampleAdoptionHeader {
  adoption : ClientRelationSampleAdoption
  receipt_bytes : Int32
  payload_bytes : FixedArray[Int32]
}

///|
pub fn client_relation_sample_adoption_extent(
  receipt : Bytes,
  payload : ClientRelationSamplePayload?,
) -> Int64 {
  let retained = CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES.to_int64() +
    receipt.length().to_int64()
  match payload {
    None => retained
    Some({ source_generation, capture, emission, reference, relation, }) =>
      retained +
      source_generation.length().to_int64() +
      capture.length().to_int64() +
      emission.length().to_int64() +
      reference.length().to_int64() +
      relation.length().to_int64()
  }
}

///|
pub fn encode_client_relation_sample_adoption(
  value : ClientRelationSampleAdoption,
  receipt : Bytes,
  payload : ClientRelationSamplePayload?,
) -> Bytes? {
  let cids = [
    value.run_definition_cid,
    value.sample_ref_cid,
    value.source_generation_cid,
    value.original_capture_cid,
    value.emission_provenance_cid,
  ]
  guard value.expires_at > 0L &&
    value.run_receipt_ordinal > 0L &&
    value.journal_receipt_ordinal >= value.run_receipt_ordinal &&
    cids.all(valid_client_request_cid) &&
    valid_client_request_cid(value.output_port_id) &&
    !receipt.is_empty() else {
    return None
  }
  let wires : FixedArray[Bytes] = match payload {
    Some({ source_generation, capture, emission, reference, relation, }) => {
      let wires : FixedArray[Bytes] = [
        source_generation, capture, emission, reference, relation,
      ]
      guard wires.all(wire => !wire.is_empty()) else { return None }
      wires
    }
    None => [b"", b"", b"", b"", b""]
  }
  let extent = client_relation_sample_adoption_extent(receipt, payload)
  guard extent <= 2147483647L else { return None }
  let body = @buffer.Buffer(capacity=extent.to_int())
  for cid in cids {
    body.write_bytesview(@utf8.encode(cid))
  }
  // Ordinals are big endian so SQLite can compare original ordinals
  // directly in the same order as the old integer columns.
  body.write_int64_be(value.expires_at)
  body.write_int64_be(value.journal_receipt_ordinal)
  body.write_int64_be(value.run_receipt_ordinal)
  let port = @utf8.encode(value.output_port_id)
  body.write_int_be(port.length())
  body.write_int_be(receipt.length())
  for wire in wires {
    body.write_int_be(wire.length())
  }
  body.write_bytesview(port)
  body.write_bytesview(receipt)
  for wire in wires {
    body.write_bytesview(wire)
  }
  Some(body.to_bytes())
}

///|
pub fn decode_client_relation_sample_adoption_header(
  header : BytesView,
  body_bytes : Int64,
) -> ClientRelationSampleAdoptionHeader? {
  let port_start = SAMPLE_ADOPTION_HEADER_BYTES
  guard header.length() == CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES &&
    header.unsafe_read_uint32_be(379).reinterpret_as_int() == SAMPLE_CID_BYTES &&
    read_sample_cid(header, 0) is Some(run_definition_cid) &&
    read_sample_cid(header, 71) is Some(sample_ref_cid) &&
    read_sample_cid(header, 142) is Some(source_generation_cid) &&
    read_sample_cid(header, 213) is Some(original_capture_cid) &&
    read_sample_cid(header, 284) is Some(emission_provenance_cid) &&
    read_sample_cid(header, port_start) is Some(output_port_id) else {
    return None
  }
  let expires_at = header.unsafe_read_uint64_be(355).reinterpret_as_int64()
  let journal_receipt_ordinal = header
    .unsafe_read_uint64_be(363)
    .reinterpret_as_int64()
  let run_receipt_ordinal = header
    .unsafe_read_uint64_be(371)
    .reinterpret_as_int64()
  let receipt_bytes = header.unsafe_read_uint32_be(383).reinterpret_as_int()
  let payload_bytes = FixedArray::makei(5, index => {
    header.unsafe_read_uint32_be(387 + index * 4).reinterpret_as_int()
  })
  let total = payload_bytes.fold(
    init=header.length().to_int64() + receipt_bytes.to_int64(),
    (sum, size) => sum + size.to_int64(),
  )
  guard total == body_bytes &&
    expires_at > 0L &&
    run_receipt_ordinal > 0L &&
    journal_receipt_ordinal >= run_receipt_ordinal &&
    receipt_bytes > 0 &&
    (
      payload_bytes.all(size => size > 0) ||
      payload_bytes.all(size => size == 0)
    ) else {
    return None
  }
  Some({
    adoption: {
      run_definition_cid,
      sample_ref_cid,
      source_generation_cid,
      original_capture_cid,
      emission_provenance_cid,
      output_port_id,
      expires_at,
      journal_receipt_ordinal,
      run_receipt_ordinal,
    },
    receipt_bytes,
    payload_bytes,
  })
}

///|
/// Retain the exact receipt and metadata. The reader supplies only the
/// measured prefix and receipt, so retirement never copies the five wires.
pub fn retire_client_relation_sample_adoption(
  prefix_and_receipt : BytesView,
  body_bytes : Int64,
) -> Bytes? {
  let prefix_bytes = CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES
  guard prefix_and_receipt.length() > prefix_bytes &&
    decode_client_relation_sample_adoption_header(
      prefix_and_receipt[:prefix_bytes],
      body_bytes,
    )
    is Some(header) &&
    prefix_and_receipt.length() - prefix_bytes == header.receipt_bytes &&
    header.payload_bytes[0] > 0 else {
    return None
  }
  encode_client_relation_sample_adoption(
    header.adoption,
    prefix_and_receipt[prefix_bytes:].to_owned(),
    None,
  )
}
