///|
/// Response DATA for the same original UPDATE, not a dispatch receipt or a
/// terminal Ledger transition. Saved-response/current duties stay with Host.
pub struct RecordUpdateEffectOutcome {
  priv request : RecordUpdateRequest
  priv response : RecordUpdateAcknowledgement
  priv document : @encode.EncodedDocument
}

///|
pub fn project_record_update_effect_outcome(
  request : RecordUpdateRequest,
  response : RecordUpdateAcknowledgement,
  limits : RecordMutationLimits,
) -> Result[RecordUpdateEffectOutcome, RecordMutationIssue] {
  project_record_update_effect_outcome_for_operation(
    request,
    response,
    limits,
    UpdatedRecord,
  )
}

///|
// The original keyed UPSERT issuer selects this branch before response
// decoding. Standalone UPDATE retains its exact original wire.
fn project_record_update_effect_outcome_for_operation(
  request : RecordUpdateRequest,
  response : RecordUpdateAcknowledgement,
  limits : RecordMutationLimits,
  operation : RecordEffectOutcomeOperation,
) -> Result[RecordUpdateEffectOutcome, RecordMutationIssue] {
  if !mutation_limits_valid(limits) {
    return Err(InvalidLimits)
  }
  if !record_update_request_is_original(request) ||
    !record_update_acknowledgement_is_original(response) ||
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
pub fn record_update_effect_outcome_wire(
  value : RecordUpdateEffectOutcome,
) -> String {
  @encode.document_text(value.document)
}

///|
pub fn record_update_effect_outcome_response_sha256(
  value : RecordUpdateEffectOutcome,
) -> String {
  value.response.response_sha256
}

///|
pub fn record_update_effect_outcome_matches_request(
  value : RecordUpdateEffectOutcome,
  request : RecordUpdateRequest,
) -> Bool {
  record_update_request_is_original(request) &&
  record_update_acknowledgement_is_original(value.response) &&
  physical_equal(value.request, request) &&
  physical_equal(value.response.request, request)
}
