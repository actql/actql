///|
#cfg(target="native")
test "owned Effect response and receipt reads reuse only the acknowledged SQLite prefix" {
  for preceding in [0, 8] {
    let name = "owned-effect-evidence-prefix-" + preceding.to_string()
    let database = epoch_test_database(name)
    defer database.close_checked().unwrap()
    let calls : Array[String] = []
    let operations = journal_test_operation_access(database, calls)
    let (_, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
      name,
      original_database=Some(database),
      response_prefix=preceding,
      operations=Some(operations),
    )
    let expected = { ..response_test_value(), status_code: 201, }
    journal
    .record_effect_row_response_with_operations(
      dispatch, expected, 4096, operations,
    )
    .unwrap()
    let scope = @host.client_request_scope_cid(dispatch.request)
    let original = database.read("client_runs", scope).unwrap()
    let witness = database.read("client_effect_custody", scope).unwrap()
    let selected = "read-bounded:client_effect_response_meta:" +
      dispatch.dispatching.cid
    fn historical_reads() -> Int32 {
      calls
      .iter()
      .filter(call => {
        call.has_prefix("read-bounded:client_effect_response_meta:") &&
        call != selected
      })
      .count()
    }
    fn transaction_calls() -> Array[String] {
      calls.filter(call => {
        call == "read begin" ||
        call == "begin" ||
        call == "commit" ||
        call == "rollback"
      })
    }
    calls.clear()
    let response = journal
      .read_original_effect_row_response(dispatch, () => true, 4096, operations)
      .unwrap()
      .unwrap()
    assert_eq(response.body, expected.body)
    assert_true(
      response.protocol is @host.HttpOriginal(use_cid, 201) &&
      use_cid == expected.credential_use_cid,
    )
    assert_eq(historical_reads(), 0)
    assert_eq(transaction_calls(), ["begin", "commit"])
    assert_true(
      calls.any(call => {
        call.has_prefix("read-bounded:client_effect_response_bytes:")
      }),
    )
    assert_false(
      calls.any(call => call.has_prefix("read:client_effect_response_bytes:")),
    )
    calls.clear()
    let mut current_reads = 0
    assert_true(
      journal.read_original_effect_row_response(
        dispatch,
        () => {
          current_reads += 1
          current_reads == 1
        },
        4096,
        operations,
      )
      is Err(AuthorizationDenied),
    )
    assert_eq(current_reads, 2)
    assert_eq(transaction_calls(), ["begin", "rollback"])
    let retained = database.read("client_runs", scope).unwrap()
    assert_eq(retained.body, original.body)
    assert_eq(retained.revision, original.revision)
    let retained_witness = database
      .read("client_effect_custody", scope)
      .unwrap()
    assert_eq(retained_witness.body, witness.body)
    assert_eq(retained_witness.revision, witness.revision)

    let (receipt, terminal) = receipt_test_settle(
      journal, dispatch, preview, locator, key, basis,
    ).unwrap()
    calls.clear()
    let (again, head) = journal
      .read_effect_row_receipt(
        dispatch,
        preview,
        0,
        0,
        locator,
        key,
        basis.canonical_request_cid,
        () => true,
        4096,
        operations,
      )
      .unwrap()
      .unwrap()
    assert_eq(
      @publication.publication_contract_json(again),
      @publication.publication_contract_json(receipt),
    )
    assert_eq(head.cid, terminal.cid)
    assert_eq(transaction_calls(), ["begin", "commit"])
    assert_eq(historical_reads(), 0)
    println(
      "Effect response and receipt reads with \{preceding + 1} saved responses: historical=\{historical_reads()}",
    )

    if preceding > 0 {
      guard journal.lookup(dispatch.request, true) is Ok(Retained(record)) else {
        fail("missing original Run")
      }
      guard record.checkpoint.unwrap().effect_ledger
        .iter()
        .find_first(entry => {
          entry.state is @effect.Dispatching &&
          entry.cid != dispatch.dispatching.cid
        })
        is Some(earlier) else {
        fail("missing historical response")
      }
      let sibling = epoch_test_database(name)
      defer sibling.close_checked().unwrap()
      let meta = sibling
        .read("client_effect_response_meta", earlier.cid)
        .unwrap()
      sibling
      .begin_immediate()
      .unwrap_or_else(() => abort("historical response begin"))
      sibling
      .remove_exact(
        "client_effect_response_meta",
        earlier.cid,
        meta.revision,
        meta.body,
      )
      .unwrap()
      sibling.commit().unwrap_or_else(() => abort("historical response commit"))
      calls.clear()
      assert_true(
        journal.read_original_effect_row_response(
          dispatch,
          () => true,
          4096,
          operations,
        )
        is Err(CustodyLost),
      )
      assert_true(historical_reads() > 0)
    }
  }
}
