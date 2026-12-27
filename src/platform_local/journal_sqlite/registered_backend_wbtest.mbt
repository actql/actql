///|
/// Run a physical operation against both installed backends. Keep the file
/// and memory stores alive across the same close and reopen boundary.
#cfg(target="js")
fn exercise_registered_connections(
  exercise : (@host_sqlite.NativeLocalJournalConnection) -> Unit raise,
) -> Unit raise {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  for backend in [registration(), @journal_memory.registration()] {
    let (db, initialize) = (backend.connect)(path, Fresh, None).unwrap()
    assert_true(initialize)
    assert_eq(
      db.durability.wire(),
      if backend.name == "memory" {
        "volatile"
      } else {
        "durable"
      },
    )
    (db.transaction_step)(BeginImmediate).result.unwrap()
    (db.catalog_initialize)().unwrap()
    (db.transaction_step)(Commit).result.unwrap()
    (db.close)().unwrap()
    let (db, initialize) = (backend.connect)(path, Existing, None).unwrap()
    assert_false(initialize)
    assert_eq(
      db.durability.wire(),
      if backend.name == "memory" {
        "volatile"
      } else {
        "durable"
      },
    )
    exercise(db)
    (db.close)().unwrap()
  }
}

///|
#cfg(target="js")
fn exercise_registered_stores(
  exercise : (@journal.Backend, String) -> Unit raise,
) -> Unit raise {
  let root = new_pager_fixture()
  defer close_pager_fixture(root)
  let path = root + "/journal.sqlite3"
  let registered = @journal.Registry::new([
    registration(),
    @journal_memory.registration(),
  ]).unwrap()
  for name in ["sqlite", "memory"] {
    let backend = registered.select({ control: name, run: name, }).unwrap()
    exercise(backend, path)
  }
}

///|
#cfg(target="js")
test "registered Journal rolls back the Control CAS with a conflicting Run insert" {
  exercise_registered_stores((backend, path) => {
    let db = backend.open(path, true, 512L).unwrap()
    let write = db.enter_store_operation(None).unwrap()
    db.begin_journal_write().unwrap()
    db.initialize_local_journal_catalog().unwrap()
    assert_eq(write.insert("control", "issued", b"0").unwrap(), 0L)
    assert_eq(write.insert("run", "a", b"original").unwrap(), 0L)
    db.commit_journal_write().unwrap()
    db.begin_journal_write().unwrap()
    assert_eq(
      write.compare_exchange("control", "issued", 0L, b"1").unwrap(),
      1L,
    )
    assert_true(write.insert("run", "a", b"foreign") is Err(Collision))
    db.rollback_journal_write().unwrap()
    db.begin_journal_write().unwrap()
    assert_eq(
      write.compare_exchange("control", "issued", 0L, b"1").unwrap(),
      1L,
    )
    assert_eq(write.insert("run", "b", b"pending").unwrap(), 0L)
    db.commit_journal_write().unwrap()
    db.close_checked().unwrap()
    let reopened = backend.open(path, false, 512L).unwrap()
    reopened.begin_deferred().unwrap()
    for
      (namespace_name, key, revision, body) in [
        ("control", "issued", 1L, b"1"),
        ("run", "a", 0L, b"original"),
        ("run", "b", 0L, b"pending"),
      ] {
      let row = reopened.read_with_body_limit(namespace_name, key, 8L).unwrap()
      assert_eq((row.revision, row.body), (revision, body))
    }
    reopened.commit().unwrap()
    reopened.close_checked().unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal scopes reservations and ordinals to the original transaction" {
  exercise_registered_connections(db => {
    let first : @host.ClientJournalPhysicalKey = {
      namespace_name: "retained",
      key: "run/a",
    }
    let other = { ..first, key: "run/b", }
    let zero : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: 0L,
      reserved_objects: 0L,
    }
    let unit : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: 4L,
      reserved_objects: 1L,
    }
    let full : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: 8L,
      reserved_objects: 2L,
    }
    (db.transaction_step)(BeginImmediate).result.unwrap()
    assert_true((db.reserve_capacity)(first, unit, full).unwrap())
    assert_false((db.reserve_capacity)(first, unit, full).unwrap())
    assert_true((db.reserve_capacity)(first, full, full) is Err(Collision))
    assert_true(
      (db.reserve_capacity)(other, full, full) is Err(CapacityExceeded),
    )
    assert_true(
      (db.grow_capacity)(SharedNamespace, first, zero, unit, full)
      is Err(Collision),
    )
    (db.grow_capacity)(SharedNamespace, first, unit, unit, full).unwrap()
    assert_true(
      (db.grow_capacity)(SharedNamespace, other, zero, unit, full)
      is Err(CapacityExceeded),
    )
    (db.grow_capacity)(PerKey, other, zero, unit, full).unwrap()
    assert_true((db.release_capacity)(first, unit) is Err(Collision))
    let amount = (db.capacity_usage)("retained").unwrap()
    assert_eq((amount.reserved_bytes, amount.reserved_objects), (12L, 3L))
    assert_eq((db.claim_ordinal)(first, 1L).unwrap(), (1L, true))
    assert_eq((db.claim_ordinal)(first, 1L).unwrap(), (1L, false))
    assert_true((db.claim_ordinal)(other, 1L) is Err(CapacityExceeded))
    (db.transaction_step)(Rollback).result.unwrap()
    (db.transaction_step)(BeginImmediate).result.unwrap()
    assert_true((db.read_capacity)(first) is Ok(None))
    assert_true((db.lookup_claim_ordinal)(first) is Ok(None))
    assert_eq((db.claim_ordinal)(other, 1L).unwrap(), (1L, true))
    assert_true((db.reserve_capacity)(first, full, full).unwrap())
    (db.transaction_step)(Commit).result.unwrap()
    (db.transaction_step)(BeginImmediate).result.unwrap()
    assert_true((db.release_capacity)(first, full).unwrap())
    assert_false((db.release_capacity)(first, full).unwrap())
    assert_eq((db.lookup_claim_ordinal)(other).unwrap(), Some(1L))
    (db.transaction_step)(Commit).result.unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal does not charge another reservation for an existing Model evidence total" {
  exercise_registered_connections(db => {
    let limit = @batch.LOCAL_SQLITE_ORDINARY_RESERVATION_LIMIT
    let unit : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: 1L,
      reserved_objects: 1L,
    }
    let maximum : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: limit.to_int64() + 1L,
      reserved_objects: limit.to_int64() + 1L,
    }
    let evidence : @host.ClientJournalPhysicalKey = {
      namespace_name: "model_evidence_custody",
      key: "store",
    }
    (db.transaction_step)(BeginImmediate).result.unwrap()
    for index in 0..<(limit - 1) {
      let key : @host.ClientJournalPhysicalKey = {
        namespace_name: "publication_payload",
        key: "holding/" + index.to_string(),
      }
      assert_true((db.reserve_capacity)(key, unit, maximum).unwrap())
    }
    assert_true((db.reserve_capacity)(evidence, unit, maximum).unwrap())
    (db.transaction_step)(Commit).result.unwrap()

    (db.transaction_step)(BeginImmediate).result.unwrap()
    let next_leaf : @host.ClientJournalPhysicalKey = {
      namespace_name: "publication_payload",
      key: "another-leaf",
    }
    assert_true(
      (db.reserve_capacity)(next_leaf, unit, maximum) is Err(CapacityExceeded),
    )
    (db.grow_capacity)(SharedNamespace, evidence, unit, unit, maximum).unwrap()
    (db.transaction_step)(Commit).result.unwrap()
    assert_true((db.read_capacity)(next_leaf) is Ok(None))
    let total = (db.capacity_usage)(evidence.namespace_name).unwrap()
    assert_eq((total.reserved_bytes, total.reserved_objects), (2L, 2L))
  })
}

///|
#cfg(target="js")
test "registered Journal verifies exact guards and returns only the funded ordered prefix" {
  exercise_registered_connections(db => {
    let target : @host.ClientJournalPhysicalKey = {
      namespace_name: "run/a",
      key: "値",
    }
    let missing = { ..target, namespace_name: "run/b", }
    let original : @host.ClientJournalPhysicalExactRow = {
      namespace_name: target.namespace_name,
      row: { key: target.key, revision: 0L, body: b"body", },
    }
    (db.transaction_step)(BeginImmediate).result.unwrap()
    (db.mutate_record)(InsertRecord, target, original.row.body, 4L).unwrap()
    |> ignore
    (db.transaction_step)(Commit).result.unwrap()
    (db.transaction_step)(BeginDeferred).result.unwrap()
    let bytes = @host.client_journal_physical_body_response_extent(3, 3L, 4L).unwrap()
    let request : @host.ClientJournalPhysicalBodyBatch = {
      exact: [original],
      targets: [
        { key: missing, max_body_bytes: 0L, },
        { key: target, max_body_bytes: 4L, },
        { key: target, max_body_bytes: 3L, },
        { key: target, max_body_bytes: 4L, },
      ],
      max_response_bytes: bytes,
    }
    let changed = { ..original, row: { ..original.row, body: b"same", }, }
    assert_true(
      (db.read_body_batch)({ ..request, exact: [changed], })
      is Ok(ExactRowsChanged),
    )
    assert_true(
      (db.read_body_batch)({ ..request, max_response_bytes: bytes - 1L, })
      is Ok(ResponseTooSmall(needed)) &&
      needed == bytes,
    )
    guard (db.read_body_batch)(request) is Ok(BodyRows(rows)) else {
      fail("Expected funded prefix")
    }
    assert_eq(rows.length(), 3)
    assert_true(rows[0] is Ok(None))
    assert_true(
      rows[1] is Ok(Some(row)) &&
      row.key == target.key &&
      row.revision == 0L &&
      row.body == b"body",
    )
    assert_true(rows[2] is Err(BodyTooLarge))
    (db.transaction_step)(Commit).result.unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal skips only retired result owners on a recovery scan" {
  exercise_registered_connections(db => {
    let key : @host.ClientJournalPhysicalKey = {
      namespace_name: "effect_result_payload_owner",
      key: "aa",
    }
    let later = { ..key, key: "b", }
    let scan = @host.ReadAfter({ ..key, key: "", })
    (db.transaction_step)(BeginImmediate).result.unwrap()
    (db.mutate_record)(InsertRecord, key, b"active!", 7L).unwrap() |> ignore
    (db.mutate_record)(InsertRecord, later, b"retired", 7L).unwrap() |> ignore
    let header = (db.observe_header)(scan).unwrap().unwrap()
    assert_eq(header.key, "aa")
    (db.mutate_record)(ReplaceRecord(0L), key, b"retired", 7L).unwrap()
    |> ignore
    assert_true((db.read_exact_body)(scan, header) is Err(Collision))
    assert_eq((db.read_row)(scan, 7L, false).unwrap().unwrap().key, "aa")
    assert_eq((db.read_row)(scan, 7L, true).unwrap().unwrap().key, "b")
    assert_eq(
      (db.read_row)(ReadKey(key), 7L, true).unwrap().unwrap().revision,
      1L,
    )
    (db.transaction_step)(Rollback).result.unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal never crosses Run namespace or authority when locating observation custody" {
  exercise_registered_connections(db => {
    let key : @host_sqlite.NativeJournalObservationKey = {
      namespace_id: "scope/a",
      authority_scope_cid: "sha256:" + "a".repeat(64),
      definition_cid: "sha256:" + "b".repeat(64),
    }
    let other = { ..key, namespace_id: "scope/b", }
    let foreign = { ..key, authority_scope_cid: "sha256:" + "c".repeat(64), }
    let definition : Json = {
      "scope_id": Json::string(key.namespace_id),
      "run_definition_cid": Json::string(key.definition_cid),
    }
    let run : Json = {
      "run_definition": Json::string(definition.stringify()),
      "request": "request-a",
    }
    let body = @utf8.encode(run.stringify())
    let row : @host.ClientJournalPhysicalKey = {
      namespace_name: "client_runs",
      key: "run/a",
    }
    let budget : @host_sqlite.NativeJournalObservationBudget = {
      request_id: "request-a",
      scope: "local",
      revision: "6",
      context: None,
      records: 0L,
      bytes: 0L,
      owner_fact: None,
    }
    let ports = db.observation
    (db.transaction_step)(BeginImmediate).result.unwrap()
    assert_true((ports.format_current)())
    (db.mutate_record)(InsertRecord, row, body, 512L).unwrap() |> ignore
    assert_true(
      (db.mutate_record)(InsertRecord, { ..row, key: "run/b", }, body, 512L)
      is Err(_),
    )
    assert_eq(
      (db.find_run_definition_key)(key.definition_cid).unwrap(),
      Some("run/a"),
    )
    assert_eq((ports.request_wire)(key).unwrap(), Some("request-a"))
    assert_eq(
      (ports.definition_wire)(key).unwrap(),
      Some(definition.stringify()),
    )
    assert_eq((ports.request_wire)(other).unwrap(), None)
    assert_eq((ports.definition_wire)(other).unwrap(), None)
    assert_true((ports.insert)(key, budget, 1).unwrap())
    assert_false((ports.insert)(other, budget, 1).unwrap())
    for denied in [other, foreign] {
      assert_true((ports.read)(denied) is Ok(None))
      assert_false((ports.charge)(denied, 9L, None).unwrap())
    }
    assert_true((ports.charge)(key, 13L, Some("owned")).unwrap())
    (db.transaction_step)(Commit).result.unwrap()
    (db.transaction_step)(BeginImmediate).result.unwrap()
    let saved = (ports.read)(key).unwrap().unwrap()
    assert_eq(
      (saved.records, saved.bytes, saved.owner_fact),
      (1L, 13L, Some("owned")),
    )
    (db.transaction_step)(Rollback).result.unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal scopes read evidence and reverts its usage with the Write" {
  exercise_registered_connections(db => {
    let scope = "sha256:" + "1".repeat(64)
    let request : Json = { "logical_request_scope_cid": Json::string(scope) }
    let wire = request.stringify()
    let evidence : Json = {
      "authorization_context": "original",
      "data_ceiling": "limit",
      "egress_admission": "approved",
      "request": Json::string(wire),
    }
    let body = @utf8.encode(evidence.stringify())
    let record : @host.ClientJournalPhysicalKey = {
      namespace_name: "client_local_read_evidence",
      key: "request/1",
    }
    let maximum : @host.ClientJournalPhysicalInventory = {
      rows: 1L,
      body_bytes: body.length().to_int64(),
    }
    (db.transaction_step)(BeginImmediate).result.unwrap()
    (db.mutate_record)(InsertRecord, record, body, maximum.body_bytes).unwrap()
    |> ignore
    for (publication, name) in [(false, wire), (true, scope)] {
      let cost = (db.observe_evidence_usage)(publication, name, maximum).unwrap()
      assert_eq((cost.rows, cost.body_bytes), (1L, maximum.body_bytes))
      assert_true(
        (db.observe_evidence_usage)(publication, name, {
          ..maximum,
          body_bytes: maximum.body_bytes - 1L,
        })
        is Err(CapacityExceeded),
      )
    }
    assert_eq(
      (db.observe_evidence_usage)(true, "sha256:" + "2".repeat(64), maximum).unwrap().rows,
      0L,
    )
    (db.transaction_step)(Rollback).result.unwrap()
    (db.transaction_step)(BeginImmediate).result.unwrap()
    assert_eq(
      (db.observe_evidence_usage)(true, scope, maximum).unwrap().rows,
      0L,
    )
    (db.transaction_step)(Commit).result.unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal validates submitted-name custody and rolls back the retained count" {
  exercise_registered_connections(db => {
    let custody : @host.ClientJournalPhysicalKey = {
      namespace_name: "client_submission_name_custody",
      key: "retained",
    }
    let name : @host.ClientJournalPhysicalKey = {
      namespace_name: @batch.SUBMISSION_NAMES_NAMESPACE,
      key: "one",
    }
    (db.transaction_step)(BeginImmediate).result.unwrap()
    assert_eq((db.observe_schema)(SubmittedNameSchema).unwrap(), 1)
    assert_true((db.mutate_record)(InsertRecord, name, b"x", 1L) is Err(_))
    (db.mutate_record)(InsertRecord, custody, b"0", 1L).unwrap() |> ignore
    (db.mutate_record)(InsertRecord, name, b"x", 1L).unwrap() |> ignore
    let saved = (db.read_row)(ReadKey(custody), 1L, false).unwrap().unwrap()
    assert_eq((saved.revision, saved.body), (1L, b"1"))
    assert_eq((db.submitted_name_census)().unwrap(), 1L)
    (db.transaction_step)(Commit).result.unwrap()
    (db.transaction_step)(BeginImmediate).result.unwrap()
    (db.mutate_record)(RemoveRecord(0L), name, b"x", 1L).unwrap() |> ignore
    assert_eq((db.submitted_name_census)().unwrap(), 0L)
    (db.mutate_record)(InsertRecord, { ..custody, key: "foreign", }, b"x", 1L).unwrap()
    |> ignore
    assert_true((db.observe_schema)(SubmittedNameSchema) is Err(Physical(_)))
    (db.transaction_step)(Rollback).result.unwrap()
    (db.transaction_step)(BeginDeferred).result.unwrap()
    assert_eq((db.observe_schema)(SubmittedNameSchema).unwrap(), 1)
    let current = (db.read_row)(ReadKey(custody), 1L, false).unwrap().unwrap()
    assert_eq((current.revision, current.body), (1L, b"1"))
    assert_eq((db.submitted_name_census)().unwrap(), 1L)
    (db.transaction_step)(Commit).result.unwrap()
  })
}

///|
#cfg(target="js")
test "registered Journal preserves Sample request scope and Run definition across reopen" {
  exercise_registered_stores((backend, path) => {
    let first = "sha256:" + "1".repeat(64)
    let second = "sha256:" + "2".repeat(64)
    let generation = "sha256:" + "3".repeat(64)
    let reference = "sha256:" + "4".repeat(64)
    let port = "sha256:" + "5".repeat(64)
    let definition = "sha256:" + "8".repeat(64)
    let start : @host.ClientRelationSampleStart = {
      run_definition_cid: definition,
      authority_scope_cid: "sha256:" + "9".repeat(64),
      submitted_intent_cid: "sha256:" + "a".repeat(64),
      control_admission_cid: "sha256:" + "b".repeat(64),
      resolved_profile_cid: "sha256:" + "c".repeat(64),
      namespace_id: "local",
      start_revision: 5,
    }
    let started = @host.encode_client_relation_sample_start(start).unwrap()
    let starts = @host.CLIENT_RELATION_SAMPLE_STARTS
    let samples = @host.CLIENT_RELATION_SAMPLE_ADOPTIONS
    let db = backend.open(path, true, 512L).unwrap()
    let write = db.enter_store_operation(None).unwrap()
    db.begin_journal_write().unwrap()
    db.initialize_local_journal_catalog().unwrap()
    for scope in [first, second] {
      assert_eq(write.insert(starts, scope, started).unwrap(), 0L)
    }
    db.commit_journal_write().unwrap()
    // Both requests use the same definition, generation, port and Sample.
    let adoption : @host.ClientRelationSampleAdoption = {
      run_definition_cid: definition,
      sample_ref_cid: reference,
      output_port_id: port,
      source_generation_cid: generation,
      original_capture_cid: "sha256:" + "6".repeat(64),
      emission_provenance_cid: "sha256:" + "7".repeat(64),
      expires_at: 1L,
      journal_receipt_ordinal: 1L,
      run_receipt_ordinal: 1L,
    }
    for (scope, ordinal) in [(first, 1L), (second, 2L)] {
      db.begin_journal_write().unwrap()
      let body = @host.encode_client_relation_sample_adoption(
        { ..adoption, journal_receipt_ordinal: ordinal, },
        b"receipt",
        Some({
          source_generation: b"G",
          capture: b"C",
          emission: b"E",
          reference: b"F",
          relation: b"R",
        }),
      ).unwrap()
      let key = scope + "/" + reference
      assert_eq(
        db.sample_append_position(scope, generation).unwrap(),
        (ordinal - 1L, 0L),
      )
      assert_true(write.insert(samples, key, body) is Ok(0L))
      assert_true(
        db.sample_append_position(scope, generation) is Err(Collision),
      )
      assert_eq(db.sample_port_keys(scope, port).unwrap(), [key])
      if scope == first {
        db.commit_journal_write().unwrap()
      } else {
        db.rollback_journal_write().unwrap()
      }
    }
    db.close_checked().unwrap()
    let reopened = backend.open(path, false, 512L).unwrap()
    reopened.begin_deferred().unwrap()
    let original = reopened.read_with_body_limit(starts, first, 512L).unwrap()
    assert_true(
      @host.decode_client_relation_sample_start(original.body) == Some(start),
    )
    let key = first + "/" + reference
    assert_eq(reopened.sample_port_keys(first, port).unwrap(), [key])
    let saved = reopened.read_with_body_limit(samples, key, 512L).unwrap()
    let prefix = @host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES
    let header = @host.decode_client_relation_sample_adoption_header(
      saved.body[:prefix],
      saved.body.length().to_int64(),
    ).unwrap()
    assert_true(header.adoption == adoption)
    assert_eq(saved.body[prefix:].to_owned(), b"receiptGCEFR")
    for absent in [second, definition] {
      assert_eq(reopened.sample_port_keys(absent, port).unwrap(), [])
      assert_true(
        reopened.read_with_body_limit(samples, absent + "/" + reference, 512L)
        is Err(NotFound),
      )
    }
    assert_true(
      reopened.read_with_body_limit(samples, first + "/" + generation, 512L)
      is Err(NotFound),
    )
    reopened.commit().unwrap()
    reopened.begin_immediate().unwrap()
    assert_eq(
      reopened.sample_append_position(second, generation).unwrap(),
      (1L, 0L),
    )
    assert_eq(
      reopened.sample_append_position(first, reference).unwrap(),
      (1L, 1L),
    )
    reopened.commit().unwrap()
    reopened.close_checked().unwrap()
  })
}
