///|
fn authorization_code_family(code : String, prefix : String) -> Bool {
  if !code.has_prefix(prefix) || code.length() == prefix.length() {
    return false
  }
  code
  .iter()
  .drop(prefix.length())
  .all(char => (char >= 'A' && char <= 'Z') || char == '_')
}

///|
/// Classify the same Host error code for HTTP and in-process Clients.
pub fn client_error_http_status(code : String) -> Int32 {
  match code {
    "ExecutionAuthorizationDenied"
    | "RunStateAccessDenied"
    | "EffectEvidenceAccessDenied"
    | "RunObservationAccessDenied"
    | "StaticExplanationAccessDenied"
    | "ResultAccessDenied"
    | "ResultDeliveryDenied"
    | "ClientAuthenticationDenied"
    | "ClientConnectionDenied"
    | "ClientRequestLookupDenied"
    | "ClientRunStartDenied"
    | "ClientRunCancellationDenied"
    | "ClientCancellationDenied"
    | "ClientRunAttachDenied"
    | "CheckpointListDenied"
    | "CheckpointReviewDenied"
    | "CheckpointAnswerDenied"
    | "ClientRequestCancellationDenied"
    | "ResourceDiscoveryDenied"
    | "ResourcePeekDenied" => 403
    "CheckpointReviewUnavailable"
    | "ClientRunDebugEntryExpired"
    | "ResultUnavailable"
    | "ResultDescriptionUnavailable" => 410
    "WaitAborted" | "WaitTimeout" => 408
    "ClientRequestNotFound"
    | "ResourceConnectionNotFound"
    | "UnknownClientOperation" => 404
    "ResourceCatalogUnavailable"
    | "ClientRequestCancellationUnavailable"
    | "CheckpointLookupUnavailable"
    | "RunStateObservationUnavailable"
    | "RunFailureRecordingUnavailable"
    | "HeldRequestEvidenceUnavailable"
    | "RunExplanationReadCapacity"
    | "RunExplanationReadUnavailable"
    | "RunExplanationReadCapacityUnavailable"
    | "StaticExplanationOriginalUnavailable" => 503
    "RunExplanationReadLimit"
    | "StaticExplanationReadLimit"
    | "RunControlReadLimit"
    | "CheckpointReviewTooLarge"
    | "ResultDescriptionTooLarge"
    | "ClientRequestTooLarge"
    | "ClientOwnerObservationLimit"
    | "ClientParametersTooLarge" => 413
    "RunExplanationEncodingRejected"
    | "StaticExplanationEncodingRejected"
    | "ClientProgramNeedsInputs"
    | "ClientProgramRejected"
    | "ClientProgramUnsupported"
    | "ClientProgramAnalysisLimit"
    | "ClientProgramImplementationLimit" => 422
    "InstalledHostConfigurationMismatch"
    | "ClientRequestIntentConflict"
    | "ResumeClaimStale"
    | "ClientSubmittedIntentConflict"
    | "ClientCancellationIntentConflict"
    | "ClientCancellationRevisionConflict"
    | "ClientRunDebugEntryRevisionConflict"
    | "ClientRunDebugEntryResumeConflict" => 409
    "InvalidClientRequest"
    | "InvalidClientPlanRequest"
    | "ClientRunDebugEntryInvalidCommand"
    | "InvalidClientCancellationOperation"
    | "InvalidClientCancellationLookup"
    | "ClientProgramInvalidInput"
    | "ClientParametersInvalid"
    | "InvalidRunStateRequest"
    | "InvalidWaitCondition"
    | "InvalidWaitRevision"
    | "InvalidResultAccessRequest"
    | "InvalidCheckpointPage" => 400
    "ClientOperationUnavailable" | "ResultAttemptLookupUnavailable" => 501
    _ if is_saved_effect_application_refusal(code) => 503
    _ if authorization_code_family(code, "ACTQL_E_ACCOUNT_") ||
      authorization_code_family(code, "ACTQL_E_DELEGATION_") => 403
    _ => 500
  }
}

///|
/// Return the status and the code admitted for a public error response.
pub fn client_public_http_error(code : String) -> (Int32, String) {
  let status = client_error_http_status(code)
  match (status, code) {
    (500, "ResultReadFailed") => (500, code)
    (500, _) => (500, "ClientHostFailure")
    _ => (status, code)
  }
}
