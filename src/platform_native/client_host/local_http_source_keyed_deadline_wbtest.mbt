///|
async test "only the shortest original keyed deadline is lent to Source HTTP" {
  let operation : @credential_resource.NativeCredentialScope = {
    principal: "original",
    namespace_id: "namespace",
    environment: "test",
    site_key: "site",
    site_generation: 1,
    runtime_bundle_cid: "runtime",
    connector_registration: "source-registration",
    connector_revision: "revision",
    resource_origin: "https://source.invalid",
    operation: "read",
    run_invocation_cid: "invocation",
    task_attempt: 1,
    dispatch_request_cid: "request",
  }
  let access : NativeLocalHttpSourceAccess = {
    live: () => true,
    current: () => true,
    owner: Publication(_ => () => ()),
  }
  let original : @credential_resource.NativeLocalCredentialExchangeRequest = {
    grant_cid: "grant",
    use_cid: "use",
    local_scope: None,
    verb: Get,
    operation: "read",
    max_request_bytes: 0,
    url: "https://source.invalid/body",
    path: "/body",
    body: b"",
    credential: HostResolver,
    expires_at_milliseconds: 100L,
    request_headers: None,
    response_headers: None,
  }
  for
    (keyed, token_expiry, expected, owns_deadline) in [
      (Some(40L), Some(80L), 40L, true),
      (Some(40L), Some(30L), 30L, false),
      (Some(40L), Some(40L), 40L, false),
      (Some(100L), None, 100L, false),
      (Some(120L), None, 100L, false),
      (None, Some(80L), 80L, false),
    ] {
    let token : NativeLocalHttpSourceToken = {
      bytes: b"original token",
      expires_at_milliseconds: token_expiry,
      clear: () => (),
      authentication_refused: () => (),
    }
    let observed = Ref(None)
    let transport : NativeLocalHttpSourceTransport[String] = {
      gzip: (body, _) => Ok(body),
      resolve: (_, _, _) => Ok(token),
      exchange: (_, _) => {
        fn(request, bytes, _, _, keyed_deadline) {
          observed.val = Some(
            (
              request.expires_at_milliseconds,
              keyed_deadline,
              request.use_cid,
              bytes,
            ),
          )
          Ok({ status: 200, body: b"", headers: [], })
        }
      },
      close: () => true,
      finish: () => true,
      wait: _ => Ok(()),
      failure: _ => Unavailable,
    }
    native_local_http_source_send(
      transport,
      operation,
      access,
      Ref(None),
      deadline_ms?=keyed,
    )(original, 16, () => true).unwrap()
    |> ignore
    assert_eq(
      observed.val,
      Some((expected, owns_deadline, original.use_cid, token.bytes)),
    )
  }
}

///|
test "Source projects its physical keyed deadline without changing other read failures" {
  let exchange_issue : NativeLocalHttpSourceExchangeIssue[
    NativeLocalHttpPhysicalFailure,
  ] = Credential(PossiblySent(CredentialExchangePhysical(KeyedDeadline)))
  assert_true(
    exchange_issue.source_failure(issue => issue) is HttpDurationLimit,
  )
  let before_entry : NativeLocalHttpSourceExchangeIssue[
    NativeLocalHttpPhysicalFailure,
  ] = Credential(DefinitelyNotSent(CredentialExchangePhysical(KeyedDeadline)))
  assert_true(before_entry.source_failure(issue => issue) is SourceUnavailable)
  let original_failure : NativeLocalHttpSourceExchangeIssue[
    NativeLocalHttpPhysicalFailure,
  ] = Credential(PossiblySent(CredentialExchangePhysical(Unavailable)))
  assert_true(
    original_failure.source_failure(issue => issue) is SourceUnavailable,
  )
}
