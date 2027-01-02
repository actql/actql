///|
fn effect_content_workspace() -> @client_local_host.ClientSerializationWorkspaceLimits {
  {
    generation_bytes: 32,
    generation_nodes: 1000,
    generation_depth: 64,
    generation_frames: 100,
    identity_slots: 10000,
    reference_bytes: 16384,
    reference_nodes: 256,
    reference_depth: 32,
    contract_bytes: 100000,
    contract_nodes: 10000,
    contract_depth: 100,
    export_limits: {
      max_rows: 2,
      values: {
        max_nodes: 1000,
        max_text_bytes: 10000,
        max_depth: 64,
        max_work: 100000,
      },
      payload_wire: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
        max_columns: 16,
        max_order_work: 10000,
      },
      logical_wire: {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
        max_columns: 16,
        max_order_work: 10000,
      },
      schema: {
        max_fields: 16,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 64,
      },
      max_batch_bytes: 128,
      max_result_fields: 16,
      max_result_mapping_work: 10000,
      max_result_order_work: 10000,
      max_result_workspace_entries: 1000,
    },
  }
}

///|
test "Content family advances actual generation inside the original Relation chain and retains pending physical cleanup" {
  for preserve in [false, true] {
    let totals : Array[Int64] = []
    let cases = [
      (1, false, 2, 100),
      (7, false, 2, 100),
      (7, true, 2, 100),
      (7, true, 2, 2),
      (7, true, 1, 1),
      (7, true, 0, 1),
    ]
    if preserve {
      cases.push((7, true, 3, 3))
    }
    for (quantum, buffer_output, input_rows, dispatch_rows) in cases {
      let prepared = effect_serialization_prefix_fixture(
        preserve~,
        rows=input_rows,
      )
      let graph = @strategy.checked_effect_computation_graph(
        @publication_host.prepared_client_effect_computation_graph(prepared),
      )
      let occurrences = @publication_host.prepared_client_effect_serialization_occurrences(
        prepared,
      )
      assert_eq(occurrences.length(), 1)
      let (task, serialization_step) = occurrences[0]
      assert_eq(serialization_step, if preserve { 4 } else { 3 })
      let content_edge = effect_content_fixture_edge(graph, task)
      let source_edge = effect_content_fixture_edge(
        graph,
        content_edge.producer,
      )
      let (registry, values, fragment, ordered) = acquired_serialization_contracts()
      let sequences = @client_local_host.prepare_client_effect_local_sequences(
        prepared, registry, values, fragment, ordered,
      ).unwrap()
      let dispatch = dispatch_test_limits()
      let selected : Array[@client_local_host.ClientLocalContentStep] = []
      let physically_stopped = Ref(true)
      let physical_clean = Ref(true)
      let cancelled = Ref(false)
      let closes = Ref(0)
      let enter_attempt : Ref[() -> Bool] = Ref(fn() { false })
      let manifests = @publication_host.admit_client_compilation_manifests(
        @environment.compiler_grammar_manifest_wire(),
        @environment.compiler_barrier_contract_manifest_wire(),
        100000,
        10000,
        100,
      ).unwrap()
      let policy = @publication_host.admit_source_free_result_policy_body(
        "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563",
        "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
        10000, 1000, 20,
      ).unwrap()
      let compilation = @publication_host.issue_prepared_client_effect_compilation(
        prepared,
        manifests,
        @publication_host.client_standard_values_sequence_limits(),
        1000,
        10000,
        1000000,
        100000,
        100,
        source_free_policy=Some(policy),
      ).unwrap()
      let authority_scope = native_publication_cid(
        "effect-content-family-authority",
      )
      let intent = native_publication_cid("effect-content-family-intent")
      let execution_context = native_publication_cid(
        "effect-content-family-context",
      )
      let host_policy = native_publication_cid("effect-content-family-policy")
      let request_id = "effect-content-family"
      let expires = "2027-01-01T00:00:00.000Z"
      let allowed = @publication_host.issue_client_effect_allowed_run(
        compilation, execution_context, host_policy, expires,
      ).unwrap()
      let definition = @publication_host.issue_client_effect_run_definition(
        allowed, request_id, "original", "2026-10-26T00:00:00.000Z", expires,
      ).unwrap()
      let compiled = @publication_host.client_effect_allowed_serialization_run(
        allowed,
      ).unwrap()
      let component = @publication_host.client_compiled_run_serialization(
        compiled,
      ).unwrap()
      let content = @client_local_host.prepare_installed_effect_content(
        prepared,
        compiled,
        compilation,
        definition,
        component,
        registry,
        values,
        fragment,
        ordered,
        dispatch.local_execution,
        dispatch.guards,
        effect_content_workspace(),
        {
          cancel: () => {
            cancelled.val = true
            true
          },
          stopped: () => physically_stopped.val,
          cleanup: () => {
            closes.val += 1
            Ok(physical_clean.val)
          },
        },
        active => {
          // The fixture owns the declared capacity lifecycle at this actual
          // original Content handoff, not at capability preparation.
          if !(enter_attempt.val)() {
            return false
          }
          selected.push(active)
          true
        },
        buffer_output~,
      ).unwrap()
      assert_true(
        @local_connector.local_bounded_relation_provider(
          dispatch.local_execution,
          dispatch.guards,
          sequences[task],
        )
        is None,
      )
      let provider = @local_connector.local_bounded_relation_provider(
        dispatch.local_execution,
        dispatch.guards,
        sequences[task],
        family=[@client_local_host.installed_effect_content_provider(content)],
      ).unwrap()
      let capacity = @local_connector.managed_provider_capacity(
        provider,
        sequences[task],
      ).unwrap()
      let retained = @execution.execution_capacity_retained_bytes(capacity)
      let executing = @execution.execution_capacity_execution_bytes(capacity)
      let prepare_plan = (
        owner : @publication_host.PreparedClientEffectComputation,
        selection : @client_local_host.ClientInstalledEffectContentPreparation?,
      ) => {
        let request = @publication_host.prepare_client_effect_request_identity(
          owner, authority_scope, request_id, intent,
        ).unwrap()
        let demand = @client_local_host.prepare_installed_effect_operation_demand(
          owner,
          1,
          "save",
          [
            @client_local_host.prepare_installed_effect_operation_extent(
              "content-family-fixture",
              @execution.execution_capacity(1L, 1L).unwrap(),
              0L,
              false,
            ).unwrap(),
          ],
          [],
        ).unwrap()
        @client_local_host.prepare_installed_effect_managed_source_plan(
          owner,
          request,
          [],
          "",
          "",
          [],
          [],
          registry,
          values,
          fragment,
          ordered,
          [demand],
          provider_factory=_ => [],
          content=selection,
        )
      }
      let plan = prepare_plan(prepared, Some(content)).unwrap()
      let inventory = @client_local_host.prepared_installed_effect_managed_requirements(
        plan,
      )
      let planned_tasks = @strategy.graph_task_count(graph).to_int64()
      assert_eq(inventory[1], planned_tasks)
      assert_eq(inventory[2], planned_tasks)
      assert_true(inventory[4] > retained)
      assert_true(inventory[5] >= executing)
      assert_true(prepare_plan(prepared, None) is Err(Unsupported))
      let foreign = effect_serialization_prefix_fixture(preserve~)
      assert_true(
        prepare_plan(foreign, Some(content)) is Err(ForeignOriginal),
        msg="equal serialized Programs do not share their checked owner",
      )
      assert_eq(
        selected.length(),
        0,
        msg="capacity preparation must not enter Compute or allocate a Store",
      )
      let short = @resources.create_ledger({
        planning_work: 0,
        attempts: 1,
        holdings: 0,
        transfer_bytes: 0L,
        retained_bytes: retained,
        execution_bytes: executing - 1L,
      }).unwrap()
      assert_true(
        @resources.reserve_attempt(short, 0L, retained, executing)
        is Err(ExecutionLimit),
      )
      assert_eq(selected.length(), 0)
      let ledger = @resources.create_ledger({
        planning_work: 0,
        attempts: 1,
        holdings: 0,
        transfer_bytes: 0L,
        retained_bytes: retained,
        execution_bytes: inventory[5],
      }).unwrap()
      let reservation = @resources.reserve_attempt(
        ledger, 0L, retained, executing,
      ).unwrap()
      let source = effect_content_fixture_start_relation(
        sequences[source_edge.producer],
        [],
      )
      let original = effect_prefix_complete(source, quantum)
      let source_read = effect_content_fixture_read(
        graph, source_edge, original,
      )
      let relation = effect_content_fixture_start_relation(
        sequences[content_edge.producer],
        [source_read],
      )
      let before_content = effect_prefix_complete(relation, quantum)
      let read = effect_content_fixture_read(
        graph, content_edge, before_content,
      )
      let barrier = @publication_host.prepare_client_effect_serialization(
        prepared,
        task,
        serialization_step,
        max_work=10000,
      ).unwrap()
      assert_true(
        @execution.producer_read_matches_operation_input(
          read,
          @lower.serialization_owner(barrier),
          serialization_step,
          0,
        ),
      )
      assert_false(
        @execution.producer_read_matches_operation_input(
          source_read,
          @lower.serialization_owner(barrier),
          serialization_step,
          0,
        ),
        msg="the Stage input cannot substitute for the exact internal pre-SERIALIZE edge",
      )
      // Reserving capacity alone does not consume an attempt. Install the
      // fixture-owned debit only for the original provider's actual handoff.
      assert_eq(@resources.ledger_usage(ledger).attempts, 0)
      assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 1)
      enter_attempt.val = fn() {
        let usage = @resources.ledger_usage(ledger)
        if usage.attempts != 0 || usage.reserved_attempts != 1 {
          return false
        }
        @resources.consume_reserved_attempt(ledger, reservation) is Ok(_)
      }
      // This direct family fixture lends the same attempt reservation as the
      // installed Logical Task start. Retained bounds and the one-short entry
      // check above stay fixed while measured writer work grows on that owner.
      let funded_execution = Ref(executing)
      let funded = @execution.bind_generated_workspace_growth(
        sequences[task],
        dispatch.local_execution,
        inventory[5],
        extra => {
          guard @execution.checked_preparation_add_product(executing, extra, 1L)
            is Some(required) else {
            return Err(@execution.WorkspaceUnavailable)
          }
          match
            @resources.grow_execution_reservation_capacity(
              ledger, reservation, retained, required,
            ) {
            Ok(_) => {
              funded_execution.val = required
              Ok(())
            }
            Err(ExecutionLimit | RetentionLimit) =>
              Err(@execution.WorkspaceBudgetUnavailable)
            Err(_) => Err(@execution.WorkspaceUnavailable)
          }
        },
      ).unwrap()
      assert_eq(selected.length(), 0)
      let active = @local_connector.start_managed_provider_with_execution(
        provider,
        funded,
        [read],
        dispatch_rows,
        10000,
        dispatch.local_execution,
      ).unwrap()
      // With the predecessor already complete, start hands off the checked
      // Content task immediately. The prior quote and reserve spent no attempt.
      assert_eq(selected.length(), 1)
      assert_eq(@resources.ledger_usage(ledger).attempts, 1)
      assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 0)
      if input_rows > 2 {
        let mut refused = false
        for _ in 0..<10000 {
          match @local_connector.advance_managed_provider(active, quantum) {
            Ok(Continue(..)) => ()
            Ok(Failed(@connector.SerializationRowLimit, ..))
            | Err(@connector.SerializationRowLimit) => {
              refused = true
              break
            }
            _ => fail("Over-capacity input cannot reach Content sealing")
          }
        }
        assert_true(refused)
        @local_connector.cancel_managed_provider(active) |> ignore
        let mut cleaned = false
        for _ in 0..<1000 {
          if !@local_connector.managed_provider_stopped(active) {
            @local_connector.advance_managed_provider(active, quantum) |> ignore
            continue
          }
          if @local_connector.cleanup_managed_provider(active).unwrap() {
            cleaned = true
            break
          }
        }
        assert_true(@local_connector.managed_provider_stopped(active))
        assert_true(cleaned)
        assert_true(
          selected.all(step => {
            @client_local_host.client_local_content_byte_completion(step)
            is None
          }),
        )
        @resources.settle_reservation(ledger, reservation).unwrap() |> ignore
        assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
        assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
        assert_true(
          @local_connector.cleanup_managed_provider(relation).unwrap(),
        )
        assert_true(@local_connector.cleanup_managed_provider(source).unwrap())
        continue
      }
      let bytes = StringBuilder()
      let mut sealing = false
      for _ in 0..<10000 {
        match
          @local_connector.advance_managed_provider(active, quantum).unwrap() {
          Continue(..) => ()
          Settling(0, ..) => {
            assert_false(buffer_output)
            assert_eq(selected.length(), 1)
            let step = selected[0]
            let (revision, piece) = @client_local_host.client_local_content_pending_piece(
              step,
            ).unwrap()
            bytes.write_string(piece)
            let piece_capacity = @resources.reservation_capacity_amounts(
              ledger, reservation,
            ).unwrap()
            assert_eq(piece_capacity, (retained, funded_execution.val))
            assert_false(
              @client_local_host.acknowledge_client_local_content_piece(
                step,
                revision - 1,
              ),
            )
            assert_true(
              @client_local_host.acknowledge_client_local_content_piece(
                step, revision,
              ),
            )
            assert_false(
              @client_local_host.acknowledge_client_local_content_piece(
                step, revision,
              ),
            )
            assert_eq(
              @resources.reservation_capacity_amounts(ledger, reservation).unwrap(),
              piece_capacity,
            )
          }
          Settling(1, ..) => {
            sealing = true
            break
          }
          _ =>
            fail(
              "Content must not complete its original task without physical custody and issuance",
            )
        }
      }
      assert_true(sealing)
      assert_eq(selected.length(), 1)
      assert_eq(@resources.ledger_usage(ledger).attempts, 1)
      assert_eq(@resources.ledger_usage(ledger).reserved_attempts, 0)
      let expected = if input_rows == 0 {
        ""
      } else if input_rows == 1 {
        "{\"value\":1}\n"
      } else if preserve {
        "{\"value\":2}\n{\"value\":1}\n"
      } else {
        "{\"value\":1}\n{\"value\":2}\n"
      }
      let step = selected[0]
      let completed = @client_local_host.client_local_content_byte_completion(
        step,
      ).unwrap()
      assert_eq(completed.size_bytes, 12 * input_rows)
      assert_eq(completed.row_count, input_rows)
      assert_eq(completed.name, "out.jsonl")
      assert_eq(completed.media_type, "application/x-ndjson")
      assert_eq(
        completed.content_cid,
        "sha256:" + @sha.hex(@utf8.encode(expected)),
      )
      let (_, receipt, encoder) = @client_local_host.client_local_content_generation_input(
        step,
      ).unwrap()
      let backing = @client_local_host.client_local_content_generated_backing(
        step,
      )
      if buffer_output {
        let candidate = @publication.prepare_generated_content_reference(
          encoder,
          {
            content_store_id: "fixture",
            content_store_cid: "sha256:" + "1".repeat(64),
            workspace_scope_cid: "sha256:" + "2".repeat(64),
            storage_scope: "workspace",
            retention_class: "fixture",
            expires_at: None,
            availability_evidence_cid: "sha256:" + "3".repeat(64),
            effective_data_policy_cid: "sha256:" + "4".repeat(64),
            data_classification: "unknown",
            issuer_contract_cid: "sha256:" + "5".repeat(64),
            capture_authority_cid: "sha256:" + "2".repeat(64),
          },
          {
            max_bytes: 16384,
            max_nodes: 256,
            max_depth: 32,
            max_text_units: 16384,
          },
        ).unwrap()
        assert_true(
          @client_local_host.client_local_content_pending_piece(step) is None,
        )
        assert_eq(
          backing
          .unwrap()
          .with_generated_bytes(candidate, (bytes, count) => {
            bytes[:count] == @utf8.encode(expected)[:]
          }),
          Some(true),
        )
      } else {
        assert_true(backing is None)
        assert_eq(bytes.to_string(), expected)
      }
      assert_eq(
        @execution.completed_relation_export_measurement(receipt).row_count,
        input_rows,
      )
      assert_true(
        @client_local_host.client_local_content_step_generation(step) is None,
      )
      assert_true(@execution.producer_read_available(read))
      totals.push(
        @local_connector.managed_provider_cumulative_work(active).unwrap(),
      )
      assert_true(totals.last().unwrap() > 0L)
      assert_false(@local_connector.cleanup_managed_provider(active).unwrap())
      if input_rows > 0 {
        assert_true(funded_execution.val > executing)
      }
      assert_eq(
        @resources.ledger_usage(ledger).reserved_execution_bytes,
        funded_execution.val,
      )
      assert_eq(
        @resources.reservation_capacity_amounts(ledger, reservation).unwrap(),
        (retained, funded_execution.val),
      )
      if !preserve && quantum == 1 && input_rows == 2 {
        // Use the actual Content writer's measured growth on its original
        // attempt. A byte short preserves the startup reservation.
        for limit in [funded_execution.val - 1L, funded_execution.val] {
          let exact = @resources.create_ledger({
            planning_work: 0,
            attempts: 1,
            holdings: 0,
            transfer_bytes: 0L,
            retained_bytes: retained,
            execution_bytes: limit,
          }).unwrap()
          let reservation = @resources.reserve_attempt(
            exact, 0L, retained, executing,
          ).unwrap()
          @resources.consume_reserved_attempt(exact, reservation).unwrap()
          let growth = @resources.grow_execution_reservation_capacity(
            exact,
            reservation,
            retained,
            funded_execution.val,
          )
          let before_return = @resources.ledger_usage(exact)
          if limit < funded_execution.val {
            assert_true(growth is Err(ExecutionLimit))
            assert_eq(before_return.reserved_execution_bytes, executing)
          } else {
            growth.unwrap()
            assert_eq(before_return.reserved_execution_bytes, limit)
            @resources.grow_execution_reservation_capacity(
              exact,
              reservation,
              retained,
              funded_execution.val,
            ).unwrap()
            assert_eq(@resources.ledger_usage(exact), before_return)
          }
          assert_eq(before_return.attempts, 1)
          assert_eq(before_return.live_reservations, 1)
          assert_eq(before_return.reserved_retention_bytes, retained)
          @resources.settle_reservation(exact, reservation).unwrap() |> ignore
          let returned = @resources.ledger_usage(exact)
          assert_eq(returned.live_reservations, 0)
          assert_eq(returned.reserved_retention_bytes, 0L)
          assert_eq(returned.reserved_execution_bytes, 0L)
        }
      }
      physically_stopped.val = false
      physical_clean.val = false
      assert_true(@local_connector.cancel_managed_provider(active))
      assert_true(cancelled.val)
      assert_true(
        @local_connector.advance_managed_provider(active, quantum).unwrap()
        is Waiting(..),
      )
      assert_false(@local_connector.cleanup_managed_provider(active).unwrap())
      assert_eq(closes.val, 0)
      assert_true(
        @client_local_host.client_local_content_generation_input(step) is None,
      )
      assert_true(
        @client_local_host.client_local_content_generated_backing(step) is None,
      )
      physically_stopped.val = true
      let mut stopped = false
      for _ in 0..<10000 {
        match
          @local_connector.advance_managed_provider(active, quantum).unwrap() {
          Stopped(..) => {
            stopped = true
            break
          }
          Continue(..) | Waiting(..) => ()
          _ => fail("Cancelled Content chain must not compute or publish again")
        }
      }
      assert_true(stopped)
      // The conservative chain first retires its original key guards. Each
      // one-column/two-row guard needs at most two map selections, two tuple
      // atoms, two tuple releases, one column, one partial tuple and its final
      // acknowledgement. Bound both guard sides for every entered prefix step.
      let guard_cleanup_polls = 2 *
        (serialization_step + 1) *
        (2 * 3 + 1 + 1 + 1)
      let cleanup_usage = @resources.ledger_usage(ledger)
      let cleanup_work = @local_connector.managed_provider_cumulative_work(
        active,
      ).unwrap()
      for _ in 0..<guard_cleanup_polls {
        assert_false(@local_connector.cleanup_managed_provider(active).unwrap())
        assert_eq(@resources.ledger_usage(ledger), cleanup_usage)
        assert_true(@execution.producer_read_available(read))
        assert_true(
          @client_local_host.client_local_content_generation_input(step) is None,
        )
        assert_eq(
          @local_connector.managed_provider_cumulative_work(active).unwrap(),
          cleanup_work,
        )
        if closes.val > 0 {
          break
        }
      }
      assert_eq(closes.val, 1)
      // Physical cleanup does not settle the fixture-owned attempt. Its
      // funded high-water mark stays on the same token until the owner settles.
      assert_eq(
        @resources.ledger_usage(ledger).reserved_execution_bytes,
        funded_execution.val,
      )
      assert_eq(
        @resources.reservation_capacity_amounts(ledger, reservation).unwrap(),
        (retained, funded_execution.val),
      )
      physical_clean.val = true
      assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
      assert_true(@local_connector.cleanup_managed_provider(active).unwrap())
      assert_eq(closes.val, 2)
      assert_eq(
        @resources.reservation_capacity_amounts(ledger, reservation).unwrap(),
        (retained, funded_execution.val),
      )
      @resources.settle_reservation(ledger, reservation).unwrap() |> ignore
      assert_eq(
        @resources.reservation_capacity_amounts(ledger, reservation).unwrap(),
        (0L, 0L),
      )
      assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).attempts, 1)
      assert_true(@execution.producer_read_available(read))
      assert_true(@local_connector.cleanup_managed_provider(relation).unwrap())
      assert_true(@local_connector.cleanup_managed_provider(source).unwrap())
    }
    assert_eq(totals[0], totals[1])
    assert_eq(totals[0], totals[2])
  }
}
