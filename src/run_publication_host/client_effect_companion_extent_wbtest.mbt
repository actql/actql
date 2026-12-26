///|
test "fresh Effect admission reserves every successor and independent witness suffix" {
  assert_true(client_fresh_effect_ledger_fits(0L))
  assert_true(client_fresh_effect_ledger_fits(200L))
  assert_false(client_fresh_effect_ledger_fits(201L))
  assert_false(client_fresh_effect_ledger_fits(-1L))
  assert_false(client_fresh_effect_ledger_fits(9223372036854775807L))
  // The same number of rows may be retained after clean completion. At
  // 201 rows, the witness, not the ordered CID list, rules out entry 796.
  assert_true(client_effect_ledger_history_fits(201L, 795L))
  assert_false(client_effect_ledger_history_fits(201L, 796L))
  assert_false(client_effect_ledger_history_fits(200L, 801L))
}

///|
test "registered Effect preflight counts possible successors for every row" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let claims = Array::makei(201, index => {
    checkpoint_journal_dispatch_claim(request, checkpoint, index, "f")
  })
  let selection = claims.map(claim => ClientRegisteredEffectLedgerRow::{
    original_membership_cid: claim.basis.original_membership_cid,
    dispatch_key_cid: claim.key.cid,
    canonical_request_cid: claim.basis.canonical_request_cid,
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
  // A second mapping can share the same row key. Only its own history
  // consumes its budget, even when the original keys match.
  let other = {
    ..selection[0],
    original_membership_cid: "sha256:" + "a".repeat(64),
    canonical_request_cid: "sha256:" + "b".repeat(64),
  }
  assert_true(other.original_membership_cid != prepared.original_membership_cid)
  assert_eq(
    client_registered_effect_projected_ledger_entries(
      [prepared, dispatching, unknown, terminal],
      [selection[0], other].iter(),
    ).unwrap(),
    4,
  )
  assert_true(
    client_registered_effect_projected_ledger_entries(
      [prepared],
      [other].iter(),
    )
    is Err(InvalidEffectDispatch),
  )
  assert_true(
    client_registered_effect_projected_ledger_entries(
      [prepared],
      [{ ..selection[0], canonical_request_cid: "changed", }].iter(),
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

///|
test "registered Effect companion quote reaches the same byte limit as the Run writer" {
  let (checkpoint, _) = checkpoint_journal_test_original()
  let run = journal_encoding_original()
  let limits = client_effect_ledger_wire_limits()
  let history = Array(capacity=6)
  for ordinal in 0..<2 {
    let claim = checkpoint_journal_dispatch_claim(
      run.request,
      checkpoint,
      ordinal,
      "f",
    )
    let prepared = @effect.issue_prepared_effect_ledger_entry(
      claim.basis,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    let dispatching = issue_effect_dispatch_successor(prepared).unwrap()
    let applied = @effect.issue_next_effect_ledger_entry(
      dispatching,
      "applied",
      Some("sha256:" + "1".repeat(64)),
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    history.push(prepared)
    history.push(dispatching)
    history.push(applied)
  }
  let compact = client_checkpoint_journal_companion_row_body({
    ..checkpoint,
    effect_ledger: history,
  }).unwrap()
  // Use the widest cancellation head admitted by the ordinary journal.
  // The preflight also reserves its bytes when the head is not yet present.
  let with_head = {
    ..run,
    checkpoint: Some(compact),
    cancellation_head: Some({
      record_key: "a".repeat(64),
      observed_revision: 2147483647L,
    }),
  }
  fn encode_with_observation(wire : String) {
    client_run_journal_row_body(
      with_head,
      run_observation_originals=Some(wire),
      checkpoint_companion=true,
    )
  }
  let minimum = encode_with_observation("").unwrap().length()
  let available = CLIENT_RUN_JOURNAL_BODY_BYTES - minimum
  let at_limit = "a".repeat(available)
  let above_limit = at_limit + "a"
  assert_eq(
    encode_with_observation(at_limit).unwrap().length(),
    CLIENT_RUN_JOURNAL_BODY_BYTES,
  )
  assert_true(encode_with_observation(above_limit) is Err(CapacityExceeded))
  for prefix in [0, 3] {
    let original = { ..checkpoint, effect_ledger: history[:prefix].to_owned(), }
    let growth = history.length() - prefix
    assert_true(
      check_client_effect_companion_extent(
        run,
        original,
        None,
        Some(at_limit),
        growth,
        (_, _, _) => Ok(()),
      )
      is Ok(_),
    )
    assert_true(
      check_client_effect_companion_extent(
        run,
        original,
        None,
        Some(above_limit),
        growth,
        (_, _, _) => Ok(()),
      )
      is Err(CapacityExceeded),
    )
  }
}
