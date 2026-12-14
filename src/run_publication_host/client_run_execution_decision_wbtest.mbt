///|
test "execution decision records use the exact Run guard and authenticate the successor bytes" {
  let parent = worker_key_test_retained()
  let wire =
    #|{"attempt":1,"candidates":[{"registration":"local-compute","state":"selected"}],"logical_step_ids":[],"quantities":[{"basis":"observed_input","kind":"estimate","name":"memory_peak","state":"known","unit":"bytes","value":"9007199254740993"}],"site":"local","strategy_revision":0,"task":3}
  let write = prepare_client_run_execution_decision_write(
    parent, wire, 1024, 128, 16,
  ).unwrap()
  let guard_row = write.guards[0]
  assert_eq(guard_row.namespace_name, "client_runs")
  assert_eq(guard_row.row.revision, parent.row.revision)
  assert_eq(guard_row.row.body, parent.row.body)
  let mutation = write.mutations[0]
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
