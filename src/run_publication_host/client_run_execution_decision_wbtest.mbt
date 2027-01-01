///|
test "execution decision records use the exact Run guard and authenticate the successor bytes" {
  let parent = worker_key_test_retained()
  let wire =
    #|{"attempt":1,"candidates":[{"registration":"local-compute","state":"selected"}],"logical_step_ids":[],"quantities":[{"basis":"observed_input","kind":"estimate","name":"memory_peak","state":"known","unit":"bytes","value":"9007199254740993"}],"site":"local","strategy_revision":0,"task":3}
  let mut reserved = 0L
  let write = prepare_client_run_execution_decision_write(
    parent,
    wire,
    1024,
    128,
    16,
    fund_record=Some(bytes => {
      reserved = bytes
      true
    }),
  ).unwrap()
  let guard_row = write.guards[0]
  assert_eq(guard_row.namespace_name, "client_runs")
  assert_eq(guard_row.row.revision, parent.row.revision)
  assert_eq(guard_row.row.body, parent.row.body)
  let mutation = write.mutations[0]
  assert_eq(reserved, mutation.body.length().to_int64())
  assert_true(
    prepare_client_run_execution_decision_write(
      parent,
      wire,
      1024,
      128,
      16,
      fund_record=Some(_ => false),
    )
    is Err(CapacityExceeded),
  )
  assert_true(mutation.expected_revision is None)
  assert_eq(mutation.target.namespace_name, "client_run_execution_decisions")
  assert_eq(mutation.target.key, parent.row.key + ":3:1")
  assert_true(write.exact_replacement is None)
  let row = { key: mutation.target.key, revision: 0L, body: mutation.body, }
  assert_true(
    write.matches_successor((table, key, revision, body) => {
      table == mutation.target.namespace_name &&
      key == row.key &&
      revision == row.revision &&
      body == row.body
    }),
  )
  assert_false(write.matches_successor((_, _, _, body) => body != row.body))
  let retained = read_client_run_execution_decision(parent, row, 1024, 128, 16).unwrap()
  assert_eq(@canonical.stringify_value(retained.value, 1024, 128, 16), wire)
  assert_true(
    prepare_client_run_execution_decision_write(
      parent,
      wire,
      row.body.length() - 1,
      128,
      16,
    )
    is Err(CapacityExceeded),
  )
  assert_true(
    prepare_client_run_execution_decision_write(
      parent,
      wire,
      row.body.length(),
      128,
      16,
    )
    is Ok(_),
  )
  assert_true(
    read_client_run_execution_decision(
      parent,
      { ..row, key: parent.row.key + ":3:2", },
      1024,
      128,
      16,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    read_client_run_execution_decision(
      parent,
      { ..row, revision: 1L, },
      1024,
      128,
      16,
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    read_client_run_execution_decision(
      parent,
      {
        ..row,
        body: @utf8.encode(
          @utf8.decode(row.body).replace_all(
            old="9007199254740993",
            new="9007199254740992",
          ),
        ),
      },
      1024,
      128,
      16,
    )
    is Err(InvalidOriginal),
  )
  let foreign = worker_key_test_retained(
    request=worker_key_test_request(caller="foreign"),
  )
  assert_true(
    read_client_run_execution_decision(foreign, row, 1024, 128, 16)
    is Err(ForeignOriginal),
  )
}

///|
test "execution decision records require one original selected candidate" {
  let parent = worker_key_test_retained()
  let wire =
    #|{"attempt":1,"candidates":[{"registration":"local-compute","state":"selected"},{"registration":"duckdb","state":"candidate"}],"logical_step_ids":[],"quantities":[],"site":"local","strategy_revision":0,"task":0}
  assert_true(
    prepare_client_run_execution_decision_write(parent, wire, 1024, 128, 16)
    is Ok(_),
  )
  assert_true(
    prepare_client_run_execution_decision_write(
      parent,
      wire.replace_all(old="selected", new="candidate"),
      1024,
      128,
      16,
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    prepare_client_run_execution_decision_write(
      parent,
      wire.replace_all(old="\"candidate\"", new="\"selected\""),
      1024,
      128,
      16,
    )
    is Err(InvalidOriginal),
  )
}

///|
test "saved attempts share one bounded read and order only their original Run's decisions" {
  let parent = worker_key_test_retained()
  let rows = [2, 10].map(task => {
    let wire =
      $|{"attempt":1,"candidates":[{"registration":"local-compute","state":"selected"}],"logical_step_ids":[],"quantities":[],"site":"local","strategy_revision":0,"task":\{task}}
    let mutation = prepare_client_run_execution_decision_write(
        parent, wire, 1024, 128, 16,
      ).unwrap().mutations[0]
    let row : ClientJournalPhysicalRow = {
      key: mutation.target.key,
      revision: 0L,
      body: mutation.body,
    }
    row
  })
  let prefix = parent.row.key
  let mut loaded = 0
  fn next(
    _table : String,
    after : String,
  ) -> Result[ClientJournalPhysicalHeader?, String] {
    for row in [rows[1], rows[0]] {
      if row.key[:].lexical_compare(after[:]) > 0 {
        return Ok(
          Some({
            key: row.key,
            revision: row.revision,
            body_bytes: row.body.length().to_int64(),
          }),
        )
      }
    }
    Ok(Some({ key: prefix + ";another-run", revision: 0L, body_bytes: 2048L, }))
  }
  fn read(point : ClientJournalPhysicalKey, body_bytes) {
    loaded += 1
    for row in rows {
      if row.key == point.key && row.body.length().to_int64() == body_bytes {
        return Ok(Some(row))
      }
    }
    Err("unexpected body")
  }
  let total = rows[0].body.length() + rows[1].body.length()
  let original = parent.original
  let decisions = read_client_run_execution_attempts(
    original.request,
    original.definition,
    total,
    128,
    16,
    range=RunDecisions,
    next,
    read,
  ).unwrap()
  assert_eq(decisions.map(decision => decision.task), [2, 10])
  assert_eq(loaded, 2)
  loaded = 0
  assert_true(
    read_client_run_execution_attempts(
      original.request,
      original.definition,
      total - 1,
      128,
      16,
      range=RunDecisions,
      next,
      read,
    )
    is Err(InvalidDecision(CapacityExceeded)),
  )
  assert_eq(loaded, 1)
  loaded = 0
  let task = read_client_run_execution_attempts(
    original.request,
    original.definition,
    rows[1].body.length(),
    128,
    16,
    range=TaskDecisions(10),
    next,
    read,
  ).unwrap()
  assert_eq(task.map(decision => decision.task), [10])
  assert_eq(loaded, 1)
}

///|
test "execution attempt step indexing preserves the original order for each task" {
  let prepared = multi_source_prepared(multi_source_program)
  let original = @canonical.from_json(
    @json.parse(
      (
        #|{"logical_map":{"steps":[{"step_id":"join","key":{"stage_ordinal":2,"occurrence":{"kind":"operation","operation_ordinal":0}}},{"step_id":"left-filter","key":{"stage_ordinal":0,"occurrence":{"kind":"operation","operation_ordinal":0}}},{"step_id":"input","key":{"stage_ordinal":2,"occurrence":{"kind":"input","operation_ordinal":0}}},{"step_id":"left-select","key":{"stage_ordinal":0,"occurrence":{"kind":"operation","operation_ordinal":1}}}]}}
      ),
    ),
    200,
    12,
    1000,
    data_keys=true,
  )
  let mut funding = 0
  let steps = client_managed_execution_attempt_steps(
    prepared.graph,
    Some(original),
    (tasks, count) => {
      funding += 1
      tasks == 3 && count == 4
    },
  ).unwrap()
  assert_eq(
    steps.map(entries => entries.map(step => (step.ordinal, step.id))),
    [[(0, "left-filter"), (1, "left-select")], [], [(0, "join")]],
  )
  assert_eq(funding, 1)
}

///|
test "execution attempt refresh rejects cancellation and changed compiler originals" {
  let initial = worker_key_test_retained()
  let record = {
    ..journal_encoding_original(),
    request: initial.original.request,
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
  }
  let before = {
    ..initial.row,
    body: client_run_journal_row_body(
      record,
      run_observation_originals=Some("original observation"),
    ).unwrap(),
  }
  let original = { ..initial, row: before, }
  let current = { ..before, revision: before.revision + 1L, }
  let reserve = _ => Ok(())
  assert_eq(
    refresh_client_run_execution_decision_parent(original, current, reserve).unwrap().row.revision,
    current.revision,
  )
  let cancelled = {
    ..current,
    body: client_run_journal_row_body(
      { ..record, cancellation_head: Some(cancellation_journal_head_fixture), },
      run_observation_originals=Some("original observation"),
    ).unwrap(),
  }
  assert_true(
    refresh_client_run_execution_decision_parent(original, cancelled, reserve)
    is Err(ForeignOriginal),
  )
  let changed = {
    ..current,
    body: client_run_journal_row_body(
      record,
      run_observation_originals=Some("other observation"),
    ).unwrap(),
  }
  assert_true(
    refresh_client_run_execution_decision_parent(original, changed, reserve)
    is Err(ForeignOriginal),
  )
}

///|
test "a restored Query receipt reads only the original Filter and Select decision" {
  let parent = worker_key_test_retained()
  let operations : @strategy.QueryReceiptOperations = { filter: 0, select: 1, }
  let filter_id = "sha256:1111111111111111111111111111111111111111111111111111111111111111"
  let select_id = "sha256:2222222222222222222222222222222222222222222222222222222222222222"
  let later_id = "sha256:3333333333333333333333333333333333333333333333333333333333333333"
  let steps : Array[ClientAttemptOriginalStep] = [
    { ordinal: 0, id: filter_id, },
    { ordinal: 1, id: select_id, },
    { ordinal: 2, id: later_id, },
  ]
  let wire = client_managed_execution_attempt_wire(
    3,
    1,
    QuerySource("installed-row-reader", operations),
    steps[:],
    4096,
    128,
    16,
  ).unwrap()
  let expected =
    $|{"attempt":1,"candidates":[{"registration":"installed-row-reader","state":"selected"}],"logical_step_ids":["\{filter_id}","\{select_id}"],"quantities":[],"site":"local","strategy_revision":0,"task":3}
  assert_eq(wire, expected)
  let action = prepare_client_run_execution_decision_write(
    parent, wire, 4096, 128, 16,
  ).unwrap()
  let row = {
    key: action.mutations[0].target.key,
    body: action.mutations[0].body,
    revision: 0L,
  }
  let resumed_parent = {
    ..parent,
    row: { ..parent.row, revision: parent.row.revision + 7L, },
  }
  let saved = read_client_run_execution_decision(
    resumed_parent, row, 4096, 128, 16,
  ).unwrap()
  assert_eq(saved.attempt, 1)
  assert_eq(saved.task, 3)
  assert_eq(
    client_original_query_receipt_attempt([saved], steps[:], operations),
    Some(1),
  )
  let later_wire = client_managed_execution_attempt_wire(
    3,
    8,
    QuerySource("installed-row-reader", operations),
    steps[:],
    4096,
    128,
    16,
  ).unwrap()
  let later = prepare_client_run_execution_decision_write(
      parent, later_wire, 4096, 128, 16,
    ).unwrap().mutations[0]
  let saved_later = read_client_run_execution_decision(
    resumed_parent,
    { key: later.target.key, body: later.body, revision: 0L, },
    4096,
    128,
    16,
  ).unwrap()
  assert_eq(
    client_original_query_receipt_attempt([saved_later], steps[:], operations),
    Some(8),
  )
  assert_eq(
    client_original_query_receipt_attempt(
      [saved, saved_later],
      steps[:],
      operations,
    ),
    None,
  )
  assert_eq(
    client_original_query_receipt_attempt([], steps[:], operations),
    None,
  )
  assert_eq(
    client_original_query_receipt_attempt([saved_later], steps[:], {
      filter: 0,
      select: 2,
    }),
    None,
  )
  assert_true(
    client_managed_execution_attempt_wire(
      3,
      8,
      RestoredQuerySource(operations),
      steps[:],
      4096,
      128,
      16,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    read_client_run_execution_decision(
      resumed_parent,
      { ..row, key: parent.row.key + ":3:8", },
      4096,
      128,
      16,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    read_client_run_execution_decision(
      worker_key_test_retained(
        request=worker_key_test_request(caller="foreign"),
      ),
      row,
      4096,
      128,
      16,
    )
    is Err(ForeignOriginal),
  )
}
