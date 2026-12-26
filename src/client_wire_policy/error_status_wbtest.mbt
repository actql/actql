///|
test "only named Account and delegation failures receive a denial status" {
  inspect(
    client_error_http_status("ExecutionAuthorizationDenied"),
    content="403",
  )
  inspect(client_error_http_status("ACTQL_E_ACCOUNT_DENIED"), content="403")
  inspect(client_error_http_status("ACTQL_E_DELEGATION_EXPIRED"), content="403")
  inspect(client_error_http_status("ACTQL_E_ACCOUNT_"), content="500")
  inspect(client_error_http_status("ACTQL_E_DELEGATION_expired"), content="500")
  inspect(client_error_http_status("ACTQL_E_ACCOUNT_DENIED\n"), content="500")
}

///|
test "public Host errors retain named codes and hide private failures" {
  assert_eq(
    client_public_http_error("ClientConnectionDenied"),
    (403, "ClientConnectionDenied"),
  )
  assert_eq(
    client_public_http_error("InstalledHostConfigurationMismatch"),
    (409, "InstalledHostConfigurationMismatch"),
  )
  assert_eq(
    client_public_http_error("ClientProgramRejected"),
    (422, "ClientProgramRejected"),
  )
  assert_eq(
    client_public_http_error("ClientProgramPreparationFailure"),
    (500, "ClientHostFailure"),
  )
  assert_eq(client_public_http_error("WaitTimeout"), (408, "WaitTimeout"))
  assert_eq(
    client_public_http_error("CheckpointLookupUnavailable"),
    (503, "CheckpointLookupUnavailable"),
  )
  assert_eq(
    client_public_http_error("RunStateObservationUnavailable"),
    (503, "RunStateObservationUnavailable"),
  )
  assert_eq(
    client_public_http_error("PrivateStorageFailure"),
    (500, "ClientHostFailure"),
  )
  assert_eq(
    client_public_http_error("ResultReadFailed"),
    (500, "ResultReadFailed"),
  )
  assert_eq(client_public_http_error(""), (500, "ClientHostFailure"))
}
