///|
#cfg(target="js")
test "saved explanation binds the current RunRead to exactly one original Read" {
  let (_, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let principal = "operator"
  let connection = "actql-remote-host"
  let account = @utf8.encode(wire)
  let (_, epoch) = capture
    .with_original_read(_ => {
      capture
      .issue_configured_https_epoch_in_original_read(principal, account, 1000.0)
      .unwrap()
    })
    .unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "saved-explanation",
  ).unwrap()
  let (intent, _, request, compiled, definition) = submitted_run_test_input(
    reference,
    "saved-explanation",
    scope~,
  )
  let namespace_id = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  capture
  .with_original_read(_ => {
    let write = capture
      .admit_configured_https_write_in_original_read(
        principal,
        () => Some(account),
        "selected-realization",
      )
      .unwrap()
    capture
    .record_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      reference,
      intent,
      1001.0,
      https_write=Some(write),
      preparing_attempt=Some(("local", "saved-explanation")),
    )
    .unwrap()
    |> ignore
    capture
    .with_original_journal_queries((host, queries) => {
      host.journal
      .accept_original_submitted_run(
        host.epoch,
        reference,
        @host.client_submitted_intent_cid(intent),
        request,
        definition,
        scope,
        true,
        request_observed_at=Some(1002.0),
        run_observation_originals=Some(
          @host.capture_client_run_observation_originals(compiled, definition).unwrap(),
        ),
        current_fence=Some(() => {
          write.current(capture, principal, connection, scope)
        }),
        operations=queries.operation_access(),
      )
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    })
    .unwrap()
    |> ignore
  })
  .unwrap()
  let select = current => {
    capture.select_configured_https_saved_run_in_original_read(
      principal, current, namespace_id, scope, definition_cid,
    )
  }
  let limits = (65536, 10000, 64)
  let observe = (authority, selected, context) => {
    capture.saved_run_explanation_in_original_read(
      authority, selected, limits, context,
    )
  }
  let (original, selected, revision, first) = capture
    .with_original_read(_ => {
      let (authority, selected, revision) = select(account).unwrap()
      (
        authority,
        selected,
        revision,
        observe(authority, selected, false).unwrap(),
      )
    })
    .unwrap()
  guard @json.parse(first) is Object(answer) else {
    fail("missing Run explanation")
  }
  assert_eq(answer["run_ref"], {
    "namespaceId": Json::string(namespace_id),
    "authorityScopeCid": Json::string(scope),
    "runDefinitionCid": Json::string(definition_cid),
  })
  assert_eq(answer["explanation"], {
    "state": "not_projected",
    "reason": "not_retained",
  })
  let withdrawn = @utf8.encode(
    wire.replace(
      old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
      new="\"entry_id\":\"read-run\",\"outcome\":\"deny\"",
    ),
  )
  @authorization.admit_account_configuration_json(@utf8.decode(withdrawn)).unwrap()
  |> ignore
  let (refused, stale, stale_context) = capture
    .with_original_read(_ => {
      (
        select(withdrawn),
        observe(original, selected, false),
        observe(original, selected, true),
      )
    })
    .unwrap()
  assert_true(refused is Err(Journal(AuthorizationDenied)))
  assert_true(stale is Err(Journal(AuthorizationDenied)))
  assert_true(stale_context is Err(Journal(AuthorizationDenied)))
  let other = @host.issue_client_compiled_run_definition(
    compiled, namespace_id, "other-run", "1970-01-01T00:00:01.003Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let (again, foreign, retained) = capture
    .with_original_read(_ => {
      let (authority, current, _) = select(account).unwrap()
      let foreign = observe(authority, { ..current, definition: other, }, false)
      let again = observe(authority, current, false).unwrap()
      let retained = capture
        .with_original_journal_queries((host, queries) => {
          host.journal
          .retained(request, reads=Some(queries.access()))
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        })
        .unwrap()
        .unwrap()
      (again, foreign, retained)
    })
    .unwrap()
  assert_eq(again, first)
  assert_eq(retained.revision, revision)
  assert_true(foreign is Err(Journal(ForeignRun)))
  assert_false(retained.dispatch_reserved)
  assert_false(retained.physical_start_claimed)
}
