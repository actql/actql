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
  assert_eq(recovered.reference.wire, reference.wire)
  assert_eq(recovered.revision, recorded.revision)
  assert_eq(
    @host.client_submitted_intent_wire(recovered.intent),
    @host.client_submitted_intent_wire(intent),
  )
  assert_eq(recovered.preparation_problem, Some(problem))
  assert_true(recovered.run_admission is None)
}
