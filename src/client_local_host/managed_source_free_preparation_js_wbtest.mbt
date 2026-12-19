///|
test "managed ledger preparation retains its first capacity original through open and retirement" {
  check_source_free_task_driver(Allow)
}

///|
test "Host task failure keeps its original cleanup while the Compute scope is unavailable" {
  check_source_free_task_driver(RevokeOnReturn)
}

///|
test "Host callback revocation refuses the next provider advance before it consumes work" {
  check_source_free_task_driver(RevokeOnReentry)
}

///|
test "Local Result handoff refuses revocation after task completion" {
  check_source_free_task_driver(RevokeBeforeRows)
}

///|
test "ORDER BY checks current at Compute entry and return without checking inside the sort" {
  for decision in [Allow, RevokeOnSortEntry, RevokeOnSortReturn] {
    check_source_free_task_driver(decision, ordered=true)
  }
}

///|
test "Local task transfer retains null and escaped Unicode in the published row wire" {
  check_source_free_task_driver(Allow, ordered=true, typed_values=true)
}

///|
priv enum SortCurrentPhase {
  OutsideSort
  EnteringSort
  ReturningSort
}

///|
priv enum SourceFreeTaskDriverDecision {
  Allow
  RevokeOnReturn
  RevokeOnReentry
  RevokeBeforeRows
  RevokeOnSortEntry
  RevokeOnSortReturn
}

///|
fn check_source_free_task_driver(
  decision : SourceFreeTaskDriverDecision,
  ordered~ : Bool = false,
  typed_values~ : Bool = false,
) -> Unit raise {
  let prepared = if typed_values {
    single_source_free_capacity_prepared(
      document=(
        #|{"version":"actql/0.1","id":"typed-transfer","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"label":{"type":"string","nullable":true}},"rows":[{"id":3,"label":null},{"id":1,"label":"é😀\n"},{"id":3,"label":"c"},{"id":1,"label":"a"}]},"as":"values"}],"results":{"rows":{"from":"values","fields":["id","label"]}}},{"id":"ordered","inputs":{"source":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"source","sort":[{"field":"id","dir":"asc","nulls":"first"},{"field":"label","dir":"asc","nulls":"first"}],"as":"sorted"}],"results":{"rows":{"from":"sorted","fields":["id","label"]}}}],"results":{"answer":{"from":{"stage":"ordered","result":"rows"}}}}
      ),
    )
  } else if ordered {
    single_source_free_capacity_prepared(
      document=(
        #|{"version":"actql/0.1","id":"sort-check-borders","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"label":{"type":"string","nullable":false}},"rows":[{"id":3,"label":"d"},{"id":1,"label":"b"},{"id":3,"label":"c"},{"id":1,"label":"a"}]},"as":"values"}],"results":{"rows":{"from":"values","fields":["id","label"]}}},{"id":"ordered","inputs":{"source":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"source","sort":[{"field":"id","dir":"asc","nulls":"first"},{"field":"label","dir":"asc","nulls":"first"}],"as":"sorted"}],"results":{"rows":{"from":"sorted","fields":["id","label"]}}}],"results":{"answer":{"from":{"stage":"ordered","result":"rows"}}}}
      ),
    )
  } else {
    single_source_free_capacity_prepared()
  }
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  // This explicit ordinary Root fixture supplies its original admission;
  // neither preparation nor reading its plan creates physical backing.
  let quote = installed_managed_run_requirements(
    prepared,
    [],
    "{}",
    "{}",
    [],
    [],
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let reference = capture_parent_original(
    publication_test_loader(publication_test_url()),
    prepared,
    FixedArray::from_array(quote),
  )
  let admission = @resources.prepare_node_managed_run_admission(
    reference, prepared,
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "first-capacity-original",
  ).unwrap()
  let run = begin_installed_managed_run(admission, prepared, request).unwrap()
  assert_true(run.source_free_preparation is None)
  let ledger = prepare_installed_managed_run_ledger(
    run,
    prepared,
    request,
    [],
    [],
    [],
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  guard run.source_free_preparation is Some(first) else {
    fail("the first checked plan must survive its Ledger projection")
  }
  let sequences = first.sequences
  let before = @resources.ledger_usage(ledger)
  assert_true(
    physical_equal(
      prepare_installed_managed_run_ledger(
        run,
        prepared,
        request,
        [],
        [],
        [],
        installed,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
      ).unwrap(),
      ledger,
    ),
  )
  assert_true(physical_equal(run.source_free_preparation.unwrap(), first))
  let setup = open_installed_managed_source_free_host(
      run,
      prepared,
      request,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      true,
    )
    .unwrap()
    .unwrap()
  assert_true(physical_equal(run.source_free_preparation.unwrap(), first))
  assert_true(physical_equal(first.sequences, sequences))
  assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
  let seen = []
  let revoked_during_compute = decision is RevokeOnReturn ||
    decision is RevokeOnReentry
  let cleanup_ready = Ref(!revoked_during_compute)
  let authorized = Ref(true)
  let refused_on_reentry = Ref(false)
  let sort_phase : Ref[SortCurrentPhase] = Ref(OutsideSort)
  let sort_entry_checks = Ref(0)
  let sort_return_checks = Ref(0)
  let sort_stopped_without_advancing = Ref(false)
  let result = execute_source_free_local_tasks_guarded(
    setup,
    64,
    100000,
    () => {
      match sort_phase.val {
        OutsideSort => authorized.val
        EnteringSort => {
          sort_entry_checks.val += 1
          !(decision is RevokeOnSortEntry)
        }
        ReturningSort => {
          sort_phase.val = OutsideSort
          sort_return_checks.val += 1
          !(decision is RevokeOnSortReturn)
        }
      }
    },
    cleanup_ready=Some(() => cleanup_ready.val),
    drive_task=Some((index, operations) => {
      seen.push(index)
      if ordered {
        let sorting = index == 1
        let before = if sorting && decision is RevokeOnSortEntry {
          (operations.cumulative_provider_work)().to_option()
        } else {
          None
        }
        if sorting {
          sort_phase.val = EnteringSort
        }
        let computed = (operations.execute)()
        if sorting {
          if computed is Ok(_) {
            sort_phase.val = ReturningSort
          } else {
            sort_phase.val = OutsideSort
            sort_stopped_without_advancing.val = computed
              is Err(Execution(Stopped)) &&
              before is Some(_) &&
              before == (operations.cumulative_provider_work)().to_option()
          }
        }
        return computed.map_err(issue => Driver(issue))
      }
      // Host-pumped mode advances the exact already selected operations.
      if decision is RevokeOnReentry {
        match (operations.advance)(1) {
          Err(issue) => return Err(Driver(issue))
          Ok(_) => ()
        }
        let used = (operations.cumulative_provider_work)().unwrap_or(-1L)
        authorized.val = false
        refused_on_reentry.val = (operations.advance)(64)
          is Err(Execution(Stopped))
        if !refused_on_reentry.val ||
          (operations.cumulative_provider_work)().unwrap_or(-1L) != used {
          return Err(UnsupportedGraph)
        }
        return Ok(())
      }
      let mut complete = false
      for _ in 0..<1024 {
        match (operations.advance)(64) {
          Err(issue) => return Err(Driver(issue))
          Ok(value) => {
            if value.waiting || value.await_io || value.settlement is Some(_) {
              return Err(UnsupportedGraph)
            }
            if value.complete {
              complete = true
              break
            }
          }
        }
      }
      if complete {
        if decision is RevokeOnReturn {
          authorized.val = false
        }
        Ok(())
      } else {
        Err(FinalizationLimit)
      }
    }),
  )
  if ordered {
    assert_eq(seen, [0, 1])
    assert_eq(sort_entry_checks.val, 1)
    assert_eq(
      sort_return_checks.val,
      if decision is RevokeOnSortEntry {
        0
      } else {
        1
      },
    )
    assert_eq(sort_stopped_without_advancing.val, decision is RevokeOnSortEntry)
  } else {
    assert_eq(seen, [0])
  }
  if decision is (RevokeOnSortEntry | RevokeOnSortReturn) {
    guard result is Err(failure) else {
      fail("a fenced sort must not produce an execution to publish")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_false(
      @strategy.captured_task_completed(
        @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
        1,
      ),
    )
    assert_true(retry_local_values_execution_failure_cleanup(failure))
  } else if revoked_during_compute {
    guard result is Err(failure) else {
      fail("the same task must retain its primary refusal")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_eq(refused_on_reentry.val, decision is RevokeOnReentry)
    assert_false(
      @strategy.captured_task_completed(
        @host_driver.dispatch_driver_run(@builtin.configured_host_driver(setup)),
        0,
      ),
    )
    assert_true(local_values_execution_failure_cleanup_pending(failure))
    assert_false(retry_local_values_execution_failure_cleanup(failure))
    cleanup_ready.val = true
    assert_true(retry_local_values_execution_failure_cleanup(failure))
  } else {
    let execution = result.unwrap()
    let expected = if typed_values {
      [
        (
          #|{"id":1,"label":"a"}
        ),
        (
          #|{"id":1,"label":"é😀\n"}
        ),
        (
          #|{"id":3,"label":null}
        ),
        (
          #|{"id":3,"label":"c"}
        ),
      ]
    } else if ordered {
      [
        "{\"id\":1,\"label\":\"a\"}", "{\"id\":1,\"label\":\"b\"}", "{\"id\":3,\"label\":\"c\"}",
        "{\"id\":3,\"label\":\"d\"}",
      ]
    } else {
      ["{\"id\":1}", "{\"id\":2}"]
    }
    assert_eq(execution.rows().unwrap(), expected)
    if typed_values {
      // The typed handoff pays the same UTF-8 bytes including escaped text.
      assert_eq(@resources.ledger_usage(ledger).transferred_bytes, 88L)
    }
    if decision is RevokeBeforeRows {
      authorized.val = false
      assert_true(execution.rows() is Err(Fenced))
    }
    assert_true(execution.close())
  }
  retire_installed_managed_run(run).unwrap()
  assert_true(run.source_free_preparation is None)
  assert_true(require_installed_managed_run(run) is Err(Retired))
}

///|
test "Pure prepared module selects its original factory before Run and never calls the late factory" {
  for retained_output in [false, true] {
    let prepared = single_source_free_capacity_prepared()
    let assets = @publication_host.client_local_product_assets()
    let contracts = prepare_installed_sequence_contracts(
      assets.registry,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    let prepared_calls = Ref(0)
    let late_calls = Ref(0)
    let original = prepare_installed_managed_source_free_with_contracts(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      retained_output~,
      provider_factory=_ => {
        prepared_calls.val += 1
        []
      },
    ).unwrap()
    assert_eq(prepared_calls.val, 1)
    let selected = original.configuration.unwrap()
    let quote = prepared_installed_managed_source_free_requirements(original)
    ignore(prepared_installed_managed_source_free_requirements(original))
    assert_eq(prepared_calls.val, 1)
    let request = @publication_host.prepare_source_free_client_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      "pure-module-original",
    ).unwrap()
    // Explicit imported admission ports, not a physical allocator/ACK fixture.
    let reference = capture_parent_original(
      publication_test_loader(publication_test_url()),
      prepared,
      FixedArray::from_array(quote),
    )
    let admission = @resources.prepare_node_managed_run_admission(
      reference, prepared,
    ).unwrap()
    let raw = source_free_installed_managed_preparation_owned(
        Pure(prepared),
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        false,
      )
      .to_option()
      .unwrap()
    assert_true(
      begin_prepared_installed_managed_source_free_run(
        admission, prepared, request, raw,
      )
      is Err(ForeignOriginal),
    )
    let run = begin_prepared_installed_managed_source_free_run(
      admission, prepared, request, original,
    ).unwrap()
    assert_true(
      open_installed_managed_source_free_host(
        run,
        prepared,
        request,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        !retained_output,
      )
      is Err(ForeignOriginal),
    )
    assert_true(run.source_free_captured is None)
    let host = open_installed_managed_source_free_host(
        run,
        prepared,
        request,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        retained_output,
        provider_factory=_ => {
          late_calls.val += 1
          []
        },
      )
      .unwrap()
      .unwrap()
    assert_eq(prepared_calls.val, 1)
    assert_eq(late_calls.val, 0)
    let installed = @builtin.configured_local_module(
      @builtin.configured_host_modules(host),
    ).unwrap()
    assert_true(
      physical_equal(
        @local_driver.local_dispatch_original_preparation(installed).unwrap(),
        selected.dispatch,
      ),
    )
    assert_true(
      open_installed_managed_source_free_host(
        run,
        prepared,
        request,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        retained_output,
      )
      is Err(AlreadyBound),
    )
    let execution = if retained_output {
      execute_source_free_local_tasks_guarded(host, 64, 100000, () => true).unwrap()
    } else {
      execute_source_free_local_tasks_guarded(host, 64, 100000, () => true).unwrap()
    }
    assert_eq(execution.rows().unwrap(), ["{\"id\":1}", "{\"id\":2}"])
    assert_true(execution.close())
    retire_installed_managed_run(run).unwrap()
    assert_true(run.source_free_preparation is None)
    assert_eq(prepared_calls.val, 1)
    assert_eq(late_calls.val, 0)
  }
}

///|
test "Pure prepared failed module binding retains the only issued graph until original retirement" {
  let prepared = single_source_free_capacity_prepared()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let calls = Ref(0)
  let original = prepare_installed_managed_source_free_with_contracts(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => {
      calls.val += 1
      []
    },
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "pure-module-bind-failure",
  ).unwrap()
  let reference = capture_parent_original(
    publication_test_loader(publication_test_url()),
    prepared,
    FixedArray::from_array(
      prepared_installed_managed_source_free_requirements(original),
    ),
  )
  let admission = @resources.prepare_node_managed_run_admission(
    reference, prepared,
  ).unwrap()
  let run = begin_prepared_installed_managed_source_free_run(
    admission, prepared, request, original,
  ).unwrap()
  // This is module registration liveness, not Account/current authority.
  @connector.close_capability_registry(original.configuration.unwrap().registry)
  assert_true(
    open_installed_managed_source_free_host(
      run,
      prepared,
      request,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      true,
    )
    is Ok(None),
  )
  let issued = run.source_free_captured.unwrap()
  assert_true(
    open_installed_managed_source_free_host(
      run,
      prepared,
      request,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      true,
    )
    is Err(AlreadyBound),
  )
  assert_true(physical_equal(run.source_free_captured.unwrap(), issued))
  assert_eq(calls.val, 1)
  assert_eq(@resources.ledger_usage(run.ledger.unwrap()).attempts, 0)
  retire_installed_managed_run(run).unwrap()
  assert_true(run.source_free_preparation is None)
  assert_true(run.source_free_captured is None)
}
