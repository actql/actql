///|
test "first delivery reserves and returns its exact original execution allowance" {
  let bytes = 16785408L
  let root = capacity_boundary_root(0L, bytes)
  let short = capacity_boundary_root(0L, bytes - 1L)
  assert_true(
    reserve_local_sdk_first_delivery_workspace(short) is Err(ExecutionLimit),
  )
  assert_eq(@resources.ledger_usage(short).live_reservations, 0)
  let workspace = reserve_local_sdk_first_delivery_workspace(root).unwrap()
  let usage = @resources.ledger_usage(root)
  assert_eq(usage.reserved_execution_bytes, bytes)
  assert_eq(usage.reserved_attempts, 1)
  assert_eq(usage.live_reservations, 1)
  assert_true(
    reserve_local_sdk_first_delivery_workspace(root) is Err(ExecutionLimit),
  )
  settle_local_sdk_first_delivery_workspace(workspace).unwrap()
  let settled = @resources.ledger_usage(root)
  assert_eq(settled.reserved_execution_bytes, 0L)
  assert_eq(settled.reserved_attempts, 0)
  assert_eq(settled.live_reservations, 0)
}

///|
fn sdk_delivery_evidence(fixture : SDKReadFixture) -> (String, Bytes) {
  let originals = prepare_local_sdk_read_originals(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    "answer",
    "jsonl",
    "sdk-read-original",
    "2026-10-13T00:00:04.000Z",
    16,
  ).unwrap()
  local_sdk_read_evidence_packet(originals).unwrap()
}

///|
fn sdk_delivery_prepare(
  fixture : SDKReadFixture,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String],
  current : () -> Result[Unit, String],
) -> Result[LocalSDKReadDeliveryPreparation, LocalSDKReadDeliveryIssue[String]] {
  prepare_local_sdk_read_delivery_from_store(
    fixture.preflight,
    fixture.account,
    fixture.original,
    fixture.selection,
    "sha256:" + "a".repeat(64),
    fixture.owner,
    fixture.view,
    "answer",
    "jsonl",
    "sdk-read-original",
    "2026-10-13T00:00:04.000Z",
    16,
    read,
    current,
  )
}

///|
test "metadata expiry begins deletion only for the exact committed head" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let request = @publication.project_publication_request_context(
    fixture.preflight.intent.request,
  ).unwrap()
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 64,
  }
  let plan = fixture.owner
    .prepare_store_commit_rows_from_fixed_schemas(
      fixture.view,
      [fixture.result.output.result_schema_wire().unwrap()],
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .unwrap()
    .prepare_committed_publication(request, context_cid(), limits)
    .unwrap()
  let (key, body) = plan.head_row()
  let original : @host.ClientJournalPhysicalRow = { key, revision: 0L, body, }
  let retention = fixture.preflight.retentions[0]
  let reads : Array[String] = []
  let observed = Ref(original)
  let current : Ref[Result[Unit, String]] = Ref(Ok(()))
  let selected_marker : Ref[@host.ClientJournalPhysicalRow?] = Ref(None)
  let read = (target : @host.ClientJournalPhysicalKey, _) => {
    reads.push(target.namespace_name)
    guard target.key == key else { abort("foreign fixture point") }
    if target.namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE {
      Ok(Some(observed.val))
    } else {
      Ok(selected_marker.val)
    }
  }
  let before = "2026-10-20T00:00:00.000Z"
  let deadline = "2026-10-20T00:00:00.001Z"
  let prepare = at => {
    prepare_due_local_sdk_metadata_deletion(
      request,
      context_cid(),
      retention,
      at,
      limits,
      read,
      () => current.val,
    )
  }
  assert_true(prepare(before) is Ok(None))
  assert_eq(reads, ["public_index"])
  reads.clear()
  let begin = prepare(deadline).unwrap().unwrap()
  assert_eq(reads, ["public_index", "metadata_deletion_fences"])
  assert_eq(begin.counts(), (1, 1))
  let guard_row = begin.guard_at(0).unwrap()
  assert_eq(guard_row.namespace_name, "public_index")
  assert_eq(guard_row.row.body, original.body)
  assert_eq(guard_row.row.revision, original.revision)
  let write = begin.mutation_at(0).unwrap()
  assert_eq(write.target.namespace_name, "metadata_deletion_fences")
  assert_eq(write.target.key, key)
  assert_eq(write.expected_revision, None)
  selected_marker.val = Some({ key, revision: 0L, body: write.body, })
  assert_true(prepare(deadline) is Ok(None))
  observed.val = { ..original, revision: 1L, }
  reads.clear()
  assert_true(prepare(deadline) is Err(ChangedOriginal))
  assert_eq(reads, ["public_index"])
  observed.val = { ..original, body: b"different head", }
  assert_true(prepare(deadline) is Err(ChangedOriginal))
  observed.val = original
  current.val = Err("owner changed")
  reads.clear()
  assert_true(prepare(deadline) is Err(Store("owner changed")))
  assert_true(reads.is_empty())
}

///|
// Actual checked SELECT1 and complete stored-chain Owner; the Store supplier
// is a typed read fixture, not physical COMMIT/Wasmtime/product acceptance.
test "SDK delivery selects original first-attempt usage and streaming materials without writes" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let (key, packet) = sdk_delivery_evidence(fixture)
  let queries : Array[(String, String)] = []
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    requested_key,
  ) => {
    queries.push((table, requested_key))
    if table == "client_local_read_evidence" {
      Ok(Some({ key, revision: 0L, body: packet, }))
    } else {
      Ok(None)
    }
  }
  let prepared = sdk_delivery_prepare(fixture, read, () => Ok(())).unwrap()
  let (_, grant_cid) = local_sdk_read_delivery_original(prepared, 0).unwrap()
  let (_, attempt_cid) = local_sdk_read_delivery_original(prepared, 1).unwrap()
  let (streaming, _) = local_sdk_read_delivery_original(prepared, 2).unwrap()
  let (usage_key, revision, wire) = local_sdk_read_delivery_usage_row(prepared)
  assert_eq(usage_key, grant_cid)
  assert_eq(revision, None)
  assert_eq(
    local_sdk_read_delivery_attempt_key(prepared),
    "15c5ce53e793d368893655a92627f00fbcd5437b99471c16a90393db9bb9d214",
  )
  assert_eq(queries, [
    ("client_local_read_evidence", key),
    ("delivery_attempt", local_sdk_read_delivery_attempt_key(prepared)),
    ("result_read_grant_usage", grant_cid),
    ("client_local_read_evidence", key),
  ])
  let usage = @json.parse(@utf8.decode(wire))
  guard usage is Object(usage) else { fail("Expected existing usage wire") }
  assert_eq(usage.get("max_uses"), Some(@json.to_json(1)))
  assert_eq(usage.get("use_count"), Some(@json.to_json(1)))
  assert_eq(
    usage.get("version"),
    Some(@json.to_json("actql-result-read-grant-usage/0.1")),
  )
  assert_eq(
    usage.get("delivery_attempt_cids"),
    Some(@json.to_json([attempt_cid])),
  )
  let streaming = @json.parse(streaming)
  guard streaming is Object(streaming) else {
    fail("Expected streaming record")
  }
  assert_eq(streaming.get("state"), Some(@json.to_json("streaming")))
  assert_eq(streaming.get("confirmed_byte_count"), Some(@json.to_json(0)))
  assert_true(
    local_sdk_read_delivery_original(prepared, 3) is Err(InvalidOriginal),
  )
  // A previous claimed use without its attempt row is unresolved, not a
  // fresh delivery or permission to replay the original payload.
  assert_true(
    sdk_delivery_prepare(
      fixture,
      (table, requested_key) => {
        if table == "result_read_grant_usage" {
          Ok(Some({ key: requested_key, revision: 7L, body: wire, }))
        } else {
          read(table, requested_key)
        }
      },
      () => Ok(()),
    )
    is Err(UnresolvedUsage),
  )
  let empty_usage = @utf8.encode(
    "{\"delivery_attempt_cids\":[],\"grant_cid\":\"" +
    grant_cid +
    "\",\"max_uses\":1,\"use_count\":0,\"version\":\"actql-result-read-grant-usage/0.1\"}",
  )
  let retained = sdk_delivery_prepare(
    fixture,
    (table, requested_key) => {
      if table == "result_read_grant_usage" {
        Ok(Some({ key: requested_key, revision: 7L, body: empty_usage, }))
      } else {
        read(table, requested_key)
      }
    },
    () => Ok(()),
  ).unwrap()
  assert_eq(
    local_sdk_read_delivery_usage_row(retained),
    (usage_key, Some(7L), wire),
  )
}

///|
test "SDK delivery keeps lookup failure existing attempt and post-callback invalidation distinct" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let (key, packet) = sdk_delivery_evidence(fixture)
  let evidence : (String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    String,
  ] = (table, _) => {
    if table == "client_local_read_evidence" {
      Ok(Some({ key, revision: 0L, body: packet, }))
    } else {
      Ok(None)
    }
  }
  assert_true(
    sdk_delivery_prepare(
      fixture,
      (table, requested_key) => {
        if table == "delivery_attempt" {
          Err("original query failed")
        } else {
          evidence(table, requested_key)
        }
      },
      () => Ok(()),
    )
    is Err(Observation("original query failed")),
  )
  assert_true(
    sdk_delivery_prepare(
      fixture,
      (table, requested_key) => {
        if table == "delivery_attempt" {
          Ok(
            Some({
              key: requested_key,
              revision: 0L,
              body: b"opaque-saved-attempt",
            }),
          )
        } else {
          evidence(table, requested_key)
        }
      },
      () => Ok(()),
    )
    is Err(ExistingAttempt),
  )
  assert_true(
    sdk_delivery_prepare(
      fixture,
      (table, requested_key) => {
        if table == "result_read_grant_usage" {
          Ok(
            Some({ key: requested_key, revision: 0L, body: b"invalid-usage", }),
          )
        } else {
          evidence(table, requested_key)
        }
      },
      () => Ok(()),
    )
    is Err(Usage(DeliveryGrantUsageInvalidWire)),
  )
  let valid = Ref(true)
  assert_true(
    sdk_delivery_prepare(
      fixture,
      (table, requested_key) => {
        if table == "result_read_grant_usage" {
          valid.val = false
        }
        evidence(table, requested_key)
      },
      () => if valid.val { Ok(()) } else { Err("publisher revoked") },
    )
    is Err(Store(Observation("publisher revoked"))),
  )
  assert_true(
    sdk_delivery_prepare(
      fixture,
      (table, requested_key) => {
        if table == "result_read_grant_usage" {
          ignore(fixture.owner.cancel())
        }
        evidence(table, requested_key)
      },
      () => Ok(()),
    )
    is Err(Store(Preparation(StoredChain(_)))),
  )
}

///|
test "SDK delivery storage projects six original CAS writes and rejects partial installations" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let (key, packet) = sdk_delivery_evidence(fixture)
  let prepare = (
    read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String],
  ) => {
    prepare_local_sdk_read_delivery_installation_from_store(
      fixture.preflight,
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      "2026-10-13T00:00:04.000Z",
      16,
      read,
      () => Ok(()),
    )
  }
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    _,
  ) => {
    if table == "client_local_read_evidence" {
      Ok(Some({ key, revision: 0L, body: packet, }))
    } else {
      Ok(None)
    }
  }
  let first = prepare(read).unwrap()
  let rows = sdk_read_delivery_installation_mutations(first)
  let tables = [
    "publication_contract", "publication_contract", "publication_contract", "delivery_attempt",
    "result_read_grant_usage", "delivery_record_head",
  ]
  assert_eq(rows.length(), 6)
  for ordinal in 0..<6 {
    assert_eq(rows[ordinal].target.namespace_name, tables[ordinal])
    assert_true(rows[ordinal].expected_revision is None)
  }
  for ordinal in 0..<3 {
    let (body, cid) = local_sdk_read_delivery_original(first, ordinal).unwrap()
    assert_eq(rows[ordinal].body, @utf8.encode(body))
    assert_eq(rows[ordinal].target.key, cid)
  }
  assert_eq(
    @publication.publication_contract_identity(first.attempt),
    local_sdk_read_delivery_original(first, 1).unwrap().1,
  )
  assert_true(
    prepare((table, requested_key) => {
      if table == "publication_contract" {
        Ok(
          Some({ key: requested_key, revision: 0L, body: b"retained-contract", }),
        )
      } else {
        read(table, requested_key)
      }
    })
    is Err(UnresolvedUsage),
  )
  assert_true(
    prepare((table, requested_key) => {
      if table == "delivery_record_head" {
        Err("original head query failed")
      } else {
        read(table, requested_key)
      }
    })
    is Err(Observation("original head query failed")),
  )
}

///|
test "SDK first delivery joins exact evidence and six CAS rows" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  let (key, packet) = sdk_delivery_evidence(fixture)
  fn prepare(
    read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String],
    read_group : ((Array[(String, String, Int32)]) -> Result[
      Array[Result[@host.ClientJournalPhysicalRow?, String]],
      String,
    ])?,
  ) -> Result[
    LocalSDKReadDeliveryPreparation,
    LocalSDKReadDeliveryIssue[String],
  ] {
    prepare_local_sdk_read_delivery_group_for_source(
      live_sdk_read_source(fixture.preflight, selection=fixture.selection),
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      "2026-10-13T00:00:04.000Z",
      16,
      read,
      () => Ok(()),
      read_group~,
    )
  }
  let first = prepare((_, _) => Ok(None), None).unwrap()
  let original = prepare(
    (table, requested) => {
      if table == "client_local_read_evidence" && requested == key {
        Ok(Some({ key, revision: 0L, body: packet, }))
      } else {
        Ok(None)
      }
    },
    None,
  ).unwrap()
  let usage_observations = Ref(0)
  fn scope_usage(
    scope : String,
    limit : @host.ClientJournalPhysicalInventory,
  ) -> Result[@host.ClientJournalPhysicalInventory, String] {
    if scope != first.request_scope ||
      limit.rows != 64L ||
      limit.body_bytes != 65536L {
      return Err("wrong original scope query")
    }
    usage_observations.val += 1
    Ok({ rows: 0L, body_bytes: 0L, })
  }
  let reservation = first
    .prepare_first_evidence_reservation(2L, scope_usage)
    .unwrap()
  assert_eq(reservation.key.namespace_name, "client_local_read_evidence")
  assert_eq(reservation.key.key, first.request_scope)
  assert_eq(
    (reservation.amount.reserved_bytes, reservation.amount.reserved_objects),
    (65536L, 1L),
  )
  assert_eq(
    (reservation.maximum.reserved_bytes, reservation.maximum.reserved_objects),
    (131072L, 2L),
  )
  assert_true(reservation.insert_required)
  assert_true(
    original.prepare_first_evidence_reservation(2L, scope_usage)
    is Err(UnresolvedUsage),
  )
  assert_eq(usage_observations.val, 1)
  let grant_cid = @publication.publication_contract_identity(first.grant)
  let attempt_cid = @publication.publication_contract_identity(first.attempt)
  let streaming_cid = @publication.publication_contract_identity(
    first.streaming,
  )
  let grant = @utf8.encode(@publication.publication_contract_json(first.grant))
  let attempt = @utf8.encode(
    @publication.publication_contract_json(first.attempt),
  )
  let streaming = @utf8.encode(
    @publication.publication_contract_json(first.streaming),
  )
  let expected : Array[(String, String, Int64?, Bytes)] = [
    ("client_local_read_evidence", key, None, packet),
    ("publication_contract", grant_cid, None, grant),
    ("publication_contract", attempt_cid, None, attempt),
    ("publication_contract", streaming_cid, None, streaming),
    ("delivery_attempt", key, None, @utf8.encode(attempt_cid)),
    (
      "result_read_grant_usage",
      grant_cid,
      None,
      @utf8.encode(@publication.delivery_grant_usage_claim_wire(first.usage)),
    ),
    ("delivery_record_head", attempt_cid, None, streaming),
  ]
  assert_eq(sdk_read_delivery_staged_rows(first), expected)
  assert_eq(sdk_read_delivery_staged_rows(original), expected)
  let staged = []
  let refused = @publication.stage_publication_store_first_delivery(
    (key, packet),
    first.grant,
    first.attempt,
    first.streaming,
    (None, first.usage),
    (table, key, revision, body) => {
      staged.push((table, key, revision, body))
      Ok(if table == "result_read_grant_usage" { 1L } else { 0L })
    },
    "unexpected revision",
  )
  assert_eq(refused, Err("unexpected revision"))
  assert_eq(staged, expected[:6].to_owned())
  let expected_keys = [
    ("delivery_attempt", first.attempt_key, 262144),
    ("result_read_grant_usage", first.usage_key, 65536),
  ]
  for
    target in [first.grant, first.attempt, first.streaming].map(contract => {
      (
        "publication_contract",
        @publication.publication_contract_identity(contract),
        0,
      )
    }) {
    expected_keys.push(target)
  }
  expected_keys.push(
    (
      "delivery_record_head",
      @publication.publication_contract_identity(first.attempt),
      0,
    ),
  )
  let no_slot_scalar = (table, _) => {
    if table == "client_local_read_evidence" {
      Ok(None)
    } else {
      Err("unexpected scalar slot read")
    }
  }
  let grouped = prepare(
    no_slot_scalar,
    Some(targets => {
      if targets == expected_keys {
        Ok(Array::make(6, Ok(None)))
      } else {
        Err("wrong original first delivery positions")
      }
    }),
  ).unwrap()
  assert_eq(sdk_read_delivery_staged_rows(grouped), expected)
  let occupied : @host.ClientJournalPhysicalRow = {
    key: expected_keys[2].1,
    revision: 0L,
    body: b"",
  }
  assert_true(
    prepare(
      no_slot_scalar,
      Some(_ => {
        Ok([
          Ok(None),
          Ok(None),
          Ok(Some(occupied)),
          Err("later slot failed"),
          Ok(None),
          Ok(None),
        ])
      }),
    )
    is Err(UnresolvedUsage),
  )
  assert_true(
    prepare(
      no_slot_scalar,
      Some(_ => {
        Ok([
          Ok(None),
          Ok(None),
          Ok(None),
          Err("reached slot failed"),
          Ok(None),
          Ok(None),
        ])
      }),
    )
    is Err(Observation("reached slot failed")),
  )
  let active_attempt : @host.ClientJournalPhysicalRow = {
    key: first.attempt_key,
    revision: 0L,
    body: @utf8.encode(
      @publication.publication_contract_identity(first.attempt),
    ),
  }
  assert_true(
    prepare(
      no_slot_scalar,
      Some(_ => {
        Ok([
          Ok(Some(active_attempt)),
          Err("unreached usage"),
          Ok(None),
          Ok(None),
          Ok(None),
          Ok(None),
        ])
      }),
    ).bind(prepared => {
      prepared.prepare_first_evidence_reservation(2L, scope_usage)
    })
    is Err(ExistingAttempt),
  )
  assert_eq(usage_observations.val, 1)

  let staged : Map[(String, String), @host.ClientJournalPhysicalRow] = Map(
    [],
    capacity=7,
  )
  for (table, key, predecessor, body) in expected {
    assert_true(predecessor is None)
    staged[(table, key)] = { key, revision: 0L, body, }
  }
  let before = staged[("client_local_read_evidence", key)]
  assert_eq(before.body, packet)
  let read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, String] = (
    table,
    key,
  ) => Ok(staged.get((table, key)))
  assert_true(observe_sdk_read_delivery_group(first, read) is Ok(_))
  staged[("client_local_read_evidence", key)] = { ..before, revision: 1L, }
  assert_true(
    observe_sdk_read_delivery_group(first, read) is Err(ChangedObservation),
  )
  staged[("client_local_read_evidence", key)] = before
  let head = @publication.publication_contract_identity(first.attempt)
  let previous = staged[("delivery_record_head", head)]
  staged[("delivery_record_head", head)] = { ..previous, body: b"changed", }
  assert_true(
    observe_sdk_read_delivery_group(first, read) is Err(ChangedObservation),
  )
}

///|
test "original first delivery uses ordered applied replies and waits for commit" {
  let fixture = sdk_read_fixture()
  defer (fixture.cleanup)()
  fn prepare(
    usage : @host.ClientJournalPhysicalRow?,
  ) -> LocalSDKReadDeliveryPreparation {
    prepare_local_sdk_read_delivery_group_for_source(
      live_sdk_read_source(fixture.preflight, selection=fixture.selection),
      fixture.account,
      fixture.original,
      fixture.selection,
      "sha256:" + "a".repeat(64),
      fixture.owner,
      fixture.view,
      "answer",
      "jsonl",
      "sdk-read-original",
      "2026-10-13T00:00:04.000Z",
      16,
      (table, _) => {
        if table == "result_read_grant_usage" {
          Ok(usage)
        } else {
          Ok(None)
        }
      },
      () => (Ok(()) : Result[Unit, String]),
    ).unwrap()
  }
  let calls = Ref(0)
  fn current() -> Result[Unit, String] {
    calls.val += 1
    Ok(())
  }
  let applied = Array::make(7, @host.AppliedMutation(0L))
  let original = prepare(None)
  assert_true(original.validate_first_applied_commit(applied, current) is Ok(_))
  assert_true(original.first_phase is ValidatedFirstDelivery)
  assert_eq(calls.val, 1)
  assert_true(original.observe_first_commit(FirstCommitConfirmed))
  assert_true(original.first_phase is CommittedFirstDelivery)
  assert_false(original.observe_first_commit(FirstCommitConfirmed))

  let retained = applied.copy()
  retained[0] = @host.RetainedExactMutation(0L)
  let grant_cid = @publication.publication_contract_identity(original.grant)
  let empty_usage = "{\"delivery_attempt_cids\":[],\"grant_cid\":\"" +
    grant_cid +
    "\",\"max_uses\":1,\"use_count\":0,\"version\":\"actql-result-read-grant-usage/0.1\"}"
  let previous : @host.ClientJournalPhysicalRow = {
    key: grant_cid,
    revision: 2L,
    body: @utf8.encode(empty_usage),
  }
  retained[5] = @host.AppliedMutation(3L)
  let unknown = prepare(Some(previous))
  assert_eq(unknown.usage_revision, Some(2L))
  let mutations = sdk_read_delivery_installation_mutations(unknown)
  assert_eq(mutations.length(), 7)
  for ordinal, mutation in mutations {
    assert_eq(
      mutation.expected_revision,
      if ordinal == 5 {
        Some(2L)
      } else {
        None
      },
    )
  }
  assert_eq(mutations[5].target.namespace_name, "result_read_grant_usage")
  assert_eq(mutations[5].target.key, grant_cid)
  assert_true(unknown.validate_first_applied_commit(retained, current) is Ok(_))
  assert_true(unknown.observe_first_commit(FirstCommitUnknown))
  assert_false(unknown.observe_first_commit(FirstCommitConfirmed))
  assert_true(
    unknown.validate_first_applied_commit(retained, current)
    is Err(ChangedObservation),
  )

  let reordered = retained.copy()
  reordered[4] = @host.AppliedMutation(3L)
  reordered[5] = @host.AppliedMutation(0L)
  let holder = prepare(Some(previous))
  assert_true(
    holder.validate_first_applied_commit(reordered, current)
    is Err(ChangedObservation),
  )
  assert_true(
    holder.validate_first_applied_commit(retained, current)
    is Err(ChangedObservation),
  )
  assert_false(holder.observe_first_commit(FirstCommitConfirmed))

  let invalid = applied.copy()
  invalid[1] = @host.RetainedExactMutation(0L)
  assert_true(
    prepare(None).validate_first_applied_commit(invalid, current)
    is Err(ChangedObservation),
  )
  let missing = applied.copy()
  ignore(missing.pop())
  assert_true(
    prepare(None).validate_first_applied_commit(missing, current)
    is Err(ChangedObservation),
  )
  assert_eq(calls.val, 2)

  let revoked = prepare(None)
  assert_true(
    revoked.validate_first_applied_commit(applied, () => Err("revoked"))
    is Err(Observation("revoked")),
  )
  assert_false(revoked.observe_first_commit(FirstCommitConfirmed))
}
