///|
/// Closed protocol values embedded by Run Receipt and Captured Run. They are
/// admitted independently so a later publisher cannot invent or rewrite Run
/// admission and observation evidence while constructing the outer chain.
struct RunEvidenceValue {
  name : String
  identity : String
  wire : String
  value : @json.CanonicalValue
  wire_usage : (Int32, Int32, Int32)?
}

///|
#derive(Eq, Debug)
pub(all) enum RunEvidenceValueIssue {
  UnknownRunEvidence
  RunEvidenceInvalidLimits
  RunEvidenceInvalidWire
  RunEvidenceInvalidShape
  RunEvidenceIdentityAlreadyPresent
  RunEvidenceIdentityMissing
  RunEvidenceIdentityMismatch
  RunEvidenceEncoding
  RunEvidenceReferenceMismatch(String)
  RunEvidenceContract(PublicationContractIssue)
  FileListingEvidenceCapacity
}

///|
fn run_evidence_identity_field(name : String) -> String? {
  match name {
    "invocation_bindings" => Some("invocation_bindings_cid")
    "bound_invocation_template" => Some("bound_invocation_template_cid")
    "prepared_invocation" => Some("prepared_invocation_cid")
    "run_authorization" => Some("run_authorization_cid")
    "observation_set" => Some("observation_set_cid")
    "content_generation" => Some("generation_cid")
    "content_evidence" => Some("evidence_cid")
    "content_input_artifact" => Some("input_artifact_cid")
    "normalization_journal" => Some("journal_cid")
    "source_evidence" => Some("source_evidence_cid")
    "source_input_logical" => Some("input_logical_cid")
    "authoring_context" => Some("authoring_context_cid")
    "model_invocation_evidence" => Some("model_invocation_evidence_cid")
    "model_capture_bundle" => Some("bundle_cid")
    "model_slot_capture" => Some("self_cid")
    "model_invocation_scope"
    | "model_provider_binding"
    | "model_response_profile"
    | "model_raw_capture_policy"
    | "model_raw_response"
    | "model_original_storage_binding"
    | "model_journal_entry"
    | "model_journal_settlement"
    | "model_dispatch_authority"
    | "model_call_attempt"
    | "model_attempt_accounting"
    | "model_attempt_outcome"
    | "model_attachment_admission" => Some("self_cid")
    "run_review_projection" | "review_projection" =>
      Some("review_projection_cid")
    "model_effective_inputs" => Some("effective_inputs_cid")
    "model_input_artifact" => Some("input_artifact_cid")
    "model_input_key" => Some("input_key_cid")
    "model_call_slot" => Some("model_call_slot_cid")
    _ => generated_interactive_identity_field(name)
  }
}

///|
/// Add the registered self CID's wire geometry to the same measured body
/// that issuance seals. No identity or encoded bytes are created here.
pub fn measure_run_evidence_identity(
  writer : @encode.Writer,
  name : String,
) -> Bool raise @encode.EncodeFailure {
  guard run_evidence_identity_field(name) is Some(field) else { return false }
  @encode.key(writer, field)
  @encode.emit_measurement(writer, ("sha256:".length() + 64 + 2, 1, 0))
  true
}

///|
fn run_evidence_value(
  name : String,
  identity_field : String,
  value : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  if name == "source_evidence" &&
    !completed_file_listing_reports_consistent(value, max_wire_bytes) {
    return Err(RunEvidenceReferenceMismatch("file_listing_reports"))
  }
  guard optional_string(@json.object_field(value, identity_field))
    is Some(identity) else {
    return Err(RunEvidenceIdentityMissing)
  }
  guard @json.object_without_field(value, identity_field) is Some(preimage) else {
    return Err(RunEvidenceIdentityMissing)
  }
  let expected = @json.cid_value(preimage, max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  if expected != identity {
    return Err(RunEvidenceIdentityMismatch)
  }
  let (wire, wire_bytes, wire_nodes, wire_depth) = @json.stringify_value_with_usage(
    value, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  Ok({
    name,
    identity,
    wire,
    value,
    wire_usage: Some((wire_bytes, wire_nodes, wire_depth)),
  })
}

///|
/// Measure the same body before its writer runs, including the registered
/// self-CID field added by sealing. The measured value carries no authority.
pub fn measure_run_evidence_body(
  name : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> (Int32, Int32, Int32) raise @encode.EncodeFailure {
  guard run_evidence_identity_field(name) is Some(field) else {
    raise @encode.InvalidStructure
  }
  measure_sealed_protocol_body(field, max_bytes, max_nodes, max_depth, emit)
}

///|
fn measure_sealed_protocol_body(
  field : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  emit : (@encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> (Int32, Int32, Int32) raise @encode.EncodeFailure {
  let writer = @encode.measuring_writer(max_bytes, max_nodes, max_depth)
  errdefer @encode.cancel_writer(writer)
  emit(writer)
  let (bytes, nodes, depth) = @encode.finish_measurement_usage(writer)
  guard sealed_protocol_body_usage(field, bytes, nodes, depth) is Some(usage) else {
    raise @encode.OutputLimit
  }
  usage
}

///|
fn sealed_protocol_body_usage(
  field : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> (Int32, Int32, Int32)? {
  // One comma, the quoted key, a colon and the quoted 71-byte CID.
  let seal = 77 + field.length()
  if bytes > 2147483647 - seal || nodes == 2147483647 {
    return None
  }
  Some((bytes + seal, nodes + 1, depth))
}

///|
/// Establish a closed embedded value and its self identity from a body that
/// omits exactly the registered identity field.
pub fn seal_run_evidence_value(
  name : String,
  body_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  seal_run_evidence_value_with_identity(
    name, body_wire, max_wire_bytes, max_nodes, max_depth, @json.cid_value,
  )
}

///|
// Keep the identity calculation local to issuance. External complete values
// still use run_evidence_value to verify their supplied identity.
fn seal_run_evidence_value_with_identity(
  name : String,
  body_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  identify : (@json.CanonicalValue, Int32, Int32, Int32) -> String raise @encode.EncodeFailure,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  guard run_evidence_identity_field(name) is Some(identity_field) else {
    return Err(UnknownRunEvidence)
  }
  if max_wire_bytes < 1 || max_nodes < 2 || max_depth < 1 {
    return Err(RunEvidenceInvalidLimits)
  }
  let body = match
    parse_contract_wire(
      body_wire,
      max_wire_bytes,
      max_nodes - 1,
      max_depth,
      data_keys=generated_interactive_protocol_schema(name) ||
        name == "review_projection" ||
        name == "model_capture_bundle" ||
        name == "model_journal_entry" ||
        name == "model_journal_settlement",
    ) {
    Ok(value) => value
    Err(_) => return Err(RunEvidenceInvalidWire)
  }
  seal_original_run_evidence_body(
    name, identity_field, body, max_wire_bytes, max_nodes, max_depth, identify, @json.stringify_value_with_usage,
  )
}

///|
/// The caller owns the closed, admitted DATA and funds validation of both
/// shapes. Meter both canonical emissions with its synchronous work view.
pub fn seal_typed_run_evidence_value(
  name : String,
  body : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  work : (Int32) -> Bool,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  guard run_evidence_identity_field(name) is Some(identity_field) else {
    return Err(UnknownRunEvidence)
  }
  if max_wire_bytes < 1 || max_nodes < 2 || max_depth < 1 {
    return Err(RunEvidenceInvalidLimits)
  }
  seal_original_run_evidence_body(
    name,
    identity_field,
    body,
    max_wire_bytes,
    max_nodes,
    max_depth,
    (value, bytes, nodes, depth) => {
      let writer = @encode.work_hashing_writer(bytes, nodes, depth, work)
      @json.emit_value(value, writer)
      "sha256:" + @encode.finish_hash(writer)
    },
    (value, bytes, nodes, depth) => {
      let writer = @encode.work_writer(bytes, nodes, depth, work)
      @json.emit_value(value, writer)
      let document = @encode.finish_document(writer)
      let (bytes, nodes, depth) = @encode.document_usage(document)
      (@encode.document_text(document), bytes, nodes, depth)
    },
  )
}

///|
fn seal_original_run_evidence_body(
  name : String,
  identity_field : String,
  body : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  identify : (@json.CanonicalValue, Int32, Int32, Int32) -> String raise @encode.EncodeFailure,
  encode : (@json.CanonicalValue, Int32, Int32, Int32) -> (
    String,
    Int32,
    Int32,
    Int32,
  ) raise @encode.EncodeFailure,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  if @json.object_field(body, identity_field) is Some(_) {
    return Err(RunEvidenceIdentityAlreadyPresent)
  }
  if !validate_generated_protocol_shape(
      name,
      body,
      false,
      max_wire_bytes,
      max_nodes - 1,
      max_depth,
    ) {
    return Err(RunEvidenceInvalidShape)
  }
  let identity = identify(body, max_wire_bytes, max_nodes - 1, max_depth) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  guard @json.object_with_string_field(body, identity_field, identity)
    is Some(complete) else {
    return Err(RunEvidenceInvalidShape)
  }
  if !validate_generated_protocol_shape(
      name, complete, true, max_wire_bytes, max_nodes, max_depth,
    ) {
    return Err(RunEvidenceInvalidShape)
  }
  if name == "source_evidence" &&
    !completed_file_listing_reports_consistent(complete, max_wire_bytes) {
    return Err(RunEvidenceReferenceMismatch("file_listing_reports"))
  }
  // This exact body just supplied the identity above. Appending that field
  // cannot change its preimage; do not remove it and hash the body again.
  // The full completed wire still has its own original output bounds.
  let (wire, wire_bytes, wire_nodes, wire_depth) = encode(
    complete, max_wire_bytes, max_nodes, max_depth,
  ) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  Ok({
    name,
    identity,
    wire,
    value: complete,
    wire_usage: Some((wire_bytes, wire_nodes, wire_depth)),
  })
}

///|
/// Admit existing complete evidence without repairing absent fields or
/// replacing its self identity.
pub fn admit_run_evidence_value(
  name : String,
  complete_wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  guard run_evidence_identity_field(name) is Some(identity_field) else {
    return Err(UnknownRunEvidence)
  }
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(RunEvidenceInvalidLimits)
  }
  let complete = match
    parse_contract_wire(
      complete_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
      data_keys=generated_interactive_protocol_schema(name) ||
        name == "review_projection" ||
        name == "model_capture_bundle" ||
        name == "model_journal_entry" ||
        name == "model_journal_settlement",
    ) {
    Ok(value) => value
    Err(_) => return Err(RunEvidenceInvalidWire)
  }
  if !validate_generated_protocol_shape(
      name, complete, true, max_wire_bytes, max_nodes, max_depth,
    ) {
    return Err(RunEvidenceInvalidShape)
  }
  if generated_interactive_protocol_schema(name) ||
    name == "review_projection" ||
    [
      "model_response_profile", "model_raw_capture_policy", "model_raw_response",
      "model_original_storage_binding", "model_journal_entry", "model_journal_settlement",
    ].contains(name) {
    let canonical = @json.stringify_value(
      complete, max_wire_bytes, max_nodes, max_depth,
    ) catch {
      _ => return Err(RunEvidenceEncoding)
    }
    if canonical != complete_wire {
      return Err(RunEvidenceInvalidWire)
    }
  }
  run_evidence_value(
    name, identity_field, complete, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
pub fn run_evidence_value_name(value : RunEvidenceValue) -> String {
  value.name
}

///|
pub fn run_evidence_value_identity(value : RunEvidenceValue) -> String {
  value.identity
}

///|
pub fn run_evidence_value_json(value : RunEvidenceValue) -> String {
  value.wire
}

///|
/// Borrow the immutable value already checked by Run evidence admission.
pub fn run_evidence_value_data(
  value : RunEvidenceValue,
) -> @json.CanonicalValue {
  value.value
}

///|
/// Original final-encoder dimensions, without parsing, hashing or authority.
pub fn run_evidence_value_wire_usage(
  value : RunEvidenceValue,
) -> (Int32, Int32, Int32)? {
  value.wire_usage
}

///|
/// Borrow the canonical tree of this admitted Logical Map. The compiler
/// retains this tree with its original seal and exact wire geometry.
pub fn interactive_logical_map_original(
  map : RunEvidenceValue,
) -> @json.CanonicalValue? {
  if map.name == "logical_map" {
    Some(map.value)
  } else {
    None
  }
}

///|
/// Embed a previously admitted value without a caller-authored text/count
/// pair. The caller selects explicit bounds for this indivisible document.
pub fn run_evidence_value_document(
  value : RunEvidenceValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @encode.EncodedDocument raise @encode.EncodeFailure {
  let writer = @encode.writer(max_bytes, max_nodes, max_depth)
  @json.emit_value(value.value, writer)
  @encode.finish_document(writer)
}

///|
pub(all) enum InvocationModelOriginals {
  NoModelSlots
  OriginalModelSlots(Array[BoundModelSlotCapture])
}

///|
pub(all) enum InvocationContentOriginals {
  NoContentGenerations
  OriginalContentGenerations(Array[BoundContentGeneration])
}

///|
/// Establish the Run-bound Invocation after the original ObservationSet
/// and its ordered evidence inventories match the Bound Invocation Template.
pub fn issue_run_invocation_from_originals(
  template : RunEvidenceValue,
  observation : RunEvidenceValue,
  models : InvocationModelOriginals,
  content : InvocationContentOriginals,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, RunEvidenceValueIssue] {
  // Refuse a field with no original owner before examining a supplied
  // inventory. A real Model inventory may contain zero call slots.
  if models is NoModelSlots &&
    (
      model_template_requires_slots(template) ||
      @json.object_field(observation.value, "model_slot_capture_cids")
      is Some(_)
    ) {
    return Err(RunEvidenceReferenceMismatch("model_slot_capture_cids"))
  }
  if content is NoContentGenerations &&
    (
      content_template_requires_generation(template) ||
      @json.object_field(observation.value, "content_generation_cids")
      is Some(_)
    ) {
    return Err(RunEvidenceReferenceMismatch("content_generation_cids"))
  }
  if content is OriginalContentGenerations(generations) {
    match
      verify_content_invocation_observation(template, observation, generations) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  if models is OriginalModelSlots(slots) {
    match verify_model_invocation_observation(template, observation, slots) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  issue_run_invocation_owned(
    template, observation, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
fn issue_run_invocation_owned(
  template : RunEvidenceValue,
  observation : RunEvidenceValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, RunEvidenceValueIssue] {
  if template.name != "bound_invocation_template" ||
    observation.name != "observation_set" {
    return Err(UnknownRunEvidence)
  }
  if contract_string_from_value(observation.value, "invocation_template_cid") !=
    Some(template.identity) {
    return Err(
      RunEvidenceReferenceMismatch("observation.invocation_template_cid"),
    )
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "invocation_template_cid")
    @encode.string_value(writer, template.identity)
    @encode.key(writer, "observation_set_cid")
    @encode.string_value(writer, observation.identity)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-run-invocation/0.1")
    @encode.end_object(writer)
  } catch {
    _ => return Err(RunEvidenceEncoding)
  }
  let body = @encode.finish(writer) catch {
    _ => return Err(RunEvidenceEncoding)
  }
  match
    seal_publication_contract(
      "run_invocation", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(RunEvidenceContract(issue))
  }
}

///|
fn contract_string_from_value(
  value : @json.CanonicalValue,
  name : String,
) -> String? {
  optional_string(@json.object_field(value, name))
}

///|
/// A tighter limit restricts the same admitted immutable value. These exact
/// construction facts grant no Source/Run/current authority and never parse,
/// hash or emit the retained value again.
pub fn run_evidence_value_fits(
  value : RunEvidenceValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  guard value.wire_usage is Some((bytes, nodes, depth)) else { return false }
  max_wire_bytes >= 1 &&
  max_nodes >= 1 &&
  max_depth >= 1 &&
  bytes <= max_wire_bytes &&
  nodes <= max_nodes &&
  depth <= max_depth
}

///|
/// Reuse an already-backed canonical subtree for interactive evidence only.
/// This runs the same complete shape and supplied self-CID checks as the wire
/// reader, then emits its bounded canonical wire. It never seals a missing CID
/// or grants the referenced execution, control, storage or resource authority.
pub fn admit_interactive_run_evidence_value(
  name : String,
  complete : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[RunEvidenceValue, RunEvidenceValueIssue] {
  if !generated_interactive_protocol_schema(name) {
    return Err(UnknownRunEvidence)
  }
  guard run_evidence_identity_field(name) is Some(identity_field) else {
    return Err(UnknownRunEvidence)
  }
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(RunEvidenceInvalidLimits)
  }
  if !validate_generated_protocol_shape(
      name, complete, true, max_wire_bytes, max_nodes, max_depth,
    ) {
    return Err(RunEvidenceInvalidShape)
  }
  run_evidence_value(
    name, identity_field, complete, max_wire_bytes, max_nodes, max_depth,
  )
}
