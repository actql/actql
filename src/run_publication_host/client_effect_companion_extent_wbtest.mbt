///|
test "registered Effect preflight counts possible successors for every row" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let claims = Array::makei(201, index => {
    checkpoint_journal_dispatch_claim(request, checkpoint, index, "f")
  })
  let selection = claims.map(claim => {
    (claim.key.cid, claim.basis.canonical_request_cid)
  })
  assert_eq(
    client_registered_effect_projected_ledger_entries(
      [],
      selection[:200].iter(),
    ).unwrap(),
    800,
  )
  assert_true(
    client_registered_effect_projected_ledger_entries([], selection.iter())
    is Err(EffectDispatchCapacity),
  )
  let limits = client_effect_ledger_wire_limits()
  let prepared = @effect.issue_prepared_effect_ledger_entry(
    claims[0].basis,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let dispatching = issue_effect_dispatch_successor(prepared).unwrap()
  let unknown = client_effect_unknown_successor(dispatching).unwrap()
  let terminal = @effect.issue_next_effect_ledger_entry(
    unknown,
    "applied",
    Some("sha256:" + "1".repeat(64)),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  for
    (history, expected) in [
      ([], 8),
      ([prepared], 7),
      ([prepared, dispatching], 6),
      ([prepared, dispatching, unknown], 5),
      ([prepared, dispatching, unknown, terminal], 4),
    ] {
    assert_eq(
      client_registered_effect_projected_ledger_entries(
        history,
        selection[:2].iter(),
      ).unwrap(),
      expected,
    )
  }
  assert_true(
    client_registered_effect_projected_ledger_entries(
      [prepared],
      selection[1:2].iter(),
    )
    is Err(InvalidEffectDispatch),
  )
  let clean : Array[@effect.EffectLedgerEntry] = []
  for claim in claims[:9] {
    let prepared = @effect.issue_prepared_effect_ledger_entry(
      claim.basis,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    let dispatching = issue_effect_dispatch_successor(prepared).unwrap()
    let terminal = @effect.issue_next_effect_ledger_entry(
      dispatching,
      "applied",
      Some("sha256:" + "1".repeat(64)),
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    clean.push(prepared)
    clean.push(dispatching)
    clean.push(terminal)
  }
  // Four completed rows leave 800 entries, but their responses and
  // receipts still put the projected witness above its independent bound.
  assert_true(
    client_registered_effect_projected_ledger_entries(
      clean[:12].to_owned(),
      selection.iter(),
    )
    is Err(EffectDispatchCapacity),
  )
  assert_eq(
    client_registered_effect_projected_ledger_entries(clean, selection.iter()).unwrap(),
    192 * 4,
  )
}

///|
test "registered Effect preflight checks the quoted outer Run before capacity is spent" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let run = journal_encoding_original()
  let checkpoint = { ..checkpoint, effect_ledger: [], }
  let mut quoted_nodes = 0
  fn admit(
    _ : Int32,
    nodes : Int32,
    _ : Int32,
  ) -> Result[Unit, ClientJournalEncodingIssue] {
    quoted_nodes = nodes
    Ok(())
  }
  assert_true(
    check_client_effect_companion_extent(run, checkpoint, None, None, 4, admit)
    is Ok(_),
  )
  assert_true(quoted_nodes < 64)
  let observation = Some("\\\"".repeat(24000))
  assert_true(
    check_client_effect_companion_extent(
      run,
      checkpoint,
      None,
      observation,
      4,
      admit,
    )
    is Ok(_),
  )
  assert_true(
    check_client_effect_companion_extent(
      run,
      checkpoint,
      None,
      observation,
      600,
      admit,
    )
    is Err(CapacityExceeded),
  )
}
