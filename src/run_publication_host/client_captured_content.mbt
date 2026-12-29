///|
/// Candidate provenance borrows the original checked keyed Source request.
/// It is not another acquisition, ledger, byte owner or Source completion.
struct ClientCapturedContent {
  acquisition : ClientKeyedAcquisition
  request : ClientKeyedRequest?
  candidate : @publication.CapturedContentReference
  run_definition : @publication.PublicationContract?
  capture_authority_cid : String
}

///|
fn client_captured_content_schema_media_matches(
  schema : @schema.Schema,
  observed_media_type : String,
) -> Bool {
  let mut contents = 0
  for field in @schema.fields(schema) {
    if field.contract.shape is @contract.ContentRef(media_type=expected) {
      if expected is Some(required) && required != observed_media_type {
        return false
      }
      contents += 1
    }
  }
  contents == 1
}

///|
fn client_captured_content_request_facts(
  acquisition : ClientKeyedAcquisition,
  request : ClientKeyedRequest,
) -> Result[
  @planning.QuerySourceEvidenceFacts,
  @publication.GeneratedContentReferenceIssue,
] {
  if !client_keyed_request_matches_acquisition(request, acquisition) ||
    request.attempts < 1L ||
    request.io_complete ||
    request.left.lookup_issue is Some(_) {
    return Err(InvalidBinding("source_request"))
  }
  guard client_keyed_acquisition_source_evidence_facts(acquisition)
    is Some(facts) else {
    return Err(InvalidBinding("source_facts"))
  }
  Ok(facts)
}

///|
fn prepare_client_captured_content_bound(
  acquisition : ClientKeyedAcquisition,
  request : ClientKeyedRequest,
  facts : @planning.QuerySourceEvidenceFacts,
  binding : @publication.GeneratedContentBinding,
  media_type : String,
  content_cid : String,
  size_bytes : Int32,
  limits : @values.ReferenceLimits,
) -> Result[ClientCapturedContent, @publication.GeneratedContentReferenceIssue] {
  if binding.effective_data_policy_cid != facts.source_data_policy_cid ||
    binding.data_classification != facts.data_classification {
    return Err(InvalidBinding("source_policy"))
  }
  let observed_media_type = match
    @contract.normalize_content_media_type_case(media_type, 256) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding("reported_media_type"))
  }
  let schema = match
    @query.keyed_response_input_schema(
      acquisition.owner,
      acquisition.binding.join,
      request.request,
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding("source_schema"))
  }
  // The declared Content column may leave MIME unrefined. Its actual report
  // is still validated above and retained below; a declared refinement must
  // match. Provider metadata cannot invent or narrow that Source contract.
  if !client_captured_content_schema_media_matches(schema, observed_media_type) {
    return Err(InvalidBinding("source_media_type"))
  }
  @publication.prepare_captured_content_reference(
    binding, media_type, content_cid, size_bytes, limits,
  ).map(candidate => {
    acquisition,
    request: Some(request),
    candidate,
    run_definition: None,
    capture_authority_cid: binding.capture_authority_cid,
  })
}

///|
/// Installed capture keeps the original compilation and its admitted lifetime.
/// A compatible independently prepared Program or renewed definition cannot
/// substitute for this Run. The generic candidate is still used by isolated
/// Source adapters; production dispatch uses this Run-bound entry point.
pub fn prepare_client_run_captured_content(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  acquisition : ClientKeyedAcquisition,
  request : ClientKeyedRequest,
  binding_wire : String,
  media_type : String,
  content_cid : String,
  size_bytes : Int32,
  limits : @values.ReferenceLimits,
) -> Result[ClientCapturedContent, @publication.GeneratedContentReferenceIssue] {
  if !client_run_captured_content_matches(compiled, definition, acquisition) {
    return Err(InvalidBinding("source_run"))
  }
  @publication.parse_content_reference_binding(binding_wire, limits).bind(binding => {
    prepare_client_run_captured_content_bound(
      definition, acquisition, request, binding, media_type, content_cid, size_bytes,
      limits,
    )
  })
}

///|
/// The fixed Store borrows the typed binding from the original Host. Wire
/// consumers use the same Run, request and media checks after admission.
pub fn prepare_client_run_captured_content_with_binding(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  acquisition : ClientKeyedAcquisition,
  request : ClientKeyedRequest,
  binding : @publication.GeneratedContentBinding,
  media_type : String,
  content_cid : String,
  size_bytes : Int32,
  limits : @values.ReferenceLimits,
) -> Result[ClientCapturedContent, @publication.GeneratedContentReferenceIssue] {
  if !client_run_captured_content_matches(compiled, definition, acquisition) {
    return Err(InvalidBinding("source_run"))
  }
  prepare_client_run_captured_content_bound(
    definition, acquisition, request, binding, media_type, content_cid, size_bytes,
    limits,
  )
}

///|
fn client_run_captured_content_matches(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  acquisition : ClientKeyedAcquisition,
) -> Bool {
  let matches = match compiled.compilation {
    Effects(allowed) =>
      client_keyed_acquisition_matches_effect_program(
        acquisition,
        allowed.compilation.owner,
      )
    _ => client_keyed_acquisition_matches_program(acquisition, compiled.owner)
  }
  matches && check_client_compiled_run_definition(compiled, definition) is Ok(_)
}

///|
fn prepare_client_run_captured_content_bound(
  definition : @publication.PublicationContract,
  acquisition : ClientKeyedAcquisition,
  request : ClientKeyedRequest,
  binding : @publication.GeneratedContentBinding,
  media_type : String,
  content_cid : String,
  size_bytes : Int32,
  limits : @values.ReferenceLimits,
) -> Result[ClientCapturedContent, @publication.GeneratedContentReferenceIssue] {
  guard @publication.run_definition_lifetime(definition) is Some((_, until)) &&
    binding.expires_at == Some(until) else {
    return Err(InvalidBinding("source_run_lifetime"))
  }
  client_captured_content_request_facts(acquisition, request).bind(facts => {
    prepare_client_captured_content_bound(
      acquisition, request, facts, binding, media_type, content_cid, size_bytes,
      limits,
    ).map(value => { ..value, run_definition: Some(definition), })
  })
}

///|
/// Restore only the reference metadata bound to this reconstructed original
/// Run and checked Source port. Authenticated inventory and physical byte
/// custody still belong to the installing Host/Store and ReferenceIssuer.
/// In particular, this does not manufacture a request, attempt or completion.
pub fn prepare_client_stored_run_captured_content(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  acquisition : ClientKeyedAcquisition,
  original_wire : String,
  binding_wire : String,
  limits : @values.ReferenceLimits,
) -> Result[ClientCapturedContent, @publication.GeneratedContentReferenceIssue] {
  if !client_run_captured_content_matches(compiled, definition, acquisition) {
    return Err(InvalidBinding("source_run"))
  }
  let binding = match
    @publication.parse_content_reference_binding(binding_wire, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication.run_definition_lifetime(definition) is Some((_, until)) &&
    binding.expires_at == Some(until) else {
    return Err(InvalidBinding("source_run_lifetime"))
  }
  guard client_keyed_acquisition_source_evidence_facts(acquisition)
    is Some(facts) else {
    return Err(InvalidBinding("source_facts"))
  }
  if binding.effective_data_policy_cid != facts.source_data_policy_cid ||
    binding.data_classification != facts.data_classification {
    return Err(InvalidBinding("source_policy"))
  }
  let candidate = match
    @publication.prepare_stored_captured_content_reference(
      original_wire, binding, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let schema = match
    @query.keyed_response_port_schema(
      acquisition.owner,
      acquisition.binding.join,
    ) {
    Ok(value) => value
    Err(_) => return Err(InvalidBinding("source_schema"))
  }
  // The candidate reconstructed its full original report and envelope. Check
  // its projected MIME against the original checked response, without issuing
  // a second candidate from that expected string and discarding the report.
  let media_type = @publication.captured_content_reference_media_type(candidate)
  if !client_captured_content_schema_media_matches(schema, media_type) {
    return Err(InvalidBinding("source_media_type"))
  }
  Ok({
    acquisition,
    request: None,
    candidate,
    run_definition: Some(definition),
    capture_authority_cid: binding.capture_authority_cid,
  })
}

///|
/// The existing physical Store retains one exact capture for the original Run.
/// This private holding identity is distinct from byte CID and Ref CID.
pub fn client_captured_content_holding_cid(
  value : ClientCapturedContent,
) -> String? {
  guard value.run_definition is Some(definition) else { return None }
  captured_content_byte_holding_cid(
    definition,
    value.candidate,
    value.capture_authority_cid,
  )
}

///|
/// The already authenticated, saved STORE row provides the original policy
/// and capture subject. Restore the issuer binding against the same Run's
/// scope and lifetime, then derive the original holding, without reopening
/// acquisition or treating the row as proof that the holding is still present.
pub fn prepare_client_saved_store_content_capture(
  definition : @publication.PublicationContract,
  namespace_id : String,
  store : String,
  scope : String,
  original_wire : String,
  limits : @values.ReferenceLimits,
) -> Result[
  (@publication.CapturedContentReference, String)?,
  @publication.GeneratedContentReferenceIssue,
] {
  guard @publication.run_definition_lifetime(definition) is Some((_, expires)) else {
    return Err(InvalidBinding("source_run_lifetime"))
  }
  let (availability, issuer) = local_captured_content_storage_policy(
    store,
    scope,
    @publication.publication_contract_identity(definition),
    expires,
  ) catch {
    _ => return Err(Encoding)
  }
  @publication.prepare_saved_store_captured_content_reference(
    original_wire, namespace_id, store, scope, expires, availability, issuer, limits,
  ).bind(value => {
    guard value is Some((candidate, authority)) else { return Ok(None) }
    guard captured_content_byte_holding_cid(definition, candidate, authority)
      is Some(holding) else {
      return Err(Encoding)
    }
    Ok(Some((candidate, holding)))
  })
}

///|
fn captured_content_byte_holding_cid(
  definition : @publication.PublicationContract,
  candidate : @publication.CapturedContentReference,
  capture_authority_cid : String,
) -> String? {
  let (store, _, _, _) = @publication.captured_content_reference_storage(
    candidate,
  )
  try {
    let writer = @encode.hashing_writer(2048, 64, 2)
    @encode.begin_object(writer)
    for
      (key, item) in [
        ("capture_authority_cid", capture_authority_cid),
        (
          "content_ref_cid",
          @publication.captured_content_reference_identity(candidate),
        ),
        ("role", "captured_content_bytes"),
        (
          "run_definition_cid",
          @publication.publication_contract_identity(definition),
        ),
        ("store_authority_cid", store),
        ("version", "actql-content-private-holding/0.1"),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, item)
    }
    @encode.end_object(writer)
    Some("sha256:" + @encode.finish_hash(writer))
  } catch {
    _ => None
  }
}

///|
/// Canonical node ceiling of one installed Run-owned captured reference.
pub fn client_captured_content_reference_node_limit() -> Int32 {
  256
}

///|
/// One sequential capture frame overlaps canonical candidate/issued/row wire,
/// bounded JSON trees and the original Store handles. Completed rows retain
/// their own charged values; this frame also retains the bounded original
/// reference inventory used by the existing fixed-input continuation.
/// These are conservative logical slots, not an allocator or RSS claim.
pub fn client_captured_content_workspace_capacity(
  max_bytes : Int32,
  inventory_count~ : Int32 = 0,
  inventory_wire_units~ : Int64? = None,
) -> (Int64, Int64)? {
  if max_bytes < 1 || max_bytes > 1048576 || inventory_count < 0 {
    return None
  }
  let wires = max_bytes.to_int64() * 8L
  let trees = client_captured_content_reference_node_limit().to_int64() * 64L
  // Two returned-object reference slots forward the SAME keyed frame through
  // the prefix and completed-computation projections. They coexist with the
  // frame until its original cleanup; no wrapper, capability or bytes copy.
  let owner_handoff = 2L * 8L
  let control_slots = 32L * 8L + owner_handoff
  // One full bounded constructor frame coexists with every retained Ref.
  // Installed measured inventories supply actual canonical UTF-16 extents;
  // unseen policy maxima are not allocated once per completed reference.
  // Keep the complete legacy quote for callers without that measurement.
  let units = inventory_wire_units.unwrap_or(
    inventory_count.to_int64() * max_bytes.to_int64(),
  )
  if units < 0L || units > inventory_count.to_int64() * max_bytes.to_int64() {
    return None
  }
  // Candidate/issued/row wire and snapshot aliases have the same eight-copy
  // overlap. Each bounded Ref keeps all 256 tree slots and its original
  // inventory/Map controls; actual Store bytes/holdings stay separately owned.
  let inventory = 8L * units + inventory_count.to_int64() * (trees + 1024L)
  Some(
    (
      wires + trees + control_slots + inventory,
      wires + trees + 4096L + owner_handoff + inventory,
    ),
  )
}

///|
/// Borrow the SAME Common capture candidate for the selected physical Store.
/// This neither reparses its wire nor issues reference/Run/read authority.
pub fn client_captured_content_candidate(
  value : ClientCapturedContent,
) -> @publication.CapturedContentReference {
  value.candidate
}

///|
pub fn client_captured_content_wire(value : ClientCapturedContent) -> String {
  @publication.captured_content_reference_wire(value.candidate)
}

///|
pub fn client_captured_content_identity(
  value : ClientCapturedContent,
) -> String {
  @publication.captured_content_reference_identity(value.candidate)
}

///|
pub fn client_captured_content_storage(
  value : ClientCapturedContent,
) -> (String, String, String, Int32) {
  @publication.captured_content_reference_storage(value.candidate)
}

///|
pub fn issue_client_captured_content(
  value : ClientCapturedContent,
  issuer : @values.ReferenceIssuer,
  limits : @values.ReferenceLimits,
) -> Result[@values.CheckedValue, @publication.GeneratedContentReferenceIssue] {
  if value.request is Some(request) {
    if !client_keyed_request_matches_acquisition(request, value.acquisition) ||
      request.left.lookup_issue is Some(_) {
      return Err(InvalidBinding("source_request"))
    }
  } else if value.run_definition is None {
    return Err(InvalidBinding("source_run"))
  }
  @publication.issue_captured_content_reference(value.candidate, issuer, limits)
}

///|
pub const CLIENT_CAPTURED_CONTENT_CUSTODY_VERSION : String = "actql-native-captured-content-custody/0.1"

///|
pub(all) enum ClientCapturedContentCustodyState {
  PendingContent
  SealedContent((String, String, String))
  RetiringContent((String, String, String))
  RetiredContent
}

///|
/// Encode the stored holding. The file port supplies the existing mark fields.
pub fn client_captured_content_custody_body(
  holding : String,
  wire : String,
  state : ClientCapturedContentCustodyState,
  max_bytes : Int32,
) -> Bytes? {
  let (phase, mark) = match state {
    PendingContent => ("pending", None)
    SealedContent(mark) => ("sealed", Some(mark))
    RetiringContent(mark) => ("retiring", Some(mark))
    RetiredContent => ("retired", None)
  }
  try {
    let writer = @encode.writer(max_bytes, 64, 2)
    @encode.begin_array(writer)
    @encode.string_value(writer, CLIENT_CAPTURED_CONTENT_CUSTODY_VERSION)
    @encode.string_value(writer, holding)
    @encode.string_value(writer, wire)
    @encode.string_value(writer, phase)
    if mark is Some((first, second, third)) {
      @encode.string_value(writer, first)
      @encode.string_value(writer, second)
      @encode.string_value(writer, third)
    }
    @encode.end_array(writer)
    Some(@utf8.encode(@encode.finish(writer)))
  } catch {
    _ => None
  }
}

///|
pub(all) enum ClientCapturedContentRecord {
  CapturedContentCleanupPending
  CapturedContentRetired
  CapturedContentSealed(String, UInt64, UInt64, Int64)
}

///|
/// A pending or retiring row still holds its reservation. A sealed or retired
/// row must match the canonical original at its expected revision.
pub fn read_client_captured_content_record(
  holding : String,
  revision : Int64,
  body : Bytes,
  max_bytes : Int32,
) -> ClientCapturedContentRecord? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: max_bytes,
      max_nodes: 8,
      max_depth: 2,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 8,
      max_depth: 2,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(record) else {
    return None
  }
  let field = index => {
    @decode.element_at(record, index).bind(child => {
      @decode.text(child).to_option()
    })
  }
  guard field(0) == Some(CLIENT_CAPTURED_CONTENT_CUSTODY_VERSION) &&
    field(1) == Some(holding) &&
    field(2) is Some(wire) &&
    field(3) is Some(phase) else {
    return None
  }
  match (phase, revision, @decode.array_length(record)) {
    ("pending" | "retiring", _, _) => Some(CapturedContentCleanupPending)
    ("retired", 1L | 3L, Some(4)) =>
      if client_captured_content_custody_body(
          holding,
          wire,
          RetiredContent,
          max_bytes,
        ) ==
        Some(body) {
        Some(CapturedContentRetired)
      } else {
        None
      }
    ("sealed", 1L, Some(7)) => {
      guard field(4) is Some(first) &&
        field(5) is Some(second) &&
        field(6) is Some(third) else {
        return None
      }
      try {
        let first = @string.parse_uint64(first)
        let second = @string.parse_uint64(second)
        let third = @string.parse_int64(third)
        let mark = (first.to_string(), second.to_string(), third.to_string())
        guard client_captured_content_custody_body(
            holding,
            wire,
            SealedContent(mark),
            max_bytes,
          ) ==
          Some(body) else {
          return None
        }
        Some(CapturedContentSealed(wire, first, second, third))
      } catch {
        _ => None
      }
    }
    _ => None
  }
}

///|
/// Names and record bodies selected once for the original captured holding.
/// The Store still owns its quota, file and write scope.
pub struct ClientCapturedContentStoragePlan {
  quota_key : String
  staging_name : String
  file_name : String
  pending : Bytes
  retired : Bytes
}

///|
pub(all) enum ClientCapturedContentStorageIssue {
  CapturedContentHoldingInvalid
  CapturedContentRecordEncoding
}

///|
pub fn prepare_client_captured_content_storage(
  holding : String,
  wire : String,
  max_record_bytes : Int32,
) -> Result[ClientCapturedContentStoragePlan, ClientCapturedContentStorageIssue] {
  guard @publication.valid_contract_cid(holding) else {
    return Err(CapturedContentHoldingInvalid)
  }
  guard client_captured_content_custody_body(
      holding,
      wire,
      PendingContent,
      max_record_bytes,
    )
    is Some(pending) &&
    client_captured_content_custody_body(
      holding,
      wire,
      RetiredContent,
      max_record_bytes,
    )
    is Some(retired) else {
    return Err(CapturedContentRecordEncoding)
  }
  let suffix = holding[7:].to_owned()
  Ok({
    quota_key: "captured-content:" + holding,
    staging_name: "captured-pending-" + suffix,
    file_name: "captured-content-" + suffix,
    pending,
    retired,
  })
}
