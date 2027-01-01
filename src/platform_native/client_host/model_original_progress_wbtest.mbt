///|
test "Model terminal observation defers held File children and retains no stop proof on exit" {
  assert_eq(native_model_file_stop_proof(None), Some(true))
  assert_eq(native_model_file_stop_proof(Some(true)), Some(true))
  assert_eq(native_model_file_stop_proof(Some(false)), None)
  assert_eq(
    native_model_file_stop_proof(Some(false), at_file_exit=true),
    Some(false),
  )
  assert_eq(native_model_file_stop_proof(Some(true), at_file_exit=true), None)
  assert_eq(native_model_file_stop_proof(None, at_file_exit=true), None)
}

///|
test "cancelled Model execution returns the original failure and the rejected stop" {
  let original = @local.LocalValuesExecutionIssue::Fenced
  let returned = cancelled_model_stop_result(
    original,
    Err(ObserveStop(ForeignOriginal)),
  )
  assert_true(
    returned
    is @local.ReturnAfterFailure(
      @local.Fenced,
      NativeModelCancellationReturnIssue::ObserveStop(ForeignOriginal),
    ),
  )
  assert_true(returned.primary() is @local.Fenced)
  assert_eq(
    native_local_effect_execution_diagnostic(returned),
    native_local_effect_execution_diagnostic(original),
  )
  assert_true(cancelled_model_stop_result(original, Ok(())) is @local.Fenced)
}

///|
test "the selected Model task returns its original Entry before physical wait" {
  let events : Array[String] = []
  let confirmed = Ref(false)
  let response = Ref(false)
  let settled = Ref(false)
  let run = () => {
    advance_original_model_task_turn(
      () => {
        events.push("observe")
        Ok(())
      },
      () => {
        events.push("advance")
        Ok(@local_driver.LocalManagedAdvance::{
          complete: settled.val,
          waiting: false,
          await_io: !response.val,
          settlement: if response.val && !settled.val {
            Some(0)
          } else {
            None
          },
          progress: 0L,
          work: 0L,
        })
      },
      () => {
        if confirmed.val {
          None
        } else {
          Some(() => {
            events.push("entry acknowledged")
            confirmed.val = true
            Ok(())
          })
        }
      },
      () => {
        events.push("response settled")
        settled.val = true
        Ok(())
      },
      () => {
        Ok(
          @local.ModelAwaitPhysical(() => {
            events.push("physical poll")
            response.val = true
            Ok(())
          }),
        )
      },
      () => Err(@local.UnsupportedGraph),
      () => events.push("terminal failure"),
      stage=0,
      step=0,
    )
  }
  assert_true(run() is Ok(@local.ModelYield))
  assert_eq(events, ["observe", "advance", "entry acknowledged"])
  guard run() is Ok(@local.ModelAwaitPhysical(poll)) else {
    fail("the original task did not yield its physical wait")
  }
  assert_eq(events, [
    "observe", "advance", "entry acknowledged", "observe", "advance",
  ])
  assert_true(poll() is Ok(_))
  assert_true(run() is Ok(@local.ModelYield))
  assert_true(run() is Ok(@local.ModelComplete))
  assert_eq(events, [
    "observe", "advance", "entry acknowledged", "observe", "advance", "physical poll",
    "observe", "advance", "response settled", "observe", "advance",
  ])
}

///|
async test "optional original Evidence returns its approval before the same Entry is saved" {
  let ask = Ref(0)
  let returned = Ref(false)
  let persisted = Ref(0)
  let physical = Ref(0)
  let turn = () => {
    advance_original_model_task_turn(
      () => Ok(()),
      () => {
        Ok(@local_driver.LocalManagedAdvance::{
          complete: false,
          waiting: false,
          await_io: true,
          settlement: None,
          progress: 0L,
          work: 0L,
        })
      },
      () => {
        if persisted.val == 0 {
          Some(() => {
            persisted.val += 1
            Ok(())
          })
        } else {
          None
        }
      },
      () => Err(@local.Fenced),
      () => {
        physical.val += 1
        Ok(@local.ModelYield)
      },
      () => Err(@local.Fenced),
      () => (),
      before_entry=() => {
        if returned.val {
          return Ok(None)
        }
        Ok(
          Some(
            @local.ModelAwaitIo(() => {
              ask.val += 1
              returned.val = true
              Ok(())
            }),
          ),
        )
      },
      stage=0,
      step=0,
    )
  }
  guard turn() is Ok(@local.ModelAwaitIo(wait)) else {
    abort("the original Entry has to wait for the capture decision")
  }
  assert_eq(persisted.val, 0)
  assert_eq(physical.val, 0)
  wait().unwrap()
  assert_true(turn() is Ok(@local.ModelYield))
  assert_eq(ask.val, 1)
  assert_eq(persisted.val, 1)
  assert_eq(physical.val, 0)
  assert_true(turn() is Ok(@local.ModelYield))
  assert_eq(physical.val, 1)
}

///|
async test "an absent optional Evidence key leaves the Model Entry and terminal intact" {
  let prepared = Ref(false)
  let receipt = @host.client_model_captured_input_receipt(
    "original-run",
    "sha256:" + "a".repeat(64),
    b"original checked input",
  )
  let saved_evidence : Ref[@host.ClientModelCapturedInputReceipt?] = Ref(None)
  let entries = Ref(0)
  let responses = Ref(0)
  let settlements = Ref(0)
  let turn = () => {
    advance_original_model_task_turn(
      () => Ok(()),
      () => {
        Ok(@local_driver.LocalManagedAdvance::{
          complete: settlements.val == 1,
          waiting: false,
          await_io: responses.val == 0,
          settlement: if responses.val == 1 && settlements.val == 0 {
            Some(0)
          } else {
            None
          },
          progress: 0L,
          work: 0L,
        })
      },
      () => {
        if entries.val == 0 {
          Some(() => {
            entries.val += 1
            Ok(())
          })
        } else {
          None
        }
      },
      () => {
        settlements.val += 1
        Ok(())
      },
      () => {
        responses.val += 1
        Ok(@local.ModelYield)
      },
      () => Err(@local.Fenced),
      () => (),
      before_entry=() => {
        if prepared.val {
          return Ok(None)
        }
        Ok(
          Some(
            @local.ModelAwaitIo(() => {
              let stage = optional_model_evaluation_key(
                Err(ContentEvidenceKeyUnavailable),
              ).map(_ => ())
              confirm_optional_model_evaluation_input(receipt, stage)
              .map_err(_ => @local.Fenced)
              .map(original => {
                prepared.val = true
                saved_evidence.val = original
              })
            }),
          ),
        )
      },
      stage=0,
      step=0,
    )
  }
  guard turn() is Ok(@local.ModelAwaitIo(await_key)) else {
    abort("expected the optional capture phase")
  }
  assert_eq(entries.val, 0)
  assert_eq(responses.val, 0)
  await_key().unwrap()
  assert_true(saved_evidence.val is None)
  assert_true(
    model_evaluation_input_completion(saved_evidence.val)
    is @model.RequiredUnavailable,
  )
  assert_true(turn() is Ok(@local.ModelYield))
  assert_true(turn() is Ok(@local.ModelYield))
  assert_true(turn() is Ok(@local.ModelYield))
  assert_true(turn() is Ok(@local.ModelComplete))
  assert_eq((entries.val, responses.val, settlements.val), (1, 1, 1))
}

///|
test "the selected Model task refuses a lost Entry acknowledgement before polling" {
  let waits = Ref(0)
  let advances = Ref(0)
  let turn = advance_original_model_task_turn(
    () => Ok(()),
    () => {
      advances.val += 1
      Ok(@local_driver.LocalManagedAdvance::{
        complete: false,
        waiting: false,
        await_io: true,
        settlement: None,
        progress: 0L,
        work: 0L,
      })
    },
    () => Some(() => Err(@local.Fenced)),
    () => Err(@local.UnsupportedGraph),
    () => {
      waits.val += 1
      Err(@local.UnsupportedGraph)
    },
    () => Err(@local.UnsupportedGraph),
    () => (),
    stage=0,
    step=0,
  )
  assert_true(turn is Err(@local.Fenced))
  assert_eq(advances.val, 1)
  assert_eq(waits.val, 0)
}

///|
test "the selected Model task reports authorization refusal before entry and physical wait" {
  let unexpected_steps : Array[String] = []
  let turn = advance_original_model_task_turn(
    () => Ok(()),
    () => Err(Configuration(ComputeAuthorizationDenied)),
    () => {
      unexpected_steps.push("Entry")
      None
    },
    () => {
      unexpected_steps.push("settlement")
      Ok(())
    },
    () => {
      unexpected_steps.push("physical wait")
      Ok(@local.ModelYield)
    },
    () => {
      unexpected_steps.push("checkpoint")
      Ok(@local.ModelYield)
    },
    () => unexpected_steps.push("transport terminal"),
    stage=0,
    step=0,
  )
  assert_true(turn is Err(@local.ModelActivationRefused))
  assert_eq(unexpected_steps, [])
}

///|
test "INFER input data policy refusals keep their stage and never enter the Model" {
  let evidence : Array[(@connector.ModelInputEgressRefusal, String, String)] = [
    (
      UnknownDataClassification,
      "ACTQL_E_EGRESS_PROVENANCE_UNKNOWN",
      "The data policy refused Model egress at INFER in stage 2, step 4. A contributing value has unknown provenance or data classification.",
    ),
    (
      DataPolicyDenied,
      "ACTQL_E_EGRESS_POLICY_DENIED",
      "The data policy refused Model egress at INFER in stage 2, step 4.",
    ),
  ]
  for (reason, code, message) in evidence {
    let unexpected : Array[String] = []
    let turn = advance_original_model_task_turn(
      () => Ok(()),
      () => Err(Configuration(ModelInputEgressRejected(reason))),
      () => {
        unexpected.push("Entry")
        None
      },
      () => {
        unexpected.push("settlement")
        Err(@local.Fenced)
      },
      () => {
        unexpected.push("physical wait")
        Err(@local.Fenced)
      },
      () => {
        unexpected.push("Checkpoint")
        Err(@local.Fenced)
      },
      () => unexpected.push("transport failure"),
      stage=1,
      step=3,
    )
    guard turn is Err(ModelDispatchRefused(refusal)) else {
      fail("INFER input refusal lost its terminal reason")
    }
    assert_eq(
      ModelDispatchFailure(refusal).diagnostic(),
      (Some(code), Some(message)),
    )
    assert_eq(unexpected, [])
  }
}

///|
test "only confirmed Model egress decisions produce a preparation refusal code" {
  let denied : Array[@host.ClientInferEgressIssue] = [
    ClassificationDenied,
    RegionDenied,
    RetentionDenied,
    TrainingDenied,
  ]
  for issue in denied {
    let refusal = NativeClientModelHttpIssue::Egress(issue)
    assert_eq(
      refusal.egress_refusal_code(),
      Some("ACTQL_E_EGRESS_POLICY_DENIED"),
    )
  }
  assert_eq(
    NativeClientModelHttpIssue::Egress(UnknownClassification).egress_refusal_code(),
    Some("ACTQL_E_EGRESS_PROVENANCE_UNKNOWN"),
  )
  let indeterminate : Array[@host.ClientInferEgressIssue] = [
    ForeignOwner,
    MissingObservation,
    ChangedObservation,
    InputPolicyUnavailable,
  ]
  for issue in indeterminate {
    let refusal = NativeClientModelHttpIssue::Egress(issue)
    assert_eq(refusal.egress_refusal_code(), None)
  }
}

///|
test "a refused additional Model request never enters the transport" {
  let mut entered = false
  let turn = advance_original_model_task_turn(
    () => Ok(()),
    () => Err(Configuration(ModelAdditionalRequestRefused)),
    () => {
      entered = true
      None
    },
    () => {
      entered = true
      Err(@local.Fenced)
    },
    () => {
      entered = true
      Err(@local.Fenced)
    },
    () => Err(@local.Fenced),
    () => (),
    stage=0,
    step=0,
  )
  guard turn is Err(ModelDispatchRefused(AdditionalRequestRefused)) else {
    fail("the preparation refusal lost its original terminal classification")
  }
  assert_false(entered)
  assert_eq(
    ModelDispatchFailure(AdditionalRequestRefused).diagnostic().0,
    Some("ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE"),
  )
}

///|
test "only definite registered model capability and selected token refusals close preparation" {
  let (code, classification) = NativeClientModelHttpIssue::RegisteredTaskOutputLimit
    .preparation_refusal_problem()
    .unwrap()
  assert_eq(
    @host.client_submission_problem_view(code, classification),
    ("ClientProgramInvalidInput", "invalid_input"),
  )
  assert_eq(
    NativeClientModelHttpIssue::RegisteredModelUnsupported.preparation_refusal_problem(),
    Some(("InstalledModelStructuredModelUnsupported", "operation_failed")),
  )
  assert_eq(
    NativeClientModelHttpIssue::ExecutionNotSelected.preparation_refusal_problem(),
    Some(("ClientProgramUnsupported", "implementation_limit")),
  )
  let unresolved : Array[NativeClientModelHttpIssue] = [
    SavedSelectorUnavailable,
    Dispatch(InvalidProvider),
    Original(CustodyLost),
    Original(ConfigurationLimit),
    ForeignOriginal,
    Egress(ForeignOwner),
  ]
  for issue in unresolved {
    assert_eq(issue.preparation_refusal_problem(), None)
  }
}

///|
test "a later Model Checkpoint retains the resumed empty predecessor input" {
  assert_true(native_model_empty_successor(2L, 4L, Some(0)))
  assert_false(native_model_empty_successor(2L, 4L, Some(1)))
  assert_false(native_model_empty_successor(2L, 4L, None))
  assert_false(native_model_empty_successor(2L, 2L, Some(0)))
  assert_false(native_model_empty_successor(2L, 1L, Some(0)))
  let middle = @host.client_model_captured_input_receipt(
    "original-run",
    "sha256:" + "1".repeat(64),
    b"middle File input has no rows",
  )
  let first : @model.ModelScopeIndexLocation = {
    scope_cid: "sha256:" + "a".repeat(64),
    input_cid: "sha256:" + "b".repeat(64),
  }
  let following : @model.ModelScopeIndexLocation = {
    scope_cid: "sha256:" + "c".repeat(64),
    input_cid: middle.cid,
  }
  let delegated : @model.ModelScopeIndexLocation = {
    scope_cid: "sha256:" + "e".repeat(64),
    input_cid: "sha256:" + "f".repeat(64),
  }
  let fund = _ => true
  let admit = (revision, wire) => {
    @model.read_model_scope_index(
      revision,
      wire,
      (_, _, _) => Ok(()),
      @model.ModelCallEntryJournalIssue::ForeignOriginal,
    )
  }
  let settled = @model.prepare_model_scope_index_append([], first, fund)
    .unwrap()
    .unwrap()
  let second = @model.prepare_model_scope_index_append(
      admit(0L, settled).unwrap(),
      following,
      fund,
    )
    .unwrap()
    .unwrap()
  let waiting = @model.prepare_model_scope_index_append(
      admit(1L, second).unwrap(),
      delegated,
      fund,
    )
    .unwrap()
    .unwrap()
  let index_row : Ref[@sqlite.NativeJournalValue?] = Ref(
    Some({ revision: 2L, body: waiting, }),
  )
  let reads = []
  let charged = Ref([])
  let allow = Ref(true)
  let index = () => {
    read_native_model_captured_input_scope_index(
      (table, key, maximum) => {
        reads.push((table, key, maximum))
        match index_row.val {
          Some(value) => Ok(value)
          None => Err(@sqlite.NotFound)
        }
      },
      middle.run_definition_cid,
      (bytes, nodes, depth) => {
        charged.val.push((bytes, nodes, depth))
        if allow.val {
          Ok(())
        } else {
          Err(CapacityExceeded)
        }
      },
    )
  }
  let (_, decoded) = index().unwrap().unwrap()
  let requested = (
    "client_model_call_scopes",
    middle.run_definition_cid,
    @model.MODEL_SCOPE_INDEX_MAX_BYTES.to_int64(),
  )
  assert_eq(reads, [requested])
  assert_eq(charged.val, [(waiting.length(), 12, 2)])
  allow.val = false
  assert_true(index() is Err(CapacityExceeded))
  assert_eq(charged.val.length(), 2)
  index_row.val = Some({ revision: 1L, body: waiting, })
  assert_true(index() is Err(CustodyLost))
  index_row.val = None
  assert_true(index() is Ok(None))
  assert_eq(charged.val.length(), 2)
  assert_eq(reads, [requested, requested, requested, requested])
  guard decoded is [before, after, third] else {
    fail("the checkpoint did not append to both settled Model scopes")
  }
  assert_eq(before.scope_cid, first.scope_cid)
  assert_eq(before.input_cid, first.input_cid)
  assert_eq(after.scope_cid, following.scope_cid)
  assert_eq(after.input_cid, following.input_cid)
  assert_eq(third.scope_cid, delegated.scope_cid)
  assert_eq(third.input_cid, delegated.input_cid)
  let restored_middle = @host.client_model_captured_input_receipt_from_cid(
    middle.run_id,
    middle.run_definition_cid,
    after.input_cid,
  )
  assert_eq(restored_middle.owner_id, middle.owner_id)
  assert_eq(restored_middle.aad(), middle.aad())
  let empty = empty_model_scope_completion_key(middle, following.scope_cid)
  let retained : @sqlite.NativeJournalValue = {
    revision: 0L,
    body: @utf8.encode(middle.cid),
  }
  let read = (table, key, _) => {
    if table == empty.namespace_name && key == empty.key {
      Ok(retained)
    } else {
      Err(@sqlite.NotFound)
    }
  }
  assert_true(
    require_empty_model_scope_completion(
      restored_middle,
      after.scope_cid,
      read,
      (_, _, _) => true,
    )
    is Ok(_),
  )
  assert_true(
    require_empty_model_scope_completion(middle, third.scope_cid, read, (
      _,
      _,
      _,
    ) => true)
    is Err(CustodyLost),
  )
  assert_true(
    @model.prepare_model_scope_index_append(decoded, delegated, _ => false)
    is Ok(None),
  )
  assert_true(
    @model.prepare_model_scope_index_append(
      admit(0L, settled).unwrap(),
      { ..first, input_cid: following.input_cid, },
      fund,
    )
    is Err(ForeignOriginal),
  )
  assert_true(admit(1L, settled) is Err(ForeignOriginal))
}

///|
test "the first nonempty File Model owns the Source through its settlement acknowledgement" {
  let store = Ref("same Store original")
  let foreign = Ref("same Store original")
  let owner = Ref(UnselectedModelSource)
  let captures = Ref(0)
  let unexpected = Ref(0)
  let capture = () => {
    captures.val += 1
    Ok([
      @publication_store.prepare_native_model_waiting_source_capture(
        b"original checked Source",
      ).unwrap(),
    ])
  }
  let empty = advance_original_model_task_turn(
    () => Ok(()),
    () => {
      Ok(@local_driver.LocalManagedAdvance::{
        complete: true,
        waiting: false,
        await_io: false,
        settlement: None,
        progress: 0L,
        work: 0L,
      })
    },
    () => None,
    () => {
      unexpected.val += 1
      Err(@local.Fenced)
    },
    () => {
      unexpected.val += 1
      Err(@local.Fenced)
    },
    () => {
      unexpected.val += 1
      Err(@local.Fenced)
    },
    () => (),
    stage=0,
    step=0,
  )
  assert_true(empty is Ok(@local.ModelComplete))
  assert_eq(unexpected.val, 0)
  assert_true(owner.val is UnselectedModelSource)
  assert_true(
    select_model_source_settlement(owner, store, () => Err(ForeignOriginal))
    is Err(ForeignOriginal),
  )
  assert_true(owner.val is UnselectedModelSource)
  assert_true(
    select_model_source_settlement(owner, store, () => Ok([]))
    is Err(ForeignOriginal),
  )
  assert_true(owner.val is UnselectedModelSource)
  assert_true(journal_row_construction_working(0, 1, 2) is Some(_))
  assert_true(
    select_model_source_settlement(owner, store, capture)
    is Ok(FirstSourceReceipt([_])),
  )
  assert_true(
    select_model_source_settlement(owner, store, capture)
    is Err(ForeignOriginal),
  )
  assert_true(
    select_model_source_settlement(owner, foreign, capture)
    is Err(ForeignOriginal),
  )
  assert_false(acknowledge_model_source_settlement(owner, foreign))
  assert_true(acknowledge_model_source_settlement(owner, store))
  assert_false(acknowledge_model_source_settlement(owner, store))
  assert_true(
    select_model_source_settlement(owner, store, capture)
    is Ok(SettledSourceReceipt),
  )
  assert_true(
    select_model_source_settlement(owner, foreign, capture)
    is Err(ForeignOriginal),
  )
  assert_eq(captures.val, 1)
  let definition = "sha256:" + "a".repeat(64)
  let scope = "sha256:" + "b".repeat(64)
  let receipt = @host.client_model_captured_input_receipt(
    "run", definition, b"empty File input",
  )
  let other = @host.client_model_captured_input_receipt(
    "run", definition, b"other input",
  )
  let target = empty_model_scope_completion_key(receipt, scope)
  let retained : Ref[@sqlite.NativeJournalValue?] = Ref(None)
  let read = (table, key, limit) => {
    guard table == target.namespace_name &&
      key == target.key &&
      limit == @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64() &&
      retained.val is Some(row) else {
      return Err(@sqlite.NotFound)
    }
    Ok(row)
  }
  let fund = (_, _, _) => true
  assert_true(
    require_empty_model_scope_completion(receipt, scope, read, fund)
    is Err(CustodyLost),
  )
  retained.val = Some({ revision: 0L, body: @utf8.encode(other.cid), })
  assert_true(
    require_empty_model_scope_completion(receipt, scope, read, fund)
    is Err(CustodyLost),
  )
  retained.val = Some({ revision: 0L, body: @utf8.encode(receipt.cid), })
  assert_true(
    require_empty_model_scope_completion(receipt, scope, read, fund) is Ok(_),
  )
  assert_true(
    require_empty_model_scope_completion(
      receipt,
      "sha256:" + "c".repeat(64),
      read,
      fund,
    )
    is Err(CustodyLost),
  )
  assert_true(
    require_empty_model_scope_completion(
      { ..receipt, run_definition_cid: "sha256:" + "d".repeat(64), },
      scope,
      read,
      fund,
    )
    is Err(CustodyLost),
  )
}

///|
test "File stop selects only the unresolved occurrence among retained Model outputs" {
  assert_eq(joined_unfinished_file_model(1, [true].iter()), None)
  assert_eq(joined_unfinished_file_model(2, [true, false].iter()), Some(1))
  assert_eq(joined_unfinished_file_model(2, [false, true].iter()), Some(0))
  assert_eq(joined_unfinished_file_model(2, [true, true].iter()), None)
  assert_eq(joined_unfinished_file_model(2, [true].iter()), None)
  assert_eq(joined_unfinished_file_model(3, [false, true, false].iter()), None)
}

///|
test "a resumed HTTP stop requires the unique unresolved owner, not an earlier settlement" {
  let prior = Ref(false)
  let claimed = Ref(true)
  let pending = Ref(true)
  for works in [[prior, claimed], [claimed, prior]] {
    let (unknown, owner) = unsettled_model_owner(works, work => work.val)
    assert_true(unknown)
    assert_true(owner is Some(work) && physical_equal(work, claimed))
  }
  let (multiple, ambiguous) = unsettled_model_owner([claimed, pending], work => {
    work.val
  })
  assert_true(multiple && ambiguous is None)
  let (unknown, owner) = unsettled_model_owner([prior], work => work.val)
  assert_true(!unknown && owner is None)
}

///|
test "only the same pre-Entry Raw refusal can stop after successful Read return" {
  for
    scenario in [
      "denied", "return", "different", "unknown", "not-recorded", "stop", "saved",
    ] {
    let events = []
    let mut refusal = None
    let result = persist_scheduled_model_entry(
      step => {
        let observed = step()
        events.push("returned")
        if scenario == "return" {
          return Err(@local.FinalizationLimit)
        }
        if scenario == "different" {
          refusal = Some(RawDenied("other"))
        }
        observed.map_err(_ => @local.Fenced)
      },
      () => {
        events.push("entry")
        match scenario {
          "saved" => Ok(())
          "unknown" => Err(ForeignOriginal)
          _ => {
            refusal = if scenario == "not-recorded" {
              Some(NotPersisted)
            } else {
              Some(RawDenied("original"))
            }
            Err(Transport(RawPolicy(Authorization(@authorization.Denied))))
          }
        }
      },
      () => refusal,
      () => {
        events.push("stop")
        if scenario == "stop" {
          Err(@local.MissingOutput)
        } else {
          Ok(())
        }
      },
    )
    if scenario == "denied" || scenario == "stop" {
      assert_eq(events, ["entry", "returned", "stop"])
    } else {
      assert_eq(events, ["entry", "returned"])
    }
    match scenario {
      "denied" =>
        assert_true(
          result is Err(@local.ModelDispatchRefused(AuthorizationRefused)),
        )
      "return" => assert_true(result is Err(@local.FinalizationLimit))
      "stop" => assert_true(result is Err(@local.MissingOutput))
      "saved" => assert_true(result is Ok(_))
      _ => assert_true(result is Err(@local.Fenced))
    }
  }
}

///|
test "returned Model work distinguishes settled calls and untouched slots from unresolved originals" {
  let scope = "scope"
  let saved : NativeRecoveredModelAttempt = {
    cid: "saved-attempt",
    has_ordinal: true,
  }
  let count = (state : Bool?) => {
    let reservation = state.map(settled => (1L, if settled { 2L } else { 1L }))
    @model.model_call_recovery_inventory(2, reservation, slot => {
      Ok(if slot == 0 && state is Some(_) { (state, 1L) } else { (None, 0L) })
    }).unwrap()
  }
  let empty_census = count(None)
  let settled_census = count(Some(true))
  let pending_census = count(Some(false))
  let untouched : NativeModelRecoveryInventory = {
    inventory: empty_census,
    slots: [Untouched, Untouched],
  }
  let settled : NativeModelRecoveryInventory = {
    inventory: settled_census,
    slots: [Settled(saved), Untouched],
  }
  let entered = [(scope, Some((0, saved.cid)))]
  assert_true(untouched.is_final_for_returned_work(scope, [], None))
  assert_true(settled.is_final_for_returned_work(scope, entered, None))
  assert_true(settled.is_final_for_returned_work(scope, [(scope, None)], None))
  assert_false(untouched.is_final_for_returned_work(scope, entered, None))
  assert_false(
    settled.is_final_for_returned_work(
      scope,
      [(scope, Some((0, "foreign")))],
      None,
    ),
  )
  assert_false(
    settled.is_final_for_returned_work(
      scope,
      [(scope, Some((1, saved.cid)))],
      None,
    ),
  )
  let pending : NativeModelRecoveryInventory = {
    inventory: pending_census,
    slots: [Pending(saved), Untouched],
  }
  let no_ordinal : NativeModelRecoveryInventory = {
    ..settled,
    slots: [Settled({ ..saved, has_ordinal: false, }), Untouched],
  }
  let wrong_order : NativeModelRecoveryInventory = {
    ..settled,
    slots: [Untouched, Settled(saved)],
  }
  assert_true(
    pending.is_final_for_returned_work(scope, entered, Some((0, saved.cid))),
  )
  assert_false(
    pending.is_final_for_returned_work(scope, entered, Some((0, "foreign"))),
  )
  assert_false(
    pending.is_final_for_returned_work(scope, entered, Some((1, saved.cid))),
  )
  assert_false(pending.is_final_for_returned_work(scope, entered, None))
  assert_false(no_ordinal.is_final_for_returned_work(scope, entered, None))
  assert_false(wrong_order.is_final_for_returned_work(scope, entered, None))
}

///|
test "returned Model work keeps an inherited pending Entry and verifies its new settlement" {
  let old : NativeRecoveredModelAttempt = {
    cid: "original",
    has_ordinal: true,
  }
  let new : NativeRecoveredModelAttempt = {
    cid: "returned",
    has_ordinal: true,
  }
  let pending = @model.model_call_recovery_inventory(2, Some((1L, 1L)), slot => {
    Ok(if slot == 0 { (Some(false), 1L) } else { (None, 0L) })
  }).unwrap()
  let mixed = @model.model_call_recovery_inventory(2, Some((2L, 3L)), slot => {
    Ok((Some(slot == 1), 1L))
  }).unwrap()
  let before : NativeModelRecoveryInventory = {
    inventory: pending,
    slots: [Pending(old), Untouched],
  }
  let after : NativeModelRecoveryInventory = {
    inventory: mixed,
    slots: [Pending(old), Settled(new)],
  }
  let current_work = [("scope", Some((1, new.cid)))]
  assert_true(
    before.preserves_returned_work_entries(after, "scope", current_work),
  )
  assert_false(after.is_final_for_returned_work("scope", current_work, None))
  assert_false(
    before.preserves_returned_work_entries(after, "scope", [
      ("scope", Some((0, old.cid))),
    ]),
  )
  assert_false(
    before.preserves_returned_work_entries(after, "scope", [
      ("scope", Some((1, old.cid))),
    ]),
  )
  assert_false(
    before.preserves_returned_work_entries(
      { ..after, slots: [Pending(new), Settled(new)], },
      "scope",
      current_work,
    ),
  )
  assert_false(
    before.preserves_returned_work_entries(
      { ..after, slots: [Pending(old), Pending(new)], },
      "scope",
      current_work,
    ),
  )
  assert_false(
    before.preserves_returned_work_entries(
      {
        ..after,
        slots: [Pending(old), Settled({ ..new, has_ordinal: false, })],
      },
      "scope",
      current_work,
    ),
  )
}
