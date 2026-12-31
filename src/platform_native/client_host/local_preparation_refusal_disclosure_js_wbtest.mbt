///|
#cfg(target="js")
extern "js" fn after_saved_preparation_refusal_read(
  request_key : String,
  cause : String,
  withdraw : () -> Unit,
) -> () -> Unit =
  #| (requestKey, cause, withdraw) => {
  #|   const {StatementSync} = process.getBuiltinModule('node:sqlite');
  #|   const proto = StatementSync.prototype;
  #|   const original = Object.getOwnPropertyDescriptor(proto, 'iterate');
  #|   let pending = true;
  #|   Object.defineProperty(proto, 'iterate', {...original, value(...bindings) {
  #|     const cursor = original.value.apply(this, bindings);
  #|     if (!bindings.includes('client_submitted_intents') || !bindings.includes(requestKey)) {
  #|       return cursor;
  #|     }
  #|     const read = cursor.next;
  #|     cursor.next = function () {
  #|       const row = read.call(this);
  #|       if (pending && !row.done && Object.values(row.value).some(value =>
  #|         value instanceof Uint8Array && Buffer.from(value).includes(cause)
  #|       )) {
  #|         pending = false;
  #|         withdraw();
  #|       }
  #|       return row;
  #|     };
  #|     return cursor;
  #|   }});
  #|   return () => Object.defineProperty(proto, 'iterate', original);
  #| }

///|
#cfg(target="js")
test "configured HTTPS withholds the saved preparation refusal after Account withdrawal" {
  let (intent, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let principal = "operator"
  let connection = "actql-remote-host"
  let allowed = @utf8.encode(wire)
  let withdrawn_wire = wire.replace(
    old="\"entry_id\":\"write\",\"outcome\":\"allow\"",
    new="\"entry_id\":\"write\",\"outcome\":\"deny\"",
  )
  assert_true(withdrawn_wire != wire)
  @authorization.admit_account_configuration_json(withdrawn_wire).unwrap()
  |> ignore
  let withdrawn = @utf8.encode(withdrawn_wire)
  let account = Ref(allowed)
  let cause = "ClientProgramRejected"
  let problem = (cause, "operation_failed")
  let namespace_id = "local"

  let (reference, recorded, refused, withdrawn_during_read, restored) = capture
    .with_original_read(_ => {
      let (_, epoch) = capture
        .issue_configured_https_epoch_in_original_read(
          principal, allowed, 1000.0,
        )
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "withdrawn-preparation-refusal",
      ).unwrap()
      let write = capture
        .admit_configured_https_write_in_original_read(
          principal,
          () => Some(account.val),
          "selected-realization",
        )
        .unwrap()
      let recorded = capture
        .record_submitted_intent_in_original_read(
          principal,
          connection,
          scope,
          reference,
          intent,
          1001.0,
          https_write=Some(write),
          initial_problem=Some({
            namespace_id,
            attempt_id: "withdrawn-refusal-attempt",
            problem,
          }),
        )
        .unwrap()
      let lookup = now => {
        capture.lookup_submitted_intent_in_original_read(
          principal,
          connection,
          scope,
          reference,
          now,
          https_write=Some(write),
          namespace_id=Some(namespace_id),
        )
      }
      let refused = {
        let restore = after_saved_preparation_refusal_read(
          reference.request_id,
          cause,
          () => account.val = withdrawn,
        )
        defer restore()
        lookup(1002.0)
      }
      let withdrawn_during_read = account.val == withdrawn
      account.val = allowed
      (reference, recorded, refused, withdrawn_during_read, lookup(1003.0))
    })
    .unwrap()
  assert_eq(recorded.preparation_problem, Some(problem))
  assert_true(recorded.run_admission is None)
  assert_true(withdrawn_during_read)
  assert_true(refused is Err(Journal(AuthorizationDenied)))
  guard restored is Ok(Submitted(recovered)) else {
    fail("The original authorized preparation refusal was unavailable")
  }
  // A failed disclosure cannot authorize replacing the original refusal on
  // a later Read, even if the same attempt now proposes another problem.
  let (repeated, replay) = capture
    .with_original_read(_ => {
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
      let (repeated, _) = capture
        .record_rejected_local_submission_in_original_read(
          policy,
          scope,
          reference,
          intent,
          "withdrawn-refusal-attempt",
          (@host.client_authored_query_input_problem, "invalid_input"),
          1004.0,
        )
        .unwrap()
      let lookup = capture.lookup_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        1005.0,
        https_write=Some(write),
        namespace_id=Some(namespace_id),
      )
      (repeated, lookup)
    })
    .unwrap()
  guard replay is Ok(Submitted(saved)) else {
    fail("Expected the original refusal after resubmission")
  }
  for record in [recovered, repeated, saved] {
    assert_eq(record.reference.wire, reference.wire)
    assert_eq(record.revision, recorded.revision)
    assert_eq(
      @host.client_submitted_intent_wire(record.intent),
      @host.client_submitted_intent_wire(intent),
    )
    assert_eq(record.preparation_problem, Some(problem))
    assert_true(record.run_admission is None)
  }
}

///|
#cfg(target="js")
test "An original submission name cannot disclose its retained intent after Account withdrawal" {
  let (intent, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  let principal = "operator"
  let allowed = @utf8.encode(wire)
  let revoked_wire = wire.replace(
    old="\"entry_id\":\"write\",\"outcome\":\"allow\"",
    new="\"entry_id\":\"write\",\"outcome\":\"deny\"",
  )
  assert_true(wire != revoked_wire)
  let account = Ref(allowed)
  let (reference, original, refused, restored, policy) = {
    defer close()
    capture
    .with_original_read(_ => {
      let (_, epoch) = capture
        .issue_configured_https_epoch_in_original_read(
          principal, allowed, 1000.0,
        )
        .unwrap()
      let reference = prepare_native_client_submission_reference(
        epoch, "retained-name",
      ).unwrap()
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
      let selected = capture
        .resolve_local_submission_name_in_original_read(
          policy,
          "retained-name",
          intent,
          Some(reference),
          scope,
          1001.0,
        )
        .unwrap()
      account.val = @utf8.encode(revoked_wire)
      let refused = capture.resolve_local_submission_name_in_original_read(
        policy,
        "retained-name",
        intent,
        None,
        scope,
        1002.0,
      )
      account.val = allowed
      let restored = capture.resolve_local_submission_name_in_original_read(
        policy,
        "retained-name",
        intent,
        None,
        scope,
        1003.0,
      )
      (reference, selected, refused, restored, policy)
    })
    .unwrap()
  }
  assert_true(refused is Err(Journal(AuthorizationDenied)))
  guard original is NamedSubmission(true, original) &&
    restored is Ok(NamedSubmission(false, saved)) else {
    fail("Expected read-only recovery of the original name")
  }
  assert_eq(saved.reference.wire, reference.wire)
  assert_eq(saved.revision, original.revision)
  assert_true(saved.run_admission is None)
  assert_true(
    capture.resolve_local_submission_name_in_original_read(
      policy,
      "retained-name",
      intent,
      None,
      scope,
      1004.0,
    )
    is Err(OriginalResourceScopePending),
  )
}
