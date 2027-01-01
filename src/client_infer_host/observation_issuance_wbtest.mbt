///|
fn original_observation_failure_fixture(
  calls : Ref[Int32],
  rows~ : String = "[{\"id\":\"a\",\"text\":\"hello\"}]",
  mixed~ : Bool = false,
) -> (Execution, @resources.Ledger) {
  let source = infer_fixture_program.replace(
    old="[{\"id\":\"a\",\"text\":\"hello\"}]",
    new=rows,
  )
  let success = original_funded_start_provider(Ref(0))
  let invoke = @model.model_provider_synchronous_invoke(success).unwrap()
  let provider = @model.install_model_provider("models/fixture", request => {
    calls.val += 1
    if mixed && request.slot == 1 {
      invoke(request)
    } else {
      Err(@model.Timeout)
    }
  }).unwrap()
  let (active, ledger, _) = original_observation_test_start(
    source~,
    provider~,
    spare_publication_slot=mixed,
  )
  (active, ledger)
}

///|
fn issuance_limits(work~ : Int32 = 4) -> ObservationIssuanceLimits {
  { max_slots: 2, max_wire_bytes: 4096, max_work: work, }
}

///|
fn issuance_finish(issued : ObservationIssuance) -> Unit raise {
  for _ in 0..<(issued.state.count + 1) {
    assert_true(!advance_observation_issuance(issued, 1).unwrap().0)
    assert_true(observation_issuance_value(issued) is None)
  }
  assert_true(advance_observation_issuance(issued, 1).unwrap().0)
}

///|
test "managed Model output return waits for the same active output's last borrower" {
  let (active, _) = original_observation_failure_fixture(Ref(0))
  let (foreign, _) = original_observation_failure_fixture(Ref(0))
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  assert_true(finish_original_observation_fixture(foreign) is Complete(_, ..))
  let managed = acquire_output(active).unwrap()
  let observer = acquire_output(active).unwrap()
  let other = acquire_output(foreign).unwrap()
  let original = output(managed).unwrap()
  assert_false(release_final_managed_task_output(foreign, managed))
  assert_false(release_final_managed_task_output(active, other))
  assert_false(release_final_managed_task_output(active, managed))
  assert_false(cleanup(active).unwrap())
  assert_true(physical_equal(output(managed).unwrap(), original))
  assert_true(physical_equal(output(observer).unwrap(), original))
  assert_true(output(other) is Some(_))
  assert_true(release_output(observer))
  assert_true(release_final_managed_task_output(active, managed))
  assert_false(release_final_managed_task_output(active, managed))
  assert_true(cleanup(active).unwrap())
  assert_true(output(other) is Some(_))
  assert_true(release_final_managed_task_output(foreign, other))
  assert_true(cleanup(foreign).unwrap())
}

///|
test "complete observation inventory refuses empty duplicate and foreign owners before reservation" {
  let calls = Ref(0)
  let (active, ledger) = original_observation_failure_fixture(calls)
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  let (foreign, _) = original_observation_failure_fixture(calls)
  assert_true(finish_original_observation_fixture(foreign) is Complete(_, ..))
  let capacity = reserve_original_infer_publication_capacity(active, 65664L, 0L).unwrap()
  let before = @resources.ledger_usage(ledger)
  for owners in [[], [active, active], [active, foreign]] {
    assert_true(
      start_complete_original_observation_issuance(
        owners,
        capacity,
        issuance_limits(),
        completed_sources=[],
      )
      is Err(Model(@model.OutputIdentity)),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
  }
  // Both calls are complete. Only the selected Execution belongs to the
  // accepted observation, including when the physical inputs are identical.
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(),
    completed_sources=[],
  ).unwrap()
  assert_true(observation_issuance_owner_slot_offset(issued, active) is None)
  issuance_finish(issued)
  assert_eq(observation_issuance_owner_slot_offset(issued, active), Some(0))
  assert_true(observation_issuance_owner_slot_offset(issued, foreign) is None)
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(observation_issuance_owner_slot_offset(issued, active) is None)
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_true(cleanup(foreign).unwrap())
  assert_eq(calls.val, 2)
}

///|
test "common observation issuer includes every adopted slot and retains custody" {
  let calls = Ref(0)
  let (active, ledger) = original_observation_failure_fixture(
    calls,
    rows="[{\"id\":\"b\",\"text\":\"second\"},{\"id\":\"a\",\"text\":\"first\"}]",
    mixed=true,
  )
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  // One opening step, one step per adopted slot (including failures),
  // and a final acceptance step. One work unit short cannot issue a set.
  let capacity = match
    reserve_original_infer_publication_capacity(active, 65792L, 0L) {
    Ok(value) => value
    Err(Model(issue)) =>
      abort(
        "mixed observation publication: " +
        @debug.Debug::to_repr(issue).to_string(),
      )
    Err(_) => abort("expected original observation publication capacity")
  }
  let before = @resources.ledger_usage(ledger)
  let pending = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(work=3),
    completed_sources=[],
  ).unwrap()
  for work in 1..<=3 {
    assert_eq(
      advance_observation_issuance(pending, 1).unwrap(),
      (false, work.to_int64()),
    )
    assert_true(observation_issuance_value(pending) is None)
  }
  assert_true(
    advance_observation_issuance(pending, 1) is Err(Model(@model.WorkLimit)),
  )
  assert_false(cleanup(active).unwrap())
  assert_true(cleanup_observation_issuance(pending).unwrap())
  assert_eq(
    @resources.ledger_usage(ledger).reserved_retention_bytes,
    before.reserved_retention_bytes,
  )
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(),
    completed_sources=[],
  ).unwrap()
  assert_false(cleanup(active).unwrap())
  issuance_finish(issued)
  let (observation, invocation) = observation_issuance_value(issued).unwrap()
  assert_eq(@publication.model_observation_slot_count(observation), Some(2))
  for index in 0..<2 {
    assert_eq(
      @publication.model_observation_slot_at(observation, index),
      Some(
        @publication.run_evidence_value_identity(
          issued_slot_capture(active, index).unwrap(),
        ),
      ),
    )
  }
  assert_true(
    @publication.run_evidence_value_json(observation).contains(
      "\"consistency\":\"no_external_sources\"",
    ),
  )
  assert_true(
    @publication.run_evidence_value_json(observation).contains(
      "\"capture_started_at\":null",
    ),
  )
  let first = acquire_output(active).unwrap()
  let second = acquire_output(active).unwrap()
  assert_eq(observation_issuance_owner_slot_offset(issued, active), Some(0))
  assert_eq(@relation.completed_row_count(output(first).unwrap()), 2)
  assert_false(cleanup(active).unwrap())
  assert_true(release_output(first))
  assert_false(release_output(first))
  assert_true(output(first) is None)
  assert_true(output(second) is Some(_))
  assert_true(
    physical_equal(observation_issuance_value(issued).unwrap().1, invocation),
  )
  assert_false(cleanup(active).unwrap())
  assert_true(release_output(second))
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(observation_issuance_value(issued) is None)
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(after.planning_work, before.planning_work + 7)
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 2)
}

///|
test "observation issuer refuses unproven captures and substituted owners" {
  let calls = Ref(0)
  let structural = failed_outcome_start(@model.Timeout, calls)
  invocation_fixture_compiled(structural) |> ignore
  assert_true(fixture_finish(structural) is Complete(_, ..))
  let (active, ledger) = original_observation_failure_fixture(calls)
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  let capacity = reserve_original_infer_publication_capacity(active, 65664L, 0L).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_true(
    start_complete_original_observation_issuance(
      [structural],
      capacity,
      issuance_limits(),
      completed_sources=[],
    )
    is Err(Model(@model.OutputIdentity)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_true(cleanup(structural).unwrap())
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(),
    completed_sources=[],
  ).unwrap()
  assert_true(observation_issuance_value(issued) is None)
  assert_true(observation_issuance_owner_slot_offset(issued, active) is None)
  issuance_finish(issued)
  let foreign = failed_outcome_start(@model.Timeout, calls)
  invocation_fixture_compiled(foreign) |> ignore
  assert_eq(observation_issuance_owner_slot_offset(issued, active), Some(0))
  assert_true(observation_issuance_owner_slot_offset(issued, foreign) is None)
  assert_true(acquire_output(foreign) is None)
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_true(cancel(foreign))
  assert_true(fixture_finish(foreign) is Stopped(_))
  assert_true(cleanup(foreign).unwrap())
  assert_eq(calls.val, 2)
}

///|
test "observation issuance has exact workspace work and incremental cancellation" {
  for mode in ["workspace", "work", "cancel"] {
    let calls = Ref(0)
    let (active, ledger) = original_observation_failure_fixture(calls)
    assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
    let capacity = reserve_original_infer_publication_capacity(
      active,
      if mode == "workspace" {
        65663L
      } else {
        65664L
      },
      0L,
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let started = start_complete_original_observation_issuance(
      [active],
      capacity,
      issuance_limits(work=if mode == "work" { 2 } else { 3 }),
      completed_sources=[],
    )
    if mode == "workspace" {
      assert_true(
        started is Err(Model(@model.Ledger(@resources.RetentionLimit))),
      )
      assert_eq(@resources.ledger_usage(ledger), before)
    } else {
      let issued = started.unwrap()
      assert_true(!advance_observation_issuance(issued, 1).unwrap().0)
      assert_true(observation_issuance_value(issued) is None)
      if mode == "cancel" {
        assert_true(cancel_observation_issuance(issued))
        assert_true(!cleanup_observation_issuance(issued).unwrap())
        assert_true(
          advance_observation_issuance(issued, 1)
          is Err(Model(@model.Cancelled)),
        )
        assert_eq(
          @resources.ledger_usage(ledger).planning_work,
          before.planning_work + 1,
        )
      } else {
        assert_true(!advance_observation_issuance(issued, 1).unwrap().0)
        assert_true(
          advance_observation_issuance(issued, 1)
          is Err(Model(@model.WorkLimit)),
        )
        assert_eq(
          @resources.ledger_usage(ledger).planning_work,
          before.planning_work + 2,
        )
      }
      assert_true(observation_issuance_value(issued) is None)
      assert_true(cleanup_observation_issuance(issued).unwrap())
      assert_eq(
        @resources.ledger_usage(ledger).reserved_retention_bytes,
        before.reserved_retention_bytes,
      )
    }
    assert_true(release_original_infer_publication_capacity(capacity).unwrap())
    assert_true(cleanup(active).unwrap())
    assert_eq(calls.val, 1)
  }
}

///|
test "zero-key common issuance preserves an explicit empty inventory" {
  let calls = Ref(0)
  let (active, _) = original_observation_failure_fixture(calls, rows="[]")
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  let capacity = reserve_original_infer_publication_capacity(active, 65536L, 0L).unwrap()
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(work=2),
    completed_sources=[],
  ).unwrap()
  issuance_finish(issued)
  let (observation, _) = observation_issuance_value(issued).unwrap()
  assert_eq(@publication.model_observation_slot_count(observation), Some(0))
  assert_true(
    @publication.run_evidence_value_json(observation).contains(
      "\"model_slot_capture_cids\":[]",
    ),
  )
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 0)
}

///|
test "zero-key saved replay validates its original observation and actual input" {
  let calls = Ref(0)
  let (original, _) = original_observation_failure_fixture(calls, rows="[]")
  let bound = original.run_binding.unwrap()
  assert_true(finish_original_observation_fixture(original) is Complete(_, ..))
  let capacity = reserve_original_infer_publication_capacity(
    original, 65536L, 0L,
  ).unwrap()
  let issued = start_complete_original_observation_issuance(
    [original],
    capacity,
    issuance_limits(work=2),
    completed_sources=[],
  ).unwrap()
  issuance_finish(issued)
  let (observation, _) = observation_issuance_value(issued).unwrap()
  let artifact = @publication_host.client_infer_call_scope_artifact(
    original.call_scope.unwrap(),
  )
  let bundle_value = @publication.seal_run_evidence_value(
    "model_capture_bundle", "{\"version\":\"actql-model-capture-bundle/0.1\",\"captures\":[],\"barrier_receipts\":[]}",
    16384, 1024, 20,
  ).unwrap()
  let bundle = @publication.read_model_capture_bundle(
    @publication.run_evidence_value_json(bundle_value),
    @publication.run_evidence_value_identity(bundle_value),
    16384,
    1024,
    20,
  ).unwrap()
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(original).unwrap())
  for changed in ["none", "input", "template", "policy"] {
    let selected = if changed == "none" {
      observation
    } else {
      let (old, replacement) = match changed {
        "input" =>
          (
            @publication.run_evidence_value_identity(artifact),
            "sha256:" + "b".repeat(64),
          )
        "template" =>
          (
            @publication_host.client_compiled_run_template(bound.compiled)
            |> @publication.run_evidence_value_identity,
            "sha256:" + "b".repeat(64),
          )
        _ =>
          (
            "\"data_policy_cid\":\"" +
            @publication_host.client_compiled_run_infer_observation_policy(
              bound.compiled,
            ).unwrap() +
            "\"",
            "\"data_policy_cid\":\"sha256:" + "b".repeat(64) + "\"",
          )
      }
      let body = @publication.run_evidence_value_json(observation)
        .replace(old~, new=replacement)
        .replace(
          old=",\"observation_set_cid\":\"" +
            @publication.run_evidence_value_identity(observation) +
            "\"",
          new="",
        )
      @publication.seal_run_evidence_value(
        "observation_set", body, 16384, 1024, 20,
      ).unwrap()
    }
    let read = @model.read_verified_model_slot_replay(
      selected,
      [],
      bundle,
      [],
      @publication_host.client_compiled_run_admission(bound.compiled),
      bound.definition,
      0,
      16384,
    ).unwrap()
    let replay = restored_slots_start(read, rows="[]")
    invocation_fixture_compiled(replay) |> ignore
    assert_true(@model.release_model_slot_replay(read))
    let terminal = fixture_finish(replay)
    if changed == "none" {
      assert_true(terminal is Complete(_, ..))
      let capture = acquire_capture(replay).unwrap()
      assert_eq(@model.verified_model_capture_call_count(capture), Some(0))
      assert_true(@model.release_verified_model_capture(capture))
      let held = acquire_output(replay).unwrap()
      assert_eq(@relation.completed_row_count(output(held).unwrap()), 0)
      assert_true(release_output(held))
    } else {
      guard terminal
        is Failed(
          Model(
            @model.InvocationEvidence(
              @publication.RunEvidenceReferenceMismatch(field),
            ),
          ),
          ..
        ) else {
        abort("the empty inventory must not bypass scope verification")
      }
      assert_eq(
        field,
        match changed {
          "input" => "observation.captured_input_artifact_cids"
          "template" => "observation.invocation_template_cid"
          _ => "observation.data_policy_cid"
        },
      )
      assert_true(acquire_output(replay) is None)
    }
    assert_true(cleanup(replay).unwrap())
    assert_eq(calls.val, 0)
  }
  assert_true(@publication.release_model_capture_bundle_read(bundle))
}

///|
test "completed slot projection preserves mixed outcomes without another provider or slot issuer" {
  let calls = Ref(0)
  let (active, ledger) = original_observation_failure_fixture(
    calls,
    rows="[{\"id\":\"b\",\"text\":\"second\"},{\"id\":\"a\",\"text\":\"first\"}]",
    mixed=true,
  )
  assert_true(finish_original_observation_fixture(active) is Complete(_, ..))
  let capacity = match
    reserve_original_infer_publication_capacity(active, 65792L, 0L) {
    Ok(value) => value
    Err(Model(issue)) =>
      abort(
        "mixed observation publication: " +
        @debug.Debug::to_repr(issue).to_string(),
      )
    Err(_) => abort("expected original observation publication capacity")
  }
  let before = @resources.ledger_usage(ledger)
  let issued = start_complete_original_observation_issuance(
    [active],
    capacity,
    issuance_limits(),
    completed_sources=[],
  ).unwrap()
  assert_eq(observation_issuance_slot_outcome(issued, 0), None)
  assert_true(observation_issuance_source_originals(issued) is None)
  issuance_finish(issued)
  assert_eq(observation_issuance_source_originals(issued).unwrap().length(), 0)
  let originals = observation_issuance_value(issued).unwrap()
  for _ in 0..<2 {
    assert_eq(observation_issuance_slot_outcome(issued, -1), None)
    assert_eq(
      observation_issuance_slot_outcome(issued, 0),
      Some("failed:timeout"),
    )
    assert_eq(observation_issuance_slot_outcome(issued, 1), Some("ok"))
    assert_eq(observation_issuance_slot_outcome(issued, 2), None)
  }
  assert_eq(calls.val, 2)
  let retained = observation_issuance_value(issued).unwrap()
  assert_true(physical_equal(originals.0, retained.0))
  assert_true(physical_equal(originals.1, retained.1))
  assert_true(cleanup_observation_issuance(issued).unwrap())
  assert_eq(observation_issuance_slot_outcome(issued, 0), None)
  assert_true(observation_issuance_source_originals(issued) is None)
  assert_eq(
    @resources.ledger_usage(ledger).reserved_retention_bytes,
    before.reserved_retention_bytes,
  )
  assert_true(release_original_infer_publication_capacity(capacity).unwrap())
  assert_true(cleanup(active).unwrap())
  assert_eq(calls.val, 2)
}
