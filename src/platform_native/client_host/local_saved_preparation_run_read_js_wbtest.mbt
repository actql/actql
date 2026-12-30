///|
#cfg(target="js")
test "Fresh and saved preparation refusals require RunRead independently of Write" {
  for denied_at_record in [false, true] {
    check_preparation_refusal_current_run_read(denied_at_record)
  }
}

///|
#cfg(target="js")
fn check_preparation_refusal_current_run_read(
  denied_at_record : Bool,
) -> Unit raise {
  let (intent, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let principal = "operator"
  let connection = "actql-remote-host"
  let allowed = @utf8.encode(wire)
  let denied = @utf8.encode(
    wire.replace(
      old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
      new="\"entry_id\":\"read-run\",\"outcome\":\"deny\"",
    ),
  )
  let account = Ref(allowed)
  let problem = ("ClientProgramRejected", "operation_failed")
  let (reference, recorded, rejected, continued_write, after, restored) = capture
    .with_original_read(_ => {
      let (_, epoch) = capture
        .issue_configured_https_epoch_in_original_read(
          principal, allowed, 1000.0,
        )
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "refusal-read-only-withdrawal",
      ).unwrap()
      if denied_at_record {
        account.val = denied
      }
      let write = capture
        .admit_configured_https_write_in_original_read(
          principal,
          () => Some(account.val),
          "selected-realization",
        )
        .unwrap()
      let policy = capture
        .bind_configured_https_write_policy_in_original_read(write)
        .unwrap()
      let (record, _) = capture
        .record_rejected_local_submission_in_original_read(
          policy, scope, reference, intent, "initial", problem, 1001.0,
        )
        .unwrap()
      let current_write = () => {
        capture
        .admit_configured_https_write_in_original_read(
          principal,
          () => Some(account.val),
          "selected-realization",
        )
        .unwrap()
      }
      let disclose = write => {
        capture.read_saved_preparation_refusal_in_original_read(
          record,
          scope,
          principal,
          connection,
          Some(write),
        )
      }
      account.val = denied
      let withdrawn_write = current_write()
      let continued_write = withdrawn_write.current(
        capture, principal, connection, scope,
      )
      let rejected = disclose(withdrawn_write)
      account.val = allowed
      let write = current_write()
      let after = capture.lookup_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        1002.0,
        https_write=Some(write),
        namespace_id=Some("local"),
      )
      (reference, record, rejected, continued_write, after, disclose(write))
    })
    .unwrap()
  assert_true(continued_write)
  assert_true(rejected is Err(Journal(AuthorizationDenied)))
  guard restored is Ok(original) && after is Ok(Submitted(reopened)) else {
    fail("The same saved refusal must be readable when RunRead returns")
  }
  assert_eq(original.problem, problem)
  assert_eq(original.phase, "not_accepted")
  assert_eq(reopened.reference.wire, reference.wire)
  assert_eq(reopened.revision, recorded.revision)
  assert_true(reopened.run_admission is None)
}
