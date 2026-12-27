///|
#cfg(target="js")
test "a pre-Plan HTTPS refusal returns the winning admission without changing its Run" {
  let (intent, _, source) = source_policy_preparation()
  let (capture, close, scope, account_wire) = open_source_policy_https_test(
    source,
  )
  defer close()
  let principal = "operator"
  let connection = "actql-remote-host"
  let account = @utf8.encode(account_wire)
  let write_in_read = () => {
    capture
    .admit_configured_https_write_in_original_read(
      principal,
      () => Some(account),
      "selected-realization",
    )
    .unwrap()
  }
  let (reference, absent) = capture
    .with_original_read(_ => {
      let (_, epoch) = capture
        .issue_configured_https_epoch_in_original_read(
          principal, account, 1000.0,
        )
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "pre-plan-refusal-race",
      ).unwrap()
      let absent = capture.lookup_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        1001.0,
        https_write=Some(write_in_read()),
      )
      (reference, absent)
    })
    .unwrap()
  assert_true(absent is Ok(UnresolvedSubmissionHistory))
  let request = prepare_native_local_values_submission_identity(
    source, scope, reference,
  ).unwrap()
  let compiled = source_policy_compilation(source, scope)
  let read_run = () => {
    capture
    .with_original_journal_queries((owner, queries) => {
      owner.journal
      .saved_run_state_locked(reference, request, reads=Some(queries.access()))
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    })
    .unwrap()
  }
  // A competing Read accepts the exact intent during the first preparation.
  let (winner, before) = capture
    .with_original_read(_ => {
      let write = write_in_read()
      capture
      .record_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        intent,
        1002.0,
        https_write=Some(write),
      )
      .unwrap()
      |> ignore
      let parsed_account = @authorization.admit_account_configuration_json(
        account_wire,
      ).unwrap()
      let definition = @host.issue_client_compiled_run_definition(
        compiled,
        "local",
        reference.request_id,
        "1970-01-01T00:00:01.003Z",
        "2099-01-01T00:00:00.000Z",
      ).unwrap()
      let delegated = source_policy_delegation(
        source, request, definition, parsed_account, connection,
      ) catch {
        _ => abort("Missing original Source delegation")
      }
      let record = capture
        .with_original_journal_queries((owner, queries) => {
          owner.journal
          .accept_original_submitted_run(
            owner.epoch,
            reference,
            @host.client_submitted_intent_cid(intent),
            request,
            definition,
            scope,
            true,
            request_observed_at=Some(1003.0),
            source_delegation=Some(delegated),
            run_observation_originals=Some(
              @host.capture_client_run_observation_originals(
                compiled, definition,
              ).unwrap(),
            ),
            current_fence=Some(() => {
              write.current(capture, principal, connection, scope) &&
              delegated.current_account(parsed_account)
            }),
            operations=queries.operation_access(),
          )
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        })
        .unwrap()
      (record, read_run().1)
    })
    .unwrap()
  let (returned, fresh, after) = capture
    .with_original_read(_ => {
      let policy = capture
        .bind_configured_https_write_policy_in_original_read(write_in_read())
        .unwrap()
      // This is the confirmed refusal that reaches ingress without a Plan.
      let problem = (@host.client_authored_query_input_problem, "invalid_input")
      let (returned, fresh) = capture
        .record_rejected_local_submission_in_original_read(
          policy, scope, reference, intent, "late-pre-plan-refusal", problem, 1004.0,
        )
        .unwrap()
      (returned, fresh, read_run().1)
    })
    .unwrap()
  assert_false(fresh)
  assert_true(returned.preparation_problem is None)
  assert_eq(returned.reference.wire, reference.wire)
  assert_eq(returned.revision, winner.revision)
  let admission = returned.run_admission.unwrap()
  assert_eq(
    submitted_run_admission_body(admission).unwrap(),
    submitted_run_admission_body(winner.run_admission.unwrap()).unwrap(),
  )
  assert_eq(after.revision, before.revision)
  assert_false(before.dispatch_reserved)
  assert_false(after.dispatch_reserved)
  assert_false(before.physical_start_claimed)
  assert_false(after.physical_start_claimed)
}
