///|
async test "a selected Model wait resumes the same admitted task and currentness fence" {
  for
    mode in [
      "resume", "lost-current", "lost-before-task", "failed-io", "physical", "physical-lost",
    ] {
    let prepared = source_free_tasks_original_union()
    let assets = @publication_host.client_local_product_assets()
    let contracts = prepare_installed_sequence_contracts(
      assets.registry,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    let requirements = prepare_source_free_local_requirements(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
    let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
    let setup = open_source_free_local_retained_host_on_ledger(
      prepared,
      ledger,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      requirements=Some(requirements),
    ).unwrap()
    let run = @host_driver.dispatch_driver_run(
      @builtin.configured_host_driver(setup),
    )
    let prepared_predecessors : Array[Int32] = []
    let admitted = Ref(true)
    let recorded_tasks : Array[Int32] = []
    @strategy.install_managed_strategy_recorder(run, (selected, task, _) => {
      guard admitted.val &&
        physical_equal(selected, run) &&
        @strategy.next_captured_task(run) == Some(task) else {
        return Err(ForeignCapture)
      }
      recorded_tasks.push(task)
      Ok(())
    }).unwrap()
    assert_true(
      @strategy.install_managed_strategy_recorder(run, (_, _, _) => {
        Err(ForeignCapture)
      })
      is Err(NotReady),
    )
    let returned = Ref(true)
    let authorized : Array[Int32] = []
    let selected = Ref(0)
    let physical_waits = Ref(0)
    let resumed = Ref(0)
    let inside_boundary = Ref(false)
    let selected_in_boundary = Ref(false)
    let advanced_in_boundary = Ref(false)
    let completion_needs_request = Ref(false)
    let boundaries : Array[Int32] = []
    let completions : Array[Int32] = []
    let scope = prepare_local_tasks_guarded(
      setup,
      64,
      100000,
      () => {
        admitted.val && (!completion_needs_request.val || inside_boundary.val)
      },
      finish_local_values_execution,
      first=0,
      prepare_source_receipt=(_, _) => Ok(None),
      cleanup_ready=Some(() => returned.val),
      prepare_source_predecessors=Some((task, original) => {
        guard !inside_boundary.val &&
          local_task_preparation_matches(original, run, task) &&
          !local_task_preparation_matches(original, run, task + 1) &&
          original.borrow_predecessors(run, task) is Some(_) &&
          original.borrow_predecessors(run, task + 1) is None else {
          return Err(Fenced)
        }
        if mode != "physical" &&
          mode != "physical-lost" &&
          authorized.last() != Some(task) {
          return Err(Fenced)
        }
        prepared_predecessors.push(task)
        if mode == "lost-before-task" {
          admitted.val = false
        }
        Ok(())
      }),
      scheduled_model=Some((index, operations) => {
        if index != 0 {
          return None
        }
        if prepared_predecessors.last() != Some(index) {
          return Some(_ => Err(Fenced))
        }
        selected.val += 1
        selected_in_boundary.val = inside_boundary.val
        Some(quantum => {
          advanced_in_boundary.val = advanced_in_boundary.val ||
            inside_boundary.val
          if physical_waits.val == 0 {
            if mode == "physical" || mode == "physical-lost" {
              return Ok(
                ModelAwaitPhysical(() => {
                  physical_waits.val += 1
                  admitted.val = mode != "physical-lost"
                  Ok(())
                }),
              )
            }
            return Ok(
              ModelAwaitIo(async fn() noraise {
                @async.pause()
                physical_waits.val += 1
                if mode == "lost-current" {
                  admitted.val = false
                }
                if mode == "failed-io" {
                  returned.val = false
                  Err(MissingOutput)
                } else {
                  Ok(())
                }
              }),
            )
          }
          resumed.val += 1
          (operations.advance)(quantum)
          .map_err(issue => Driver(issue))
          .map(progress => {
            if progress.complete {
              completion_needs_request.val = mode == "resume"
              ModelComplete
            } else {
              ModelYield
            }
          })
        })
      }),
    ).unwrap()
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = index => {
      authorized.push(index)
      Ok(())
    }
    if mode == "physical" || mode == "physical-lost" {
      let result = drive_local_task_execution_scope(scope)
      assert_eq(selected.val, 1)
      assert_eq(physical_waits.val, 1)
      match (mode, result) {
        ("physical", Ok(execution)) => {
          assert_true(resumed.val > 0)
          assert_eq(execution.rows().unwrap(), ["{\"n\":1}", "{\"n\":2}"])
          assert_true(execution.close())
        }
        ("physical-lost", Err(failure)) => {
          assert_eq(resumed.val, 0)
          assert_true(local_values_execution_failure_issue(failure) is Fenced)
          assert_true(retry_local_values_execution_failure_cleanup(failure))
        }
        _ =>
          fail("physical wait must return to the original task under its fence")
      }
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
      continue
    }
    let outcome = drive_scheduled_local_tasks(
      scope,
      authorize,
      () => 0.0,
      () => true,
      with_task_boundary_turn=Some((task, boundary) => {
        boundaries.push(task)
        let completing = completion_needs_request.val
        if completing {
          completions.push(task)
        }
        inside_boundary.val = true
        boundary()
        inside_boundary.val = false
        if completing {
          completion_needs_request.val = false
        }
        true
      }),
    )
    assert_eq(prepared_predecessors, authorized)
    if mode == "lost-before-task" {
      guard outcome is Err((failure, None)) else {
        fail("loss of the original authority must stop before the Task turn")
      }
      assert_true(local_values_execution_failure_issue(failure) is Fenced)
      assert_eq(authorized, [0])
      assert_eq(selected.val, 0)
      assert_eq(recorded_tasks, [])
      assert_eq(boundaries, [])
      assert_true(retry_local_values_execution_failure_cleanup(failure))
      assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
      continue
    }
    assert_true(selected_in_boundary.val)
    assert_false(advanced_in_boundary.val)
    assert_eq(selected.val, 1)
    assert_eq(physical_waits.val, 1)
    match (mode, outcome) {
      ("resume", Ok((execution, _))) => {
        let expected = []
        for task in authorized {
          expected.push(task)
          expected.push(task)
        }
        assert_eq(boundaries, expected)
        assert_eq(completions, [0])
        assert_eq(recorded_tasks, authorized)
        assert_true(resumed.val > 0)
        assert_eq(execution.rows().unwrap(), ["{\"n\":1}", "{\"n\":2}"])
        assert_true(execution.close())
      }
      ("lost-current" | "failed-io", Err((failure, None))) => {
        assert_eq(boundaries, authorized)
        assert_true(completions.is_empty())
        assert_eq(resumed.val, 0)
        assert_eq(authorized, [0])
        // The original task was selected but its fixture paused before the
        // first Compute advance, so its refusal must never enter an attempt.
        assert_eq(@resources.ledger_usage(ledger).attempts, 0)
        if mode == "failed-io" {
          assert_true(local_values_execution_failure_cleanup_pending(failure))
          assert_false(retry_local_values_execution_failure_cleanup(failure))
          returned.val = true
        }
        assert_true(retry_local_values_execution_failure_cleanup(failure))
        match mode {
          "lost-current" =>
            assert_true(local_values_execution_failure_issue(failure) is Fenced)
          _ =>
            assert_true(
              local_values_execution_failure_issue(failure) is MissingOutput,
            )
        }
      }
      _ =>
        fail(
          "the original Model task must finish or retain the existing refusal",
        )
    }
    assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
    assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  }
}

///|
test "an ordinary compute pause cannot request a Model wait" {
  let task : LocalValuesPreparedTask = {
    advance_compute_original: _ => {
      local_values_compute_observation({
        complete: false,
        waiting: true,
        await_io: false,
        settlement: None,
        progress: 0L,
        work: 0L,
      })
    },
    finalization: None,
    complete_original: () => abort("ordinary pause must never complete"),
    current: () => true,
    refuse: failed_local_values_execution,
  }
  guard task.poll_compute(64) is Err(failure) else {
    fail("an unclassified pause must refuse")
  }
  assert_true(
    local_values_execution_failure_issue(failure)
    is Driver(Configuration(InputUnavailable)),
  )
}
