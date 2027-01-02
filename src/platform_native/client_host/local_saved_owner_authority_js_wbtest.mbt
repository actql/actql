///|
#cfg(target="js")
test "Saved Owners require the current HTTPS RunRead even for a cursor and cannot borrow a previous Read" {
  let (_, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let account = @utf8.encode(wire)
  let principal = "operator"
  let (_, epoch) = capture
    .with_original_read(_ => {
      capture
      .issue_configured_https_epoch_in_original_read(principal, account, 1000.0)
      .unwrap()
    })
    .unwrap()
  let submission = prepare_native_client_submission_reference(
    epoch, "saved-owners",
  ).unwrap()
  let (intent, preparation, request, unselected, _) = submitted_run_test_input(
    submission,
    "saved-owners",
    scope~,
  )
  let policy = @host.client_local_product_assets().result_policy
  let compiled = @host.with_client_source_free_result_policy(
    unselected,
    "sha256:" + @sha.hex(@utf8.encode(policy)),
    policy,
    65536,
    8192,
    64,
  ).unwrap()
  let definition = capture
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
        "actql-remote-host",
        scope,
        submission,
        intent,
        1001.0,
        https_write=Some(write),
      )
      .unwrap()
      |> ignore
      let binding = capture
        .bind_configured_https_write_policy_in_original_read(write)
        .unwrap()
      let candidate = capture
        .prepare_run_policy_in_original_read(
          binding, submission, preparation, request, "1970-01-01T00:00:01.002Z",
          1002.0,
        )
        .unwrap()
      guard candidate.compiled_run_preparation()
        is PrepareCompiledRun(retention, issued, until) else {
        abort("expected the installed HTTPS Run lifetime")
      }
      let definition = @host.issue_client_compiled_run_definition(
        compiled, "local", "saved-owners", issued, until,
      ).unwrap()
      capture
      .accept_local_compiled_run_in_original_read(
        binding,
        submission,
        preparation,
        request,
        compiled,
        definition,
        retention,
        issued,
        () => 1003.0,
      )
      .unwrap()
      |> ignore
      definition
    })
    .unwrap()
  let namespace_id = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  let reference : Json = {
    "namespaceId": namespace_id,
    "authorityScopeCid": scope,
    "runDefinitionCid": definition_cid,
  }
  let input : Json = {
    "ref": reference,
    "maxEntries": 1,
    "maxWireBytes": 8192,
    "cursors": [
      {
        "owner": {
          "kind": "run",
          "scopeCid": scope,
          "streamCid": definition_cid,
        },
        "value": "not-a-cursor",
      },
    ],
  }
  let select = current => {
    capture.select_configured_https_saved_run_in_original_read(
      principal, current, namespace_id, scope, definition_cid,
    )
  }
  let observe = (authority, selected) => {
    capture.observe_saved_owners_in_original_read(
      authority, selected, input, 1004.0,
    )
  }
  let retained = () => {
    capture
    .with_original_journal_queries((host, queries) => {
      host.journal
      .retained(request, reads=Some(queries.access()))
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    })
    .unwrap()
    .unwrap()
  }
  let (original, selected, before, first, decisions) = capture
    .with_original_read(_ => {
      let (authority, selected, _) = select(account).unwrap()
      let write = capture
        .admit_configured_https_write_in_original_read(
          principal,
          () => Some(account),
          "selected-realization",
        )
        .unwrap()
      let decisions = [LocalSubmission, ConfiguredSubmission(write)].map(submission => {
        (
          capture.observed_model_resolution_in_original_read(
            authority, selected, submission,
          ),
          capture.observed_model_resolution_in_original_read(
            authority,
            { ..selected, scope: "different-original-scope", },
            submission,
          ),
        )
      })
      (authority, selected, retained(), observe(authority, selected), decisions)
    })
    .unwrap()
  for (admissible, foreign) in decisions {
    assert_true(admissible is Ok(ObserveSavedModel))
    assert_true(foreign is Err(Journal(AuthorizationDenied)))
  }
  guard first is Ok(Ok(first)) else {
    fail("expected a saved Run observation with its original policy")
  }
  guard @json.parse(first) is Object(reply) &&
    reply.get("owners") is Some(Array([Object(view)])) else {
    fail("expected the original Run Owner")
  }
  assert_eq(reply["ref"], reference)
  assert_eq(view["history"], { "kind": "cursor_mismatch" })
  let withdrawn = wire.replace(
    old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
    new="\"entry_id\":\"read-run\",\"outcome\":\"deny\"",
  )
  @authorization.admit_account_configuration_json(withdrawn).unwrap() |> ignore
  let (denied, stale, stale_model) = capture
    .with_original_read(_ => {
      (
        select(@utf8.encode(withdrawn)),
        observe(original, selected),
        capture.observed_model_resolution_in_original_read(
          original,
          selected,
          LocalSubmission,
        ),
      )
    })
    .unwrap()
  assert_true(denied is Err(Journal(AuthorizationDenied)))
  assert_true(stale is Err(CustodyLost))
  assert_true(stale_model is Err(Journal(AuthorizationDenied)))
  let (again, after) = capture
    .with_original_read(_ => {
      let (authority, current, _) = select(account).unwrap()
      (observe(authority, current).unwrap().unwrap(), retained())
    })
    .unwrap()
  assert_eq(@json.parse(again), @json.parse(first))
  assert_eq(run_record_body(after).unwrap(), run_record_body(before).unwrap())
  assert_eq(after.revision, before.revision)
  assert_false(after.dispatch_reserved)
  assert_false(after.physical_start_claimed)
}
