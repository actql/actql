///|
fn read_exported_model_fixture_capture(
  saved : @model.VerifiedModelCapture,
) -> (@publication.ModelCaptureBundleRead, String) raise {
  let stream = @model.start_model_capture_export(saved, capture_export_limits()).unwrap()
  let wire = StringBuilder()
  let mut done = false
  for _ in 0..<1000 {
    let (terminal, chunk, _) = @model.advance_model_capture_export(stream, 1).unwrap()
    wire.write_string(chunk)
    if terminal {
      done = true
      break
    }
  }
  assert_true(done)
  let identity = @model.model_capture_export_identity(stream).unwrap()
  let body = wire.to_string()
  assert_true(@model.cleanup_model_capture_export(stream).unwrap())
  let captured = @publication.read_model_capture_bundle(
    body, identity, 100000, 10000, 100,
  ).unwrap()
  (captured, body)
}

///|
test "settled Model recovery uses the checked original slot without a new Entry" {
  let sent = Ref(0)
  let (original, installation, profile, read, ledger, _, _) = original_mock_fixture(
    sent,
  )
  assert_true(
    finish_attempt_evidence(original, original.work) is Complete(_, ..),
  )
  assert_eq(sent.val, 1)
  let model = original.model.unwrap()
  let slot = @model.model_execution_issued_slot_capture(model, 0).unwrap()
  let proof = saved_model_fixture_proof(model, 0)
  let saved = acquire_capture(original).unwrap()
  let (bundle, saved_wire) = read_exported_model_fixture_capture(saved)
  let record = @publication.model_capture_bundle_record(bundle, 0).unwrap()
  let invocation = @publication.model_capture_record_evidence(record)
  assert_true(@model.release_verified_model_capture(saved))
  restored_host_output_fixture_close(
    original, ledger, read, installation, profile,
  )

  // Supply the same settled ordinal the Host verifies before opening its
  // recovery driver. A deferred Mock cannot supply a new physical response.
  let inventory = @model.model_call_recovery_inventory(1, Some((12L, 2L)), _ => {
    Ok((Some(true), 12L))
  }).unwrap()
  let restore = (prepared, saved_bundle) => {
    @model.restore_prepared_model_call(
      prepared,
      0,
      slot,
      proof,
      Some(saved_bundle),
      None,
      settlement=@model.ConfirmedSettlement,
    )
  }
  fn recover(document : String) raise {
    let calls = Ref(0)
    let entries = Ref(0)
    let (active, installation, profile, read, ledger, account, now) = original_mock_fixture(
      calls,
      document~,
      restored_input=true,
      deferred_answers=true,
      saved_inventory=inventory,
    )
    let binding = active.run_binding.unwrap()
    let prepared = prepared_call_set(active).unwrap()
    let admission = @publication_host.issue_client_infer_dispatch_admission(
      binding.compiled,
      binding.definition,
      account.val,
      "fixture-principal",
      now.val,
      model_scope=@model.prepared_model_scope(prepared),
      observe_clock=() => now.val,
      observe_current=() => Ok((account.val, now.val)),
    ).unwrap()
    // Recovery registers the durable entry port without an immediate
    // dispatch callback. An already settled slot must never enter this port.
    bind_model_entry_persistence(active, prepared, admission, entry => {
      entries.val += 1
      @model.model_call_entry_persistence(entry, prepared, () => @model.Unknown)
    }).unwrap()
    fn close() -> Unit raise {
      restored_host_output_fixture_close(
        active, ledger, read, installation, profile,
      )
      assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
      assert_eq(calls.val, 0)
      assert_eq(entries.val, 0)
    }
    assert_eq(calls.val, 0)
    assert_eq(entries.val, 0)
    (active, ledger, close)
  }
  for
    (before, after) in [("hello", "changed"), ("\"id\":\"a\"", "\"id\":\"b\"")] {
    let (foreign, foreign_ledger, close) = recover(
      infer_fixture_program.replace(old=before, new=after),
    )
    let foreign_usage = @resources.ledger_usage(foreign_ledger)
    assert_true(
      restore(prepared_call_set(foreign).unwrap(), bundle)
      is Err(
        @model.InvocationEvidence(
          @publication.RunEvidenceReferenceMismatch("model_attempt.slot_cid"),
        ),
      ),
    )
    assert_eq(@resources.ledger_usage(foreign_ledger), foreign_usage)
    assert_true(acquire_output(foreign) is None)
    assert_true(cancel(foreign))
    assert_true(
      fixture_finish(foreign, initial_work=foreign.work) is Stopped(..),
    )
    close()
  }

  // Admit a structurally valid bundle with a different response body. Its
  // slot and invocation evidence stay original, so the ordinary restore has
  // to reject when it recomputes the saved response identity.
  guard @json.parse(saved_wire) is Object(body) &&
    body["captures"] is Array([capture]) &&
    capture is Object(fields) else {
    abort("one original saved response")
  }
  let replacement = Json::object({
    "reason": Json::null(),
    "risk": Json::string("high"),
  })
  assert_true(fields["structured_response"] != replacement)
  fields["structured_response"] = replacement
  body.remove("bundle_cid") |> ignore
  let altered_cid = "sha256:" +
    @sha.hex(@utf8.encode(fixture_canonical(Json::object(body))))
  body["bundle_cid"] = Json::string(altered_cid)
  let altered = @publication.read_model_capture_bundle(
    fixture_canonical(Json::object(body)),
    altered_cid,
    100000,
    10000,
    100,
  ).unwrap()
  let (changed, _, close_changed) = recover(infer_fixture_program)
  restore(prepared_call_set(changed).unwrap(), altered).unwrap()
  assert_true(@publication.release_model_capture_bundle_read(altered))
  assert_true(
    fixture_finish(changed, initial_work=changed.work)
    is Failed(
      Model(@model.InvocationEvidence(@publication.RunEvidenceIdentityMismatch)),
      ..
    ),
  )
  assert_true(acquire_output(changed) is None)
  assert_true(acquire_capture(changed) is None)
  close_changed()

  let (stopped, _, close_stopped) = recover(infer_fixture_program)
  restore(prepared_call_set(stopped).unwrap(), bundle).unwrap()
  for _ in 0..<2000 {
    if sealing_observation(stopped) {
      break
    }
    assert_true(advance(stopped, 1).unwrap() is Continue(..))
  }
  assert_true(sealing_observation(stopped))
  assert_true(cancel(stopped))
  assert_false(cleanup(stopped).unwrap())
  assert_true(fixture_finish(stopped, initial_work=stopped.work) is Stopped(..))
  assert_true(acquire_output(stopped) is None)
  assert_true(acquire_capture(stopped) is None)
  close_stopped()

  let later = @publication.retain_model_capture_bundle_read(bundle).unwrap()
  let mut expected_work = None
  for (saved_bundle, quantum) in [(bundle, 1), (later, 7)] {
    let (active, _, close) = recover(infer_fixture_program)
    let prepared = prepared_call_set(active).unwrap()
    assert_false(inventory.allows_new_entry(0))
    restore(prepared, saved_bundle).unwrap()
    assert_true(restore(prepared, saved_bundle) is Err(@model.RequestIdentity))
    assert_true(@publication.release_model_capture_bundle_read(saved_bundle))
    assert_false(@publication.release_model_capture_bundle_read(saved_bundle))
    let mut terminal = Continue(work=active.work)
    for _ in 0..<2000 {
      terminal = advance(active, quantum).unwrap()
      if !(terminal is Continue(..)) {
        break
      }
    }
    guard terminal is Complete(completed, work~) else {
      abort("the original saved response must complete without a call")
    }
    if expected_work is Some(previous) {
      assert_eq(work, previous)
    } else {
      expected_work = Some(work)
    }
    assert_eq(@relation.completed_row_count(completed), 1)
    assert_true(
      @relation.completed_cell(completed, 0, 0) is Some(@relation.Text("a")),
    )
    assert_eq(
      @publication.run_evidence_value_json(
        invocation_evidence(active, 0).unwrap(),
      ),
      @publication.run_evidence_value_json(invocation),
    )
    assert_eq(
      @publication.run_evidence_value_identity(
        @model.model_execution_issued_slot_capture(active.model.unwrap(), 0).unwrap(),
      ),
      @publication.run_evidence_value_identity(slot),
    )
    let usage = @model.model_execution_resource_usage(active.model.unwrap())
    assert_eq(usage.attempts, 0)
    assert_eq(usage.transferred_bytes, 0L)
    assert_eq(usage.reserved_attempts, 0)
    let held = acquire_output(active).unwrap()
    assert_false(cleanup(active).unwrap())
    assert_true(release_output(held))
    close()
  }
}

///|
fn saved_model_fixture_proof(
  model : @model.ModelExecution,
  slot : Int32,
) -> @model.ModelAttemptRecords {
  let attempt = @model.model_execution_attempt_evidence(model, slot).unwrap()
  {
    attempt: @model.model_attempt_identity(attempt),
    accounting: @model.model_attempt_accounting(attempt),
    outcome: @model.model_attempt_outcome(attempt),
    authority: @model.model_attempt_authority(attempt),
  }
}
