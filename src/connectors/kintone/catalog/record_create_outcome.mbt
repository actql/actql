///|
/// Typed provider DATA for exactly one original CREATE request. The saved
/// response, Preview, dispatch claim and terminal Ledger remain their owners'.
pub struct RecordCreateEffectOutcome {
  priv request : RecordCreateRequest
  priv response : RecordCreateAcknowledgement
  priv document : @encode.EncodedDocument
}

///|
pub fn project_record_create_effect_outcome(
  request : RecordCreateRequest,
  response : RecordCreateAcknowledgement,
  limits : RecordMutationLimits,
) -> Result[RecordCreateEffectOutcome, RecordMutationIssue] {
  project_record_create_effect_outcome_for_operation(
    request,
    response,
    limits,
    CreatedRecord,
  )
}

///|
// The original keyed UPSERT issuer selects this branch before response
// decoding. Standalone CREATE retains its exact original wire.
fn project_record_create_effect_outcome_for_operation(
  request : RecordCreateRequest,
  response : RecordCreateAcknowledgement,
  limits : RecordMutationLimits,
  operation : RecordEffectOutcomeOperation,
) -> Result[RecordCreateEffectOutcome, RecordMutationIssue] {
  if !mutation_limits_valid(limits) {
    return Err(InvalidLimits)
  }
  if !record_create_request_is_original(request) ||
    !record_create_acknowledgement_is_original(response) ||
    !physical_equal(response.request, request) ||
    request.records.length() != 1 ||
    response.records.length() != 1 {
    return Err(UncorrelatedResult)
  }
  let (id, revision) = response.records[0]
  encode_record_effect_outcome(id, revision, operation, limits).map(document => {
    request,
    response,
    document,
  })
}

///|
pub fn record_create_effect_outcome_wire(
  value : RecordCreateEffectOutcome,
) -> String {
  @encode.document_text(value.document)
}

///|
pub fn record_create_effect_outcome_response_sha256(
  value : RecordCreateEffectOutcome,
) -> String {
  value.response.response_sha256
}

///|
pub fn record_create_effect_outcome_matches_request(
  value : RecordCreateEffectOutcome,
  request : RecordCreateRequest,
) -> Bool {
  physical_equal(value.request, request) &&
  physical_equal(value.response.request, request)
}
