///|
let public_run_result_program : String =
  #|{"version":"actql/0.1","id":"public-run-result","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":1},{"id":2}]},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"source","result":"rows"}}}}

///|
test "public run requires an actual original State" {
  let (host, settings, crypto) = request_lookup_fixture(
    "public-run-state-missing",
  )
  defer host.close() |> ignore
  let (reference, _, _, _) = request_lookup_original(
    host, settings, crypto, "missing",
  )
  let refusal = match
    host.lookup_submitted_run_state_by_id(
      crypto,
      settings.principal,
      settings.connection,
      @local_host.native_client_submission_request_id(reference),
      @env.now().to_double(),
    ) {
    Ok(_) => "unexpected success"
    Err(issue) => local_saved_state_issue(issue)
  }
  effect_finite_cli_ok(host.close(), "missing.close")
  assert_eq(refusal, "LocalOriginalRunStateUnavailable")
}

///|
test "public run response requires current RunRead independently of submit" {
  let (host, settings, crypto) = request_lookup_fixture(
    "public-run-state-denied",
    read=false,
  )
  defer host.close() |> ignore
  let (reference, _, _, _) = request_lookup_original(
    host, settings, crypto, "denied",
  )
  let refusal = match
    host.lookup_submitted_run_state_by_id(
      crypto,
      settings.principal,
      settings.connection,
      @local_host.native_client_submission_request_id(reference),
      @env.now().to_double(),
    ) {
    Ok(_) => "unexpected success"
    Err(issue) => local_saved_state_issue(issue)
  }
  effect_finite_cli_ok(host.close(), "denied.close")
  assert_eq(refusal, "LocalRunStateReadAuthorizationDenied")
}
