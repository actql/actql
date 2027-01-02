///|
/// Both copies refer to the same declared resource. Only the original stage
/// chooses which input owns a Query and which must supply a Whole port.
#cfg(target="js")
fn one_filtered_input(document : String, query : Int32) -> String {
  let filter =
    #|{"filter":"id > 0"},
  let parts = document.split(filter).to_array()
  guard parts.length() == 3 else { abort("expected two filtered inputs") }
  parts[0].to_owned() +
  (if query == 0 { filter } else { "" }) +
  parts[1].to_owned() +
  (if query == 1 { filter } else { "" }) +
  parts[2].to_owned()
}

///|
// Locate the boundary using the original selector, without duplicating its
// graph, route or inventory accounting in this fixture.
#cfg(target="js")
fn check_direct_occurrence_work(owner : ClientLocalSequenceOwner) -> Unit raise {
  let select = work => {
    match owner {
      Pure(prepared) =>
        @publication_host.select_client_direct_acquisition_occurrences(
          prepared, work,
        )
      Effect(prepared) =>
        @publication_host.select_client_effect_direct_acquisition_occurrences(
          prepared, work,
        )
    }
  }
  let mut low = 0
  let mut high = 1000000
  while high - low > 1 {
    let mid = (low + high) / 2
    match select(mid) {
      Ok(_) => high = mid
      Err(WorkLimit) => low = mid
      Err(_) => fail("expected a supported original selection")
    }
  }
  assert_true(select(low) is Err(WorkLimit))
  assert_true(
    installed_direct_occurrences_owned(owner, max_work=low)
    is Err(InsufficientCapacity),
  )
  let exact = installed_direct_occurrences_owned(owner, max_work=high).unwrap()
  assert_true(installed_direct_occurrences_match_owner(exact, owner))
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(exact),
    2,
  )
}

///|
#cfg(target="js")
test "Direct mixed inputs keep the original occurrence through Query funding in either order" {
  for query in 0..<2 {
    let text = one_filtered_input(installed_query_tasks_document, query)
    let (parent, input, prepared, request) = request_whole_source_fixture(text~)
    check_direct_occurrence_work(Pure(prepared))
    guard reserve_request_file_source_inputs(parent, input, request)
      is Ok(({ direct, .. }, reads)) &&
      reads.get(1 - query) is Some(@sourceviews.WholeInputRoute(original)) &&
      reads.get(query) is Some(@sourceviews.QueryRoute(_)) else {
      fail("expected the selected Whole and Query in their original positions")
    }
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_count(direct),
      2,
    )
    assert_true(
      @publication_host.client_source_acquisition_matches_program(
        prepared,
        1 - query,
        0,
        original,
      ),
    )
    assert_eq(
      @publication_host.client_direct_acquisition_binding_at(direct, query),
      Some(@publication_host.CaptureTask(query)),
    )
    assert_true(
      request_query_acquisition_constructor_capacity(
        prepared,
        direct,
        reads[:],
        original_row_query_contract_fixture,
        original_row_evidence_contract_fixture,
      )
      is Some(_),
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "Effect mixed Read owners retain the supplied port and packed Query on the same ledger" {
  for query in 0..<2 {
    let plan = effect_operation_source_plan_fixture(
      additional_source=true,
      installed_rows=true,
      document_for=Some(document => one_filtered_input(document, query)),
    )
    check_direct_occurrence_work(Effect(plan.prepared))
    assert_eq(plan.captures.length(), 1)
    assert_eq(plan.whole_sources.length(), 2)
    assert_true(plan.graph.is_capture_task(query))
    assert_false(plan.graph.is_capture_task(1 - query))
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let reads = []
    for index in 0..<2 {
      let declaration = if index == query {
        plan.declarations[0]
      } else {
        plan.whole_sources[index].unwrap().0
      }
      let coordinates = (index, 0, index)
      assert_true(
        begin_installed_effect_original_source_read(
          owner,
          plan.prepared,
          plan.request,
          declaration,
          index,
          (1 - index, 0, 1 - index),
        )
        is Ok(SourceOccurrenceMismatch),
      )
      match
        begin_installed_effect_original_source_read(
          owner,
          plan.prepared,
          plan.request,
          declaration,
          index,
          coordinates,
        ) {
        Ok(OriginalQueryRead(read, requirement, _, _)) if index == query => {
          assert_true(physical_equal(requirement, plan.captures[0].requirement))
          reads.push(read)
        }
        Ok(OriginalWholeRead(read, original, _, _)) if index != query => {
          assert_true(
            physical_equal(
              original,
              plan.whole_sources[index].unwrap().1.original,
            ),
          )
          reads.push(read)
        }
        _ => fail("wrong Read owner")
      }
    }
    for occurrence in 0..<plan.whole_sources.length() {
      let source_ledger = installed_effect_received_source_ledger(
        owner,
        plan.prepared,
        plan.request,
        occurrence,
      ).unwrap()
      assert_true(physical_equal(source_ledger, ledger))
    }
    for read in reads {
      retire_installed_source_read(read).unwrap()
    }
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "Effect registered query capture borrows only its own checked task alongside a Whole row port" {
  let loader = publication_test_loader(publication_test_url())
  for slot in 0..<2 {
    let row = 1 - slot
    let base = effect_operation_source_plan_fixture(
      additional_source=true,
      installed_rows=true,
      document_for=Some(document => one_filtered_input(document, slot)),
    )
    let registered = prepare_installed_effect_registered_query_source_input(
      registered_query_source_fixture(
        @planning.query_requirement_source(base.captures[0].requirement).0,
        capture_parent_contract(loader, "actql-query-acquisition.json"),
        capture_parent_contract(loader, "actql-query-process-evidence.json"),
      ),
    ).unwrap()
    let declaration = base.whole_sources[row].unwrap().0
    let file = prepare_installed_effect_row_source_input(
      declaration,
      NoRowCapacity,
      input_limits=Some(installed_row_input_policy(3, 2048, 1000, 20, 3)),
    ).unwrap()
    let inputs = if slot == 0 { [registered, file] } else { [file, registered] }
    let plan = effect_native_source_plan_fixture(base, inputs=Some(inputs)).unwrap()
    assert_eq(plan.captures.length(), 1)
    let (input, initial, ledger, parent) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let run = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      parent,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (requirement, capacity) = installed_effect_managed_registered_query_capture(
      run,
      plan.prepared,
      plan.request,
      slot,
    ).unwrap()
    assert_true(physical_equal(capacity, plan.captures[0]))
    assert_true(physical_equal(requirement, capacity.requirement))
    assert_true(
      installed_effect_managed_registered_query_capture(
        run,
        plan.prepared,
        plan.request,
        row,
      )
      is Err(ForeignOriginal),
    )
    let coordinates = installed_effect_managed_source_occurrence(
      run,
      plan.prepared,
      plan.request,
      row,
    ).unwrap()
    guard begin_installed_effect_original_source_read(
        run,
        plan.prepared,
        plan.request,
        declaration,
        row,
        coordinates,
      )
      is Ok(OriginalWholeRead(read, _, _, _)) else {
      fail("expected Whole owner")
    }
    assert_true(
      physical_equal(
        installed_effect_source_acquisition_ledger(
          run,
          plan.prepared,
          plan.request,
        ).unwrap(),
        ledger,
      ),
    )
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "restored mixed Effect inputs return their own holdings in either physical order" {
  for query in 0..<2 {
    let whole = 1 - query
    let plan = effect_operation_source_plan_fixture(
      additional_source=true,
      installed_rows=true,
      document_for=Some(document => one_filtered_input(document, query)),
    )
    let open = () => {
      let (input, initial, ledger, capacity) = effect_parent_test_preparation(
        plan,
        prepared_installed_effect_managed_requirements(plan),
      )
      let owner = begin_preparation_owned_installed_effect_managed_run(
        initial,
        input,
        capacity,
        plan.prepared,
        plan.request,
        plan,
      ).unwrap()
      (owner, ledger)
    }
    let (owner, ledger) = open()
    let inputs = []
    for index in 0..<2 {
      let declaration = if index == query {
        plan.declarations[0]
      } else {
        plan.whole_sources[index].unwrap().0
      }
      let coordinates = installed_effect_managed_source_occurrence(
        owner,
        plan.prepared,
        plan.request,
        index,
      ).unwrap()
      let selected = begin_installed_effect_original_source_read(
        owner,
        plan.prepared,
        plan.request,
        declaration,
        index,
        coordinates,
      ).unwrap()
      let read = installed_original_source_read(selected).unwrap()
      let rows = match selected {
        OriginalQueryRead(_, _, acquisition, _) if index == query =>
          start_component_query_rows(
            read,
            acquisition,
            "query",
            _ => true,
            1024L,
            2048L,
          ).unwrap()
        OriginalWholeRead(_) if index == whole =>
          start_installed_original_source_rows(
            selected,
            ledger,
            "whole",
            _ => true,
            1024L,
            2048L,
            response_capacity=false,
          ).unwrap()
        _ => fail("expected original input at its selected position")
      }
      @row_source_host.begin_row_run_with_page_limits(
        rows,
        { max_bytes: 128, max_nodes: 1000, max_depth: 20, max_rows: 3, },
        3,
      ).unwrap()
      let body = @utf8.encode("[{\"id\":3}]")
      let charge = @row_source_host.charge_row_run_page(rows, body).unwrap()
      assert_eq(
        @row_source_host.accept_charged_row_run_page(rows, charge, body).unwrap(),
        1,
      )
      @row_source_host.finish_row_run(rows).unwrap()
      @row_source_host.begin_row_capture(rows).unwrap()
      for _ in 0..<10000 {
        if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
          break
        }
      }
      let capture = capture_installed_original_source_rows(selected, rows).unwrap()
      inputs.push((read, @row_source_host.row_capture_source(capture).unwrap()))
    }
    guard prepared_installed_effect_saved_source_receiver(plan, query)
      is Ok(RestoredQuery(requirement, capacity)) &&
      prepared_installed_effect_saved_source_receiver(plan, whole)
      is Ok(RestoredWhole(selected)) else {
      fail("expected the original receiver at each Effect source slot")
    }
    assert_true(physical_equal(requirement, plan.captures[0].requirement))
    assert_true(physical_equal(capacity, plan.captures[0]))
    assert_true(physical_equal(selected, plan.whole_sources[whole].unwrap().1))
    assert_true(
      prepared_installed_effect_saved_source_receiver(plan, 2)
      is Err(ForeignOriginal),
    )
    let saved = export_client_source_capture(
      inputs[query].1,
      capacity.requirement,
      "query",
    ).unwrap()
    let (identity, schema, cid, rows) = export_client_whole_source_capture(
      inputs[whole].1,
      selected,
      "whole",
    ).unwrap()
    for input in inputs {
      retire_installed_source_read(input.0).unwrap()
    }
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    let (refused_owner, refused_ledger) = open()
    let before_restore = @resources.ledger_usage(refused_ledger)
    let assert_returned = (local_attempts : Int32) => {
      let after = @resources.ledger_usage(refused_ledger)
      // A valid descriptor may use a local readmission attempt. A physical
      // Source read would acquire a managed read slot and a transport debit.
      assert_true(refused_owner.reads.all(read => read is None))
      assert_eq(
        { ..after, peak_retention_bytes: before_restore.peak_retention_bytes, },
        {
          ..before_restore,
          attempts: before_restore.attempts + local_attempts,
        },
      )
    }
    let refused = (descriptor, current) => {
      restore_accounted_client_source_capture(
        requirement,
        saved.requirement_cid,
        "query",
        saved.binding,
        descriptor,
        saved.rows,
        refused_ledger,
        capacity,
        current,
      )
    }
    let read_current = Ref(0)
    let current = () => {
      read_current.val += 1
      false
    }
    assert_true(refused("{}", current) is Err(InvalidDescriptor))
    assert_eq(read_current.val, 0)
    assert_returned(0)
    assert_true(
      refused(saved.descriptor_wire, current) is Err(CustodyUnavailable),
    )
    assert_eq(read_current.val, 1)
    assert_returned(1)
    read_current.val = 0
    assert_true(
      restore_accounted_client_whole_source_capture(
        selected, "whole", "whole", identity, schema, cid, rows, refused_ledger,
        current,
      )
      is Err(CustodyUnavailable),
    )
    assert_eq(read_current.val, 1)
    // Whole restores refuse before creating a receiving reservation.
    assert_returned(1)
    retire_installed_managed_run(refused_owner).unwrap()
    assert_eq(@resources.ledger_usage(refused_ledger).live_reservations, 0)
    let (receiver, ledger) = open()
    let task = restore_accounted_client_source_capture(
      capacity.requirement,
      saved.requirement_cid,
      "query",
      saved.binding,
      saved.descriptor_wire,
      saved.rows,
      ledger,
      capacity,
      () => true,
    ).unwrap()
    let port = restore_accounted_client_whole_source_capture(
      selected,
      "whole",
      "whole",
      identity,
      schema,
      cid,
      rows,
      ledger,
      () => true,
    ).unwrap()
    let ordered = if query == 0 { [task, port] } else { [port, task] }
    let (_, captured, _) = open_installed_effect_managed_host(
        receiver,
        effect_parent_bound_run(plan.prepared),
        ordered.map(value => {
          accounted_client_source_capture_source(value).unwrap()
        }),
      )
      .unwrap()
      .unwrap()
    let dag = @strategy.captured_effect_run_dag(captured)
    assert_true(accounted_client_source_capture_input(task) is None)
    retain_accounted_client_source_capture_task(task, dag, query).unwrap()
    retain_accounted_client_source_capture_input(port, dag, whole).unwrap()
    let before = @resources.ledger_usage(ledger)
    let borrowed = ordered.map(value => {
      accounted_client_source_capture_input(value).unwrap()
    })
    for index, input in borrowed {
      assert_true(
        @row_source_host.row_captured_input_source(input) is Some(source) &&
        accounted_client_source_capture_source(ordered[index]) is Some(actual) &&
        physical_equal(source, actual),
      )
    }
    assert_true(
      @row_source_host.row_captured_input_source_original(borrowed[whole])
      is Some(_),
    )
    assert_true(
      @row_source_host.row_captured_input_source_original(borrowed[query])
      is None,
    )
    assert_true(
      @row_source_host.row_captured_query_matches(
        borrowed[query],
        ledger,
        query,
        capacity.requirement,
      ),
    )
    assert_false(
      @row_source_host.row_captured_query_matches(
        borrowed[query],
        ledger,
        whole,
        capacity.requirement,
      ),
    )
    assert_eq(
      @resources.ledger_usage(ledger).live_reservations,
      before.live_reservations,
    )
    assert_true(retire_installed_effect_captured_consumers(receiver).unwrap())
    assert_true(@strategy.captured_task_retirement_pending(dag))
    assert_true(
      close_accounted_client_source_capture(
        ordered[1],
        quantum=whole_file_current_work(),
      ),
    )
    assert_true(accounted_client_source_capture_cleanup_pending(ordered[0]))
    assert_false(accounted_client_source_capture_cleanup_pending(ordered[1]))
    assert_true(
      close_accounted_client_source_capture(
        ordered[0],
        quantum=whole_file_current_work(),
      ),
    )
    assert_true(
      borrowed.all(input => {
        @row_source_host.row_captured_input_source(input) is None
      }),
    )
    assert_true(accounted_client_source_capture_input(task) is None)
    assert_false(@strategy.captured_task_retirement_pending(dag))
    retire_installed_managed_run(receiver).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}
