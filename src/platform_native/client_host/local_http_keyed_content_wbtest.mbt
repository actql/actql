///|
async test "keyed HTTP returns Metadata before permitting the matching Media" {
  let metadata_request : @connector_io.Request = {
    operation: "read",
    path: "/metadata",
    verb: Get,
    headers: [],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes: 128,
  }
  let media : @local.InstalledHttpKeyedMedia = {
    request: { ..metadata_request, path: "/media", },
    accept: (_, _, _, _) => abort("not part of Metadata admission"),
  }
  let metadata_returned = Ref(false)
  let prepared : @local.InstalledHttpKeyedMetadata = {
    request: metadata_request,
    accept: original => {
      guard metadata_returned.val else { abort("Metadata must return first") }
      if original.response.body == b"expected generation" {
        Ok(media)
      } else {
        Err(IdentityMismatch)
      }
    },
  }
  let reads : Array[String] = []
  let ready : (
    Result[Int64, NativeLocalSourceReadFailure],
    NativeLocalHttpSourceExchangeIssue[String]?,
    Bytes,
  ) -> InstalledKeyedContentExchange[String] = (allowance, refusal, body) => {
    fn(request, ordinal) {
      if ordinal == 1 {
        guard metadata_returned.val else { abort("Metadata must return first") }
        if allowance is Err(issue) {
          return Err(issue)
        }
        if refusal is Some(issue) {
          return Err(issue.source_failure(_ => Unavailable))
        }
      }
      reads.push(request.path)
      Ok(
        (
          {
            use_cid: ordinal.to_string(),
            response: { accepted: true, status: 200, body, headers: [], },
          },
          request.path,
        ),
      )
    }
  }
  let consume = (path : String) => {
    guard path == "/metadata" else { abort("Only Metadata is consumed here") }
    metadata_returned.val = true
    Ok(())
  }
  let run = async fn(allowance, refusal, body) {
    reads.clear()
    metadata_returned.val = false
    read_installed_keyed_http_media(
      prepared,
      ready(allowance, refusal, body),
      consume,
    )
  }
  let allowed = keyed_http_read_remaining_ms(true, 10L, 20L, 19L)
  assert_true(run(allowed, None, b"expected generation") is Ok(_))
  assert_eq(reads, ["/metadata", "/media"])
  assert_true(
    run(allowed, None, b"foreign generation") is Err(HttpIdentityMismatch),
  )
  assert_eq(reads, ["/metadata"])
  assert_true(
    run(allowed, Some(ReadScope(SourceAccountDenied)), b"expected generation")
    is Err(AccountDenied),
  )
  assert_eq(reads, ["/metadata"])
  assert_true(
    run(
      keyed_http_read_remaining_ms(true, 10L, 20L, 20L),
      None,
      b"expected generation",
    )
    is Err(HttpDurationLimit),
  )
  assert_eq(reads, ["/metadata"])
  assert_true(
    run(
      keyed_http_read_remaining_ms(false, 10L, 20L, 20L),
      None,
      b"expected generation",
    )
    is Err(SourceUnavailable),
  )
  assert_eq(reads, ["/metadata"])
  assert_true(
    run(
      allowed,
      Some(
        ReadScope(
          OriginalOperation(
            Some(SourceAccountDenied),
            StoreOperationUnavailable,
          ),
        ),
      ),
      b"expected generation",
    )
    is Err(SourceUnavailable),
  )
  assert_eq(reads, ["/metadata"])
  assert_true(
    keyed_http_lookup_failure(LookupLimit("duration_ms")) is HttpDurationLimit,
  )
  assert_true(
    keyed_http_lookup_failure(LookupLimit("network_attempts"))
    is HttpRequestLimit,
  )
}
