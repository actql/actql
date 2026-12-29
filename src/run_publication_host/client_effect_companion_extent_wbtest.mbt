///|
test "fresh Effect admission reserves every successor in the original work limit" {
  let work = client_standard_effect_computation_limits().effects.max_work.to_int64()
  assert_true(client_fresh_effect_ledger_fits(0L))
  assert_true(client_fresh_effect_ledger_fits(200L))
  assert_true(client_fresh_effect_ledger_fits(201L))
  assert_true(client_fresh_effect_ledger_fits(work / 4L))
  assert_false(client_fresh_effect_ledger_fits(work / 4L + 1L))
  assert_false(client_fresh_effect_ledger_fits(-1L))
  assert_false(client_fresh_effect_ledger_fits(9223372036854775807L))
  assert_true(client_effect_history_work_fits(work))
  assert_false(client_effect_history_work_fits(work + 1L))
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
  assert_eq(
    client_registered_effect_projected_ledger_entries([], selection.iter()).unwrap(),
    804,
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
  // Earlier replies and receipts are bound in one fixed-width evidence
  // commitment. Only the remaining reachable entries need new work.
  assert_eq(
    client_registered_effect_projected_ledger_entries(
      clean[:12].to_owned(),
      selection.iter(),
    ).unwrap(),
    197 * 4,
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
      804,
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
      804,
      (_, _, _) => Err(CapacityExceeded),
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

///|
test "Checkpoint and custody commit the same ordered bundle, including middle heads" {
  let (waiting, definition) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let scope = client_request_scope_cid(request)
  let owner = waiting.artifact.checkpoint_cid
  let entries = Array::makei(4, index => {
    let basis = checkpoint_journal_dispatch_claim(request, waiting, index, "f").basis
    @effect.issue_prepared_effect_ledger_entry(basis, 4096, 128, 16).unwrap()
  })
  let checkpoint = { ..waiting, effect_ledger: entries, }
  let wire = client_checkpoint_journal_companion_row_body(checkpoint).unwrap()
  let ids = entries.map(entry => entry.cid)
  let mut digest = owner
  for id in ids {
    digest = "sha256:" +
      @sha.text_hex("actql-effect-ledger-bundle/0.1\n" + digest + "\n" + id).unwrap()
  }
  let frame = "4 " + ids[0] + " " + ids[3] + " " + digest
  let prefix = client_effect_ledger_bundle(owner, entries[:2].to_owned()).unwrap()
  let next = client_effect_ledger_bundle(
    owner,
    entries[2:].to_owned(),
    prior=Some(prefix),
  ).unwrap()
  assert_eq(next.wire(), frame)
  assert_true(wire.contains("\"effect_ledger\":\"" + frame + "\""))
  assert_false(wire.contains(ids[1]))
  assert_false(wire.contains(ids[2]))
  let witness = client_effect_ledger_base_witness(
    request, definition, checkpoint,
  ).unwrap()
  assert_eq(
    @utf8.decode(witness),
    [
      owner,
      @publication.publication_contract_identity(definition),
      scope,
      frame,
    ].join("\n"),
  )
  // Independent immutable slots, including the owner at position zero.
  fn restore(body : String, saved : Array[@effect.EffectLedgerEntry]) {
    let slots : Map[String, ClientJournalPhysicalRow] = Map([])
    let mut previous = owner
    for entry in saved {
      let key = scope + "/" + owner + "/" + previous
      slots[key] = { key, revision: 0L, body: @utf8.encode(entry.wire), }
      previous = entry.cid
    }
    let invalid = ClientCheckpointJournalIssue::InvalidMaterial
    decode_client_checkpoint_journal_companion_row(
      body,
      definition,
      invalid,
      client_effect_checkpoint_entry_reader(
        scope,
        (table, key) => {
          if table == CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE {
            Ok(slots.get(key))
          } else {
            Err(invalid)
          }
        },
        (_, _, _) => Ok(()),
        invalid,
      ),
    )
  }
  assert_eq(
    restore(wire, entries).unwrap().effect_ledger.map(entry => entry.cid),
    ids,
  )
  let swapped = [entries[0], entries[2], entries[1], entries[3]]
  assert_true(restore(wire, swapped) is Err(InvalidMaterial))
  assert_true(restore(wire, entries[:3].to_owned()) is Err(InvalidMaterial))
  let other = @effect.issue_prepared_effect_ledger_entry(
    checkpoint_journal_dispatch_claim(request, waiting, 1, "a").basis,
    4096,
    128,
    16,
  ).unwrap()
  assert_true(
    restore(wire, [entries[0], other, entries[2], entries[3]])
    is Err(InvalidMaterial),
  )
  for
    changed in [
      "04 " + ids[0] + " " + ids[3] + " " + digest,
      "4 " + ids[2] + " " + ids[3] + " " + digest,
      "4 " + ids[0] + " " + ids[1] + " " + digest,
      "4 " + ids[0] + " " + ids[3] + " " + ids[1],
      "2147483648 " + ids[0] + " " + ids[3] + " " + digest,
    ] {
    assert_true(
      restore(wire.replace(old=frame, new=changed), entries)
      is Err(InvalidMaterial),
    )
  }
  let legacy = wire.replace(
    old="\"" + frame + "\"",
    new="[\"" + ids.join("\",\"") + "\"]",
  )
  assert_true(restore(legacy, entries) is Err(InvalidMaterial))
}

///|
test "incremental Effect dispatch retains row history and matches one complete replay" {
  let (original, definition) = checkpoint_journal_test_original()
  let request = journal_encoding_original().request
  let empty = { ..original, effect_ledger: [], }
  let mut retained = None
  let invalid = ClientCheckpointJournalIssue::InvalidMaterial
  client_effect_ledger_witness(
    request,
    definition,
    empty,
    _ => Ok(None),
    _ => Err(invalid),
    invalid,
    retain=Some(index => retained = Some(index)),
  ).unwrap()
  |> ignore
  guard retained is Some(progress) else { fail("not retained") }
  let mut current = empty
  let slots : Map[String, @effect.EffectLedgerEntry] = Map([])
  let mut previous = original.artifact.checkpoint_cid
  let mut first = ""
  for index in 0..<7 {
    let claim = checkpoint_journal_dispatch_claim(request, empty, index, "f")
    let old_witness = progress.witness(request, definition, current).unwrap()
    let mut charged = 0
    assert_true(
      client_plan_effect_row_dispatch(
        request,
        current,
        claim.locator,
        claim.key,
        claim.basis,
        () => true,
        progress=Some(progress),
        before_append=count => {
          charged += count
          false
        },
      )
      is Err(EffectDispatchCapacity),
    )
    assert_eq(charged, 2)
    let unchanged = progress.witness(request, definition, current).unwrap()
    assert_eq(unchanged.body, old_witness.body)
    assert_eq(unchanged.revision, old_witness.revision)
    let old = previous
    guard client_plan_effect_row_dispatch(
        request,
        current,
        claim.locator,
        claim.key,
        claim.basis,
        () => true,
        progress=Some(progress),
      )
      is Ok(AppendEffectDispatch(entries, dispatching)) else {
      fail("row missing")
    }
    let prepared = entries[2 * index]
    slots[old] = prepared
    slots[prepared.cid] = dispatching
    previous = dispatching.cid
    if index == 0 {
      first = dispatching.cid
    }
    current = { ..current, effect_ledger: entries, }
    let encoded = client_checkpoint_journal_companion_row_body(
      current,
      progress=Some(progress),
    ).unwrap()
    assert_eq(
      encoded,
      client_checkpoint_journal_companion_row_body(current).unwrap(),
    )
    let expected = client_effect_ledger_witness(
      request,
      definition,
      current,
      _ => Ok(None),
      _ => Err(invalid),
      invalid,
    ).unwrap()
    let observed = progress.witness(request, definition, current).unwrap()
    assert_eq(observed.body, expected.0)
    assert_eq(observed.revision, expected.1)
  }
  assert_eq(empty.effect_ledger.length(), 0)
  let claim = checkpoint_journal_dispatch_claim(request, empty, 0, "f")
  let read : Array[String] = []
  progress
  .confirm_heads(
    claim.locator.cid,
    key => {
      read.push(key)
      Ok(slots[key])
    },
    invalid,
  )
  .unwrap()
  assert_eq(read, [current.effect_ledger[12].cid, current.effect_ledger[0].cid])
  assert_true(
    progress.confirm_heads(
      claim.locator.cid,
      _ => Ok(current.effect_ledger[13]),
      invalid,
    )
    is Err(InvalidMaterial),
  )
  assert_true(
    client_plan_effect_row_dispatch(
      request,
      current,
      claim.locator,
      claim.key,
      claim.basis,
      () => false,
      progress=Some(progress),
    )
    is Ok(RetainEffectDispatch(entry)) &&
    entry.cid == first,
  )
  let first_dispatch = current.effect_ledger[1]
  let unknown = client_effect_unknown_successor(first_dispatch).unwrap()
  assert_true(
    progress.append_unknown(current.effect_ledger[3], unknown) is None,
  )
  let entries = progress.append_unknown(first_dispatch, unknown).unwrap()
  assert_true(progress.response_pending(first_dispatch))
  assert_eq(progress.head(claim.locator.cid).unwrap().cid, unknown.cid)
  assert_eq(progress.history(claim.locator.cid).map(entry => entry.cid), [
    entries[0].cid,
    first_dispatch.cid,
    unknown.cid,
  ])
  current = { ..current, effect_ledger: entries, }
  let replay = client_effect_ledger_witness(
    request,
    definition,
    current,
    _ => Ok(None),
    _ => Err(invalid),
    invalid,
  ).unwrap()
  let actual = progress.witness(request, definition, current).unwrap()
  assert_eq(actual.body, replay.0)
  assert_eq(actual.revision, replay.1)
}

///|
test "saved response progress respects out-of-order originals and reads only the selected body" {
  for count in [1, 8, 32] {
    let order = Array::makei(count, index => index)
    check_saved_effect_response_read_cost(order)
  }
  check_saved_effect_response_read_cost([3, 0, 2, 1])
}

///|
fn check_saved_effect_response_read_cost(order : Array[Int32]) -> Unit raise {
  let (original, _) = checkpoint_journal_test_original()
  let run = journal_encoding_original()
  let key = client_request_scope_cid(run.request)
  let mut checkpoint = { ..original, effect_ledger: [], }
  let mut retained = None
  let invalid = ClientCheckpointJournalIssue::InvalidMaterial
  client_effect_ledger_witness(
    run.request,
    run.definition,
    checkpoint,
    _ => Ok(None),
    _ => Err(invalid),
    invalid,
    retain=Some(index => retained = Some(index)),
  ).unwrap()
  |> ignore
  guard retained is Some(progress) else { fail("missing working ledger") }
  let sent = []
  for index in 0..<order.length() {
    let claim = checkpoint_journal_dispatch_claim(
      run.request,
      checkpoint,
      index,
      "f",
    )
    guard client_plan_effect_row_dispatch(
        run.request,
        checkpoint,
        claim.locator,
        claim.key,
        claim.basis,
        () => true,
        progress=Some(progress),
      )
      is Ok(AppendEffectDispatch(entries, dispatch)) else {
      fail("missing dispatch")
    }
    checkpoint = { ..checkpoint, effect_ledger: entries, }
    sent.push(dispatch)
  }
  let mut local_ack = None
  client_effect_ledger_witness(
    run.request,
    run.definition,
    checkpoint,
    _ => Ok(None),
    _ => Err(invalid),
    invalid,
    retain=Some(index => local_ack = Some(index)),
  ).unwrap()
  |> ignore
  guard local_ack is Some(local_progress) else { fail("missing ACK ledger") }
  let records : Map[ClientJournalPhysicalKey, ClientJournalPhysicalRow] = Map([])
  let witness_key = { namespace_name: "client_effect_custody", key, }
  records[witness_key] = progress
    .witness(run.request, run.definition, checkpoint)
    .unwrap()
  let mut run_row = inventory_row(key, b"run", revision=7L)
  let touched = []
  fn save(
    dispatch,
    body,
    fund,
    indexed,
  ) -> Result[_, ClientEffectDispatchWriteIssue[String]] {
    prepare_client_checkpoint_effect_http_response(
      run_row,
      run,
      checkpoint,
      [dispatch],
      dispatch.cid,
      200,
      body,
      (namespace_name, key, _) => {
        if indexed && namespace_name == "client_effect_custody" {
          return Err("custody already admitted in this Write")
        }
        if namespace_name == "client_effect_response_meta" {
          touched.push(key)
        }
        Ok(records.get({ namespace_name, key, }))
      },
      (_, _, _) => if fund { Ok(()) } else { Err(CapacityExceeded) },
      progress=if indexed {
        Some((progress, records[witness_key]))
      } else {
        None
      },
    )
  }
  let mut prior_response_reads = 0
  for index in order {
    let dispatch = sent[index]
    let body = @utf8.encode("response-" + index.to_string())
    let prior = records[witness_key]
    for
      changed in [
        { ..prior, key: dispatch.cid, },
        { ..prior, revision: prior.revision + 1L, },
        { ..prior, body: b"changed", },
      ] {
      records[witness_key] = changed
      assert_true(
        save(dispatch, body, true, true) is Err(DispatchOriginalChanged),
      )
    }
    records[witness_key] = prior
    assert_true(
      save(dispatch, body, false, true)
      is Err(DispatchPlanRefused(EffectDispatchCapacity)),
    )
    assert_eq(
      progress.witness(run.request, run.definition, checkpoint).unwrap().body,
      prior.body,
    )
    let full = save(dispatch, body, true, false).unwrap().unwrap()
    touched.clear()
    let incremental = save(dispatch, body, true, true).unwrap().unwrap()
    prior_response_reads += touched.filter(cid => cid != dispatch.cid).length()
    assert_eq(touched, [dispatch.cid])
    let next = incremental.exact_replacement.unwrap()
    assert_eq(next.body, full.exact_replacement.unwrap().body)
    assert_eq(next.revision, prior.revision + 1L)
    assert_eq(next.original.row.body, prior.body)
    for mutation in incremental.mutations {
      records[mutation.target] = inventory_row(
        mutation.target.key,
        mutation.body,
        revision=mutation.successor_revision(),
      )
    }
    run_row = records[{ namespace_name: "client_runs", key, }]
    records[witness_key] = inventory_row(key, next.body, revision=next.revision)
    let saved = read_client_effect_saved_response(
        run.request,
        dispatch.cid,
        CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
        client_effect_receipt_wire_limits(),
        (namespace_name, key, _) => Ok(records.get({ namespace_name, key, })),
        invalid,
      )
      .unwrap()
      .unwrap()
    assert_true(local_progress.response_pending(dispatch))
    assert_true(local_progress.append_saved_response(dispatch, saved.metadata))
    assert_false(local_progress.append_saved_response(dispatch, b"changed"))
    let acknowledged = local_progress
      .witness(run.request, run.definition, checkpoint)
      .unwrap()
    assert_eq(acknowledged.body, next.body)
    assert_eq(acknowledged.revision, next.revision)
    let confirmed = progress
      .witness(run.request, run.definition, checkpoint)
      .unwrap()
    assert_eq(confirmed.body, next.body)
    assert_eq(confirmed.revision, next.revision)
    assert_true(save(dispatch, body, true, true) is Ok(None))
    assert_true(
      save(dispatch, b"changed", true, true) is Err(DispatchOriginalChanged),
    )
    let meta = {
      namespace_name: "client_effect_response_meta",
      key: dispatch.cid,
    }
    let stored = records[meta]
    records.remove(meta)
    assert_true(
      save(dispatch, body, true, true) is Err(DispatchOriginalChanged),
    )
    records[meta] = stored
    assert_eq(
      progress.history(dispatch.logical_item_locator_cid).map(e => e.cid),
      [dispatch.prior_entry_cid.unwrap(), dispatch.cid],
    )
  }
  assert_eq(prior_response_reads, 0)
  println(
    "response rows=\{order.length()} historical response reads=\{prior_response_reads}",
  )
}
