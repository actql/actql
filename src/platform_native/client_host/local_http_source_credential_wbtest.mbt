///|
test "an installed HTTP acquisition retains the token quote across response growth" {
  let credential = native_local_http_source_credential_capacity(64).unwrap()
  let initial = @execution.execution_capacity(100L, 200L).unwrap()
  let grown = @execution.execution_capacity(200L, 300L).unwrap()
  let priced = add_http_source_credential_capacity(initial, credential).unwrap()
  let grown = add_http_source_credential_capacity(grown, credential).unwrap()
  inspect(
    @execution.execution_capacity_retained_bytes(grown) -
    @execution.execution_capacity_retained_bytes(priced),
    content="100",
  )
  inspect(
    @execution.execution_capacity_execution_bytes(grown) -
    @execution.execution_capacity_execution_bytes(priced),
    content="100",
  )
}

///|
test "only a returned 401 invalidates the token used by the original Source" {
  let invalidations = Ref(0)
  let held : NativeLocalHttpSourceToken = {
    bytes: b"original",
    expires_at_milliseconds: None,
    clear: () => (),
    authentication_refused: () => invalidations.val += 1,
  }
  let failures : Array[NativeLocalHttpSourceExchangeIssue[String]] = [
    Credential(PossiblySent(CredentialExchangePhysical("unknown response"))),
    Credential(DefinitelyNotSent(CredentialExchangeOwner(AccessDenied))),
    Credential(PossiblySent(CredentialExchangeOwner(ResourceRejected(403)))),
    Credential(PossiblySent(CredentialExchangeOwner(ResourceRejected(429)))),
  ]
  for failure in failures {
    invalidate_confirmed_http_source_token(failure, Some(held))
  }
  assert_eq(invalidations.val, 0)
  let returned : NativeLocalHttpSourceExchangeIssue[String] = Credential(
    PossiblySent(CredentialExchangeOwner(ResourceRejected(401))),
  )
  invalidate_confirmed_http_source_token(returned, None)
  invalidate_confirmed_http_source_token(returned, Some(held))
  assert_eq(invalidations.val, 1)
}

///|
async test "a returned HTTP 401 only refreshes the originating credential" {
  let commands = Ref(0)
  let clock = Ref(0.0)
  let clear_count = Ref(0)
  let resolve = native_local_http_source_command_credential(
    {
      executable: "credential-tool",
      environment: Map([]),
      inspect_arguments: ["inspect"],
      token_arguments: ["read"],
      matches_connection: cursor => {
        @decode.lookup_original_field(cursor, "bound") is Some(_)
      },
      read_token: cursor => {
        @decode.lookup_original_field(cursor, "token").bind(value => {
          @decode.text(value).to_option()
        })
      },
    },
    32,
    () => clock.val,
    fn(_, arguments, _) {
      commands.val += 1
      let wire = if arguments[0] == "inspect" {
        "{\"bound\":true}"
      } else {
        "{\"token\":\"token-" + commands.val.to_string() + "\"}"
      }
      Some(@utf8.encode(wire))
    },
    _ => clear_count.val += 1,
  )
  let original = resolve().unwrap()
  assert_eq(original.bytes, b"token-2")
  assert_eq(resolve().unwrap().bytes, b"token-2")
  assert_eq(commands.val, 3)
  assert_eq(clear_count.val, 3)
  clock.val = 30000.0
  let new_token = resolve().unwrap()
  assert_eq(new_token.bytes, b"token-5")
  (original.authentication_refused)()
  assert_eq(resolve().unwrap().bytes, b"token-5")
  (new_token.authentication_refused)()
  assert_eq(resolve().unwrap().bytes, b"token-8")
  assert_eq(commands.val, 9)
  assert_eq(clear_count.val, 9)
}

///|
async test "shared HTTP RowRun observation preserves the original body charge refusal" {
  let entered = Ref(false)
  let exchange : NativeLocalHttpSourceOperationExchange[
    String,
    Result[@rows.RowPageCharge, @rows.RowHostIssue],
  ] = {
    exchange: (_, _, enter, charge) => {
      entered.val = enter()
      let body = b"original body"
      Ok(
        (
          {
            response: {
              use_cid: "original-use",
              response: { accepted: true, status: 200, body, headers: [], },
            },
            retry_after: None,
            observed_at_ms: 0L,
            authorised_until_ms: 1L,
          },
          charge(body),
        ),
      )
    },
    returned_grant: () => None,
  }
  let observed : Array[Bytes] = []
  let request : @connector_io.Request = {
    operation: "read",
    path: "/body",
    verb: Get,
    headers: [],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes: 128,
  }
  let refused = observe_native_local_http_source_row(
    exchange,
    request,
    0,
    () => true,
    body => {
      observed.push(body)
      Err(@rows.Physical(TransferLimit))
    },
    Ref(None),
  )
  assert_true(refused is Err(Charge(Physical(TransferLimit))))
  assert_true(entered.val)
  assert_eq(observed, [b"original body"])
}
