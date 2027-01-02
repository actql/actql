///|
test "Local Relation physical batches keep original work owner and refuse unspent overrun" {
  let mut measured_chain_work = 0L
  let mut measured_capture_work = 0L
  let mut measured_export_work = 0L
  for
    mode in [
      "chain-measure", "chain-reduced", "measure", "no-export", "exact", "one-short",
    ] {
    let chain = mode == "chain-measure" || mode == "chain-reduced"
    let refused = mode == "no-export" || mode == "one-short"
    let (run, issuer) = if chain {
      captured_graph_fixture(
        dag_two_consumers_of_compute_a=true,
        count=true,
        count_filter_chain=true,
        keyed_count_filter_chain=true,
      )
    } else {
      // Give the same retained rows a single producing operation so its
      // snapshot can reach zero or one-short independently of earlier work.
      let program =
        #|{"version":"actql/0.1","id":"p","params":{"minimum":{"type":"number","nullable":false}},"stages":[{"id":"a","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > $minimum","as":"filtered"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}},{"id":"projected","inputs":{"x":{"result":{"stage":"a","result":"r"}}},"steps":[{"sort":[{"id":"asc"}],"as":"out"}],"results":{"r":{"from":"out","fields":["id"]}}}],"results":{"out":{"from":{"stage":"projected","result":"r"}}}}
      captured_graph_fixture(
        checked_program=Some(
          query_checked_program_fixture(program_text=Some(program)),
        ),
      )
    }
    let graph = @strategy.captured_dag_graph(run)
    let registry = search_registry()
    let limits = dispatch_test_limits()
    let max_work = match mode {
      "measure" | "chain-measure" => limits.local_execution.max_work
      "chain-reduced" => (measured_chain_work - 1L).to_int()
      "no-export" => measured_capture_work.to_int()
      "exact" => (measured_capture_work + measured_export_work).to_int()
      _ => (measured_capture_work + measured_export_work - 1L).to_int()
    }
    let execution = { ..limits.local_execution, max_work, }
    let installed = @local_driver.prepare_local_dispatch_module(
      @host_driver.open_dispatch_driver(run),
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      dispatch_test_generated(run),
      execution,
      limits.guards,
      limits.candidate_work,
    ).unwrap()
    @local_driver.configure_local_retained_inputs(
      installed,
      {
        max_rows: 100,
        values: execution.rows.input_values,
        wire: retained_attempt_wire_limits(),
        row: {
          max_bytes: 100,
          max_nodes: 20,
          max_depth: 4,
          max_text_bytes: 100,
        },
        max_batch_bytes: 256,
      },
      None,
      metadata=Some({
        name_bytes: 1000,
        bridge_entries: 100,
        completion_entries: 100,
        schema: {
          max_fields: 1,
          max_bytes: 1000,
          max_nodes: 100,
          max_depth: 4,
        },
        result_workspace_entries: 100,
        result_rows_reserved: None,
        retained_bytes: 8192L,
      }),
    ).unwrap()
    let owner = @strategy.graph_task_owner(graph, 1).unwrap()
    let setup : @local_driver.LocalManagedDispatchConfiguration[Int32] = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed,
        [@local_driver.local_managed_captured_relation_input()],
        @execution.process_managed_obligations(owner),
        0L,
      )
      .unwrap()
      .unwrap()
    let operations = @local_driver.start_local_managed_dispatch_node(
      setup,
      retained_relation=!chain,
    ).unwrap()
    let mut complete = false
    let mut charged = 0L
    for _ in 0..<1000 {
      let poll = (operations.advance)(1).unwrap()
      charged += poll.work
      if poll.complete {
        complete = true
        break
      }
    }
    assert_true(complete)
    let original_work = (operations.cumulative_provider_work)().unwrap()
    assert_eq(original_work, charged)
    if mode == "chain-measure" {
      assert_true(original_work > 0L && original_work < max_work.to_int64())
      measured_chain_work = original_work
    } else if chain {
      assert_eq(original_work, measured_chain_work)
      assert_true(original_work > max_work.to_int64())
    } else if mode == "measure" {
      assert_true(original_work > 0L && original_work < max_work.to_int64())
      measured_capture_work = original_work
    } else {
      assert_eq(original_work, measured_capture_work)
    }
    assert_eq((operations.output_row)(0).unwrap(), "{\"id\":2}")
    assert_eq((operations.output_row)(1).unwrap(), "{\"id\":3}")
    let released = Ref(false)
    let snapshot = (operations.prepare_relation_snapshot)(fn() { released.val })
      .unwrap()
      .unwrap()
    let text = StringBuilder()
    let mut spent = 0L
    let mut parts = 0
    let mut saved = false
    let mut rejected = false
    for _ in 0..<1000 {
      match (snapshot.advance_save)(7) {
        Err(@local_driver.ControlWorkLimit(limit)) => {
          assert_true(refused)
          assert_eq(limit, max_work)
          rejected = true
          break
        }
        Err(_) => fail("unexpected snapshot failure")
        Ok(next) => {
          assert_true(mode != "no-export")
          assert_true(next.work >= 0L && next.work <= 7L)
          spent += next.work
          assert_eq(
            (operations.cumulative_provider_work)().unwrap(),
            original_work + spent,
          )
          if next.progress > 0L {
            // A staged physical frame is borrowed until the adapter takes it;
            // another advance cannot allocate a second outstanding frame.
            assert_true(
              (snapshot.advance_save)(1) is Err(@local_driver.Configuration(_)),
            )
            assert_eq(
              (operations.cumulative_provider_work)().unwrap(),
              original_work + spent,
            )
          }
          let part = (snapshot.take_output)().unwrap()
          if part != "" {
            parts += 1
            text.write_string(part)
          }
          if next.complete {
            saved = true
            break
          }
        }
      }
    }
    if refused {
      assert_true(rejected && !saved)
      assert_eq(spent, max_work.to_int64() - original_work)
      assert_eq(
        (operations.cumulative_provider_work)().unwrap(),
        original_work + spent,
      )
      assert_true((snapshot.content)() is Err(_))
    } else {
      assert_true(saved && !rejected)
      assert_true(spent > 2L)
      if mode == "chain-measure" || mode == "measure" {
        assert_true(original_work + spent < max_work.to_int64())
        if mode == "chain-measure" {
          measured_export_work = spent
        } else {
          assert_eq(spent, measured_export_work)
        }
      } else {
        assert_eq(spent, measured_export_work)
      }
      assert_eq(parts, 2)
      assert_eq(text.to_string(), "[{\"id\":2},{\"id\":3}]")
      let content = (snapshot.content)().unwrap()
      assert_eq(content.bytes, @utf8.encode(text.to_string()).length())
      assert_eq(
        content.cid,
        "sha256:c274ffec8cbb1b1361fa532c9f95243ee4fe16ef1907f39a1525e3f525128677",
      )
      if mode == "chain-measure" {
        (snapshot.release_source)(content.cid, fn() { !released.val }).unwrap()
        assert_false((snapshot.source_available)())
        assert_true((operations.output_row)(0) is Err(_))
        (snapshot.begin_reload)().unwrap()
        (snapshot.append_reload)("{\"id\":2}").unwrap()
        (snapshot.append_reload)("{\"id\":3}").unwrap()
        (snapshot.finish_reload)().unwrap()
        released.val = true
        for _ in 0..<1000 {
          if (snapshot.cleanup_references)(7) {
            break
          }
        }
        (snapshot.finish)().unwrap()
        assert_true((snapshot.source_available)())
        assert_eq((operations.output_row)(0).unwrap(), "{\"id\":2}")
        assert_eq((operations.output_row)(1).unwrap(), "{\"id\":3}")
      }
    }
    (operations.close)()
    for _ in 0..<1000 {
      if (operations.cleanup_refresh)() {
        break
      }
    }
    @strategy.stop_captured_dag(run)
    for task in 0..<@strategy.graph_task_count(graph) {
      @strategy.close_captured_task_output(run, task)
    }
    @strategy.refresh_captured_retention(run)
    @mock.close_mock_query_issuer(issuer)
  }
}
