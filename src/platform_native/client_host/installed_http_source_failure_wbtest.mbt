///|
test "installed HTTP Source retains separate public provider quota and Host allowance failures" {
  let codec = installed_http_source_codec_failure
  let exchange = (_ : Unit) => NativeLocalSourceReadFailure::SourceUnavailable
  let quota : @local.InstalledHttpSourceIssue[
    @local.InstalledHttpSourceCodecIssue,
    Unit,
  ] = ProviderQuotaExhausted
  let refused : @local.InstalledHttpSourceIssue[
    @local.InstalledHttpSourceCodecIssue,
    Unit,
  ] = Codec(ProviderQuotaExhausted)
  let allowance : @local.InstalledHttpSourceIssue[
    @local.InstalledHttpSourceCodecIssue,
    Unit,
  ] = RequestLimit
  for issue in [quota, refused] {
    guard installed_http_source_failure(issue, codec, exchange)
      is Some(HttpProviderQuotaExhausted) else {
      fail("Expected a provider quota refusal")
    }
  }
  let provider = installed_http_source_failure(quota, codec, exchange).unwrap()
  let host = installed_http_source_failure(allowance, codec, exchange).unwrap()
  assert_eq(
    provider.diagnostic(),
    (
      "ACTQL_E_UNPUBLISHED_RUN", "The Source provider's request quota is exhausted",
    ),
  )
  assert_eq(
    host.diagnostic(),
    ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its request limit"),
  )
}

///|
test "a refused Source identity keeps the published unpublished-run diagnostic" {
  let failure = installed_http_source_codec_failure(@local.IdentityMismatch)
  assert_eq(
    failure.diagnostic(),
    ("ACTQL_E_UNPUBLISHED_RUN", "Run ended before publication"),
  )
}

///|
test "File Listing limits keep the corresponding public Source refusal" {
  let limits : Array[(@rows.FileListingLimit, String, String)] = [
    (
      ListingItems,
      "ACTQL_E_SOURCE_ROW_LIMIT",
      "Source read exceeded its row limit",
    ),
    (
      RequestAttempts,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its request limit",
    ),
    (
      ListingPages,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its page limit",
    ),
    (
      ListingDuration,
      "ACTQL_E_EXECUTION_LIMIT",
      "Source read exceeded its duration limit",
    ),
  ]
  for (limit, code, message) in limits {
    assert_eq(
      native_local_http_source_charge_failure(Source(ListingLimit(limit))).diagnostic(),
      (code, message),
    )
  }
  let response_limits : Array[@rows.FileListingLimit] = [
    ExaminedItems,
    ListingBytes,
    ListingPathLength,
    GlobPatternUnits,
    GlobWork,
    ListingWork,
    ListingEvidence,
  ]
  for limit in response_limits {
    assert_eq(
      native_local_http_source_charge_failure(Source(ListingLimit(limit))).diagnostic(),
      ("ACTQL_E_EXECUTION_LIMIT", "Source read exceeded its response capacity"),
    )
  }
}

///|
test "HTTP Source keeps the original key validation refusal across capture modes" {
  let duplicate : @execution.InputKeyIssue = DuplicateKey(0, 2)
  for
    issue in [
      @rows.RowHostIssue::InputKeys(duplicate),
      @rows.RowHostIssue::Residual(Execution(InputKey(0, duplicate))),
    ] {
    assert_eq(
      native_local_http_source_charge_failure(issue).diagnostic(),
      (
        "ACTQL_E_SOURCE_INVALID_RESPONSE", "The Source provider returned a duplicate key",
      ),
    )
  }
}
