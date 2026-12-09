///|
test "a keyed lookup needs the accepted Run and a settled previous page" {
  let retained = decode_client_run_journal_row(
    @utf8.encode(journal_decoding_wire),
  ).unwrap()
  let active = {
    ..retained,
    dispatch_reserved: true,
    physical_start_claimed: true,
    effect_material_originals: Some("{}"),
  }
  let key = client_request_scope_cid(retained.request)
  let mutation : ClientJournalPhysicalMutation = {
    target: { namespace_name: "client_lookup_activation_originals", key, },
    expected_revision: None,
    body: b"test",
  }
  let plan : ClientKeyedRunJournalWrite = {
    request: retained.request,
    definition: retained.definition,
    run: { namespace_name: "client_runs", key, },
    mutation,
    usage: { namespace_name: "client_lookup_activation_originals", key, },
    other_usage: { namespace_name: "client_lookup_page_originals", key, },
    activation: None,
    activation_cid: "test",
    wire: "test",
    batch_index: 1L,
    batch_count: 2L,
  }
  inspect(
    client_keyed_run_journal_current(
      plan,
      client_run_journal_row_body(retained).unwrap(),
    ),
    content="false",
  )
  inspect(
    client_keyed_run_journal_current(
      plan,
      client_run_journal_row_body(active).unwrap(),
    ),
    content="true",
  )
  let earlier = { reserved_bytes: 5L, reserved_objects: 1L, }
  assert_true(client_keyed_run_journal_usage(plan, earlier, 0L, 9L) is None)
  assert_true(client_keyed_run_journal_usage(plan, earlier, 1L, 8L) is None)
  let successor = client_keyed_run_journal_usage(plan, earlier, 1L, 9L).unwrap()
  assert_eq(successor.reserved_bytes, 9L)
  assert_eq(successor.reserved_objects, 2L)
}
