///|
priv struct CommitReadFixture {
  preparation : @run_publication.PublicationCommitPreparation
  originals : Array[@run_publication.PublicationContract]
}

///|
/// Actual Receipt/Captured Run and full Result dependencies, rather than the
/// deliberately incomplete reference-only commit_cursor_fixture.
fn commit_read_fixture(
  row_count~ : Int32 = 1,
  json_value~ : String? = None,
) -> CommitReadFixture {
  let (row, schema, schema_cid) = match json_value {
    None =>
      (
        "{\"value\":7}", "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}",
        "sha256:98fbcb0aa0d1065cf0b027b6390716452941ac4723d0b2cadfce3476280683db",
      )
    Some(value) => {
      let schema = "{\"value\":{\"nullable\":false,\"type\":\"json\"}}"
      (
        "{\"value\":{\"$json\":" + value + "}}",
        schema,
        "sha256:" + @sha.hex(@utf8.encode(schema)),
      )
    }
  }
  let rows = "[" + (row + ",").repeat(row_count - 1) + row + "]"
  let logical = if row_count == 1 && json_value is None {
    None
  } else {
    let relation = "{\"sort\":\"relation\",\"value\":" + rows + "}"
    Some("sha256:" + @sha.hex(@utf8.encode(relation)))
  }
  // Independently hashed canonical literal schema, not issuer output.
  let chain = captured_run_test_chain(
    row_count~,
    logical_cid=logical,
    schema_cid~,
  )
  let capture_extent = if row_count == 1 {
    65536
  } else {
    rows.length() + 65536
  }
  let capture_nodes = if row_count == 1 { 4096 } else { capture_extent }
  let snapshot = @run_publication.admit_captured_result_snapshot(
    chain.definition,
    chain.artifact,
    rows,
    ["value"],
    capture_extent,
    capture_nodes,
    32,
  ).unwrap()
  let captured = @run_publication.issue_effect_free_captured_run(
    chain.run,
    chain.invocation,
    [chain.definition],
    [chain.artifact],
    chain.manifest,
    chain.receipt,
    [snapshot],
    [],
    chain.authoring,
    [],
    capture_extent,
    capture_nodes,
    32,
  ).unwrap()
  let derivation = @run_publication.result_ordering_derivation_contract(
    chain.evidence,
  )
  let ordering = @run_publication.result_ordering_evidence_contract(
    chain.evidence,
  )
  let payload_bytes = @utf8.encode(rows)
  let binding = @run_publication.issue_durable_result_binding(
    chain.run,
    chain.definition,
    chain.invocation,
    chain.artifact,
    ordering,
    chain.retention,
    ordering_test_cid("1"),
    ["value"],
    schema,
    ordering_test_cid("2"),
    ordering_test_cid("3"),
    row_count.to_int64(),
    payload_bytes.length().to_int64(),
    @sha.hex(payload_bytes),
    65536,
    4096,
    32,
  ).unwrap()
  let request = @run_publication.issue_publication_request(
    chain.run,
    [chain.definition],
    "local",
    ordering_test_cid("3"),
    ordering_test_cid("4"),
    ordering_test_cid("5"),
    "2026-09-18T00:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let attempt = @run_publication.issue_publication_attempt(
    request,
    chain.run,
    "attempt",
    ordering_test_cid("6"),
    None,
    "2026-09-18T00:00:01.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let index_entry = @run_publication.issue_public_index_entry(
    chain.run,
    chain.invocation,
    chain.manifest,
    chain.receipt,
    captured,
    [binding],
    request,
    attempt,
    "2026-09-18T00:00:02.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  {
    preparation: @run_publication.start_effect_free_publication_commit_check(
      chain.run,
      chain.invocation,
      [chain.definition],
      [chain.artifact],
      [derivation],
      [ordering],
      [chain.retention],
      [binding],
      chain.manifest,
      chain.receipt,
      captured,
      request,
      attempt,
      index_entry,
      capture_extent,
      capture_nodes,
      32,
      32768,
    ),
    originals: [
      chain.run,
      chain.invocation,
      chain.manifest,
      chain.receipt,
      captured,
      request,
      attempt,
      index_entry,
      chain.definition,
      chain.artifact,
      derivation,
      ordering,
      chain.retention,
      binding,
    ],
  }
}

///|
fn commit_read_complete(
  preparation : @run_publication.PublicationCommitPreparation,
  quantum : Int32,
) -> Int32 raise {
  let mut work = 0
  for _ in 0..<500000 {
    let (done, used) = preparation.advance(quantum).unwrap()
    assert_true(used <= quantum)
    work += used
    if done {
      return work
    }
    assert_true(used > 0)
  }
  abort("Commit preparation exceeded the finite fixture work bound")
}

///|
test "commit read view projects original full chain with quantum independent work" {
  let mut expected_work = None
  for quantum in [1, 7, 64] {
    let fixture = commit_read_fixture()
    let work = commit_read_complete(fixture.preparation, quantum)
    match expected_work {
      Some(expected) => assert_eq(work, expected)
      None => expected_work = Some(work)
    }
    let view = fixture.preparation.finish_view().unwrap()
    assert_eq(fixture.preparation.view_count(view).unwrap(), 14)
    let expected_names = [
      "run_definition", "run_invocation", "result_manifest", "run_receipt", "captured_run",
      "publication_request", "publication_attempt", "public_index_entry", "result_definition",
      "result_artifact", "derivation_evidence", "ordering_evidence", "result_retention_policy",
      "durable_result_binding",
    ]
    for ordinal in 0..<14 {
      let contract = fixture.preparation.view_contract(view, ordinal).unwrap()
      assert_true(physical_equal(contract, fixture.originals[ordinal]))
      assert_eq(
        @run_publication.publication_contract_name(contract),
        expected_names[ordinal],
      )
      assert_eq(
        @run_publication.publication_contract_json(contract),
        @run_publication.publication_contract_json(fixture.originals[ordinal]),
      )
    }
    assert_true(
      fixture.preparation.view_contract(view, -1) is Err(CommitEncoding),
    )
    assert_true(
      fixture.preparation.view_contract(view, 14) is Err(CommitEncoding),
    )
    assert_true(fixture.preparation.finish() is Err(CommitEncoding))
    assert_true(fixture.preparation.finish_view() is Err(CommitEncoding))
    assert_true(fixture.preparation.advance(1) is Err(CommitEncoding))
    fixture.preparation.release_view(view).unwrap()
    fixture.preparation.release_view(view).unwrap()
    assert_true(fixture.preparation.view_count(view) is Err(CommitEncoding))
    assert_true(
      fixture.preparation.view_contract(view, 0) is Err(CommitEncoding),
    )
  }
}

///|
test "commit read view refuses unfinished and cancelled checks" {
  let fixture = commit_read_fixture()
  assert_true(fixture.preparation.finish_view() is Err(CommitEncoding))
  assert_true(fixture.preparation.finish() is Err(CommitEncoding))
  fixture.preparation.advance(1).unwrap() |> ignore
  assert_true(fixture.preparation.finish_view() is Err(CommitEncoding))
  fixture.preparation.cancel()
  fixture.preparation.cancel()
  assert_true(fixture.preparation.finish_view() is Err(CommitEncoding))
  assert_true(fixture.preparation.advance(1) is Err(CommitEncoding))
}

///|
test "commit read view cancellation refuses reads until original cleanup releases it" {
  let fixture = commit_read_fixture()
  commit_read_complete(fixture.preparation, 64) |> ignore
  let view = fixture.preparation.finish_view().unwrap()
  let index_entry = fixture.originals[7]
  let original_wire = @run_publication.publication_contract_json(index_entry)
  fixture.preparation.cancel()
  fixture.preparation.cancel()
  assert_true(fixture.preparation.view_count(view) is Err(CommitEncoding))
  assert_true(fixture.preparation.view_contract(view, 7) is Err(CommitEncoding))
  assert_eq(
    @run_publication.publication_contract_json(index_entry),
    original_wire,
  )
  fixture.preparation.release_view(view).unwrap()
  assert_true(fixture.preparation.finish_view() is Err(CommitEncoding))
}

///|
test "commit read view rejects another cursor despite identical original contracts" {
  let first = commit_read_fixture()
  let second = commit_read_fixture()
  commit_read_complete(first.preparation, 64) |> ignore
  commit_read_complete(second.preparation, 64) |> ignore
  let first_view = first.preparation.finish_view().unwrap()
  let second_view = second.preparation.finish_view().unwrap()
  assert_true(second.preparation.view_count(first_view) is Err(CommitEncoding))
  assert_true(
    second.preparation.view_contract(first_view, 7) is Err(CommitEncoding),
  )
  assert_true(
    second.preparation.release_view(first_view) is Err(CommitEncoding),
  )
  assert_eq(first.preparation.view_count(first_view).unwrap(), 14)
  assert_eq(second.preparation.view_count(second_view).unwrap(), 14)
  first.preparation.release_view(first_view).unwrap()
  second.preparation.release_view(second_view).unwrap()
}

///|
test "legacy commit finish releases validation without yielding Store authority" {
  let fixture = commit_read_fixture()
  commit_read_complete(fixture.preparation, 7) |> ignore
  fixture.preparation.finish().unwrap()
  assert_true(fixture.preparation.finish_view() is Err(CommitEncoding))
  assert_true(fixture.preparation.advance(1) is Err(CommitEncoding))
}

///|
test "canonical Publication Store emits validated metadata and its exclusive index last" {
  let fixture = commit_read_fixture()
  let original = fixture.preparation
  while !original.advance(32).unwrap().0 {
    ()
  }
  let view = original.finish_view().unwrap()
  let schema = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let expected = original.view_count(view).unwrap()
  let entries : Array[(String, String, Bytes, Bool)] = []
  fn accept(
    kind : @run_publication.PublicationStoreWindowKind,
    key : String,
    body : Bytes,
  ) -> Result[Unit, @run_publication.PublicationCommitIssue] {
    entries.push(
      (
        kind.namespace_name(),
        key,
        body,
        kind is @run_publication.ScopeIndexPointer,
      ),
    )
    Ok(())
  }
  assert_true(
    original.prepare_store_commit_rows(view, [], 65536, 4096, 32)
    is Err(CommitReferenceMismatch("store.schemas")),
  )
  assert_true(
    original.prepare_store_commit_rows(view, ["{}"], 65536, 4096, 32)
    is Err(CommitReferenceMismatch("store.schema")),
  )
  assert_true(
    original.prepare_store_commit_rows(view, [schema], 65536, 1, 32)
    is Err(CommitReferenceMismatch("store.schema")),
  )
  let schema_input = [schema]
  let rows = original
    .prepare_store_commit_rows(view, schema_input, 65536, 4096, 32)
    .unwrap()
  schema_input[0] = "{}"
  rows.visit(issue => issue, accept).unwrap()
  assert_eq(entries.length(), expected + 2)
  for ordinal in 0..<expected {
    let contract = original.view_contract(view, ordinal).unwrap()
    assert_eq(
      entries[ordinal],
      (
        @run_publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        @run_publication.publication_contract_identity(contract),
        @utf8.encode(@run_publication.publication_contract_json(contract)),
        false,
      ),
    )
  }
  assert_eq(
    entries[expected].0,
    @run_publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
  )
  assert_eq(entries[expected].2, @utf8.encode(schema))
  assert_false(entries[expected].3)
  let (key, body) = @run_publication.publication_store_index_row(
    original.view_contract(view, 7).unwrap(),
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    entries[expected + 1],
    (@run_publication.PUBLICATION_STORE_INDEX_NAMESPACE, key, body, true),
  )
  let written = entries.copy()
  entries.clear()
  rows.visit(issue => issue, accept).unwrap()
  assert_eq(entries, written)
  entries.clear()
  assert_true(
    rows.visit(issue => issue, (kind, key, body) => {
      if kind is @run_publication.ResultSchemaWire {
        Err(CommitReferenceMismatch("store.schema"))
      } else {
        accept(kind, key, body)
      }
    })
    is Err(_),
  )
  assert_eq(entries.length(), expected)
  original.release_view(view).unwrap()
  assert_true(rows.visit(issue => issue, accept) is Err(_))
  assert_eq(entries.length(), expected)
}

///|
fn committed_model_test_limits() -> @run_publication.CommittedPublicationLimits {
  { wire_bytes: 65536, nodes: 4096, depth: 32, }
}

///|
test "private result keys preserve the exact selected tuple" {
  let index_cid = ordering_test_cid("a")
  let limits = committed_model_test_limits()
  assert_eq(
    @run_publication.committed_result_record_key(index_cid, "answer", limits).unwrap(),
    "ec22c23897f9d1fab469b48822423353f3f9ece03620bad2aff4ac6c69df8e81",
  )
  assert_eq(
    @run_publication.committed_result_record_key(index_cid, "e\u{0301}", limits).unwrap(),
    "e84ded4b84c74ef5302c237fb7c2a7eaedacab6b80e5080982701be3b0710313",
  )
  assert_eq(
    @run_publication.committed_result_record_key(index_cid, "é", limits).unwrap(),
    "39ddc2219383d89a2ff67d1936faff4f708505a6440b21e02822e63eb93a30f4",
  )
  assert_true(
    @run_publication.committed_result_record_key(index_cid, "answer", {
      ..limits,
      wire_bytes: 8,
    })
    is Err(CommittedPublicationBounds),
  )
}

///|
test "private head and selected Result match the live commit and preserve issued wires" {
  let fixture = commit_read_fixture()
  let original = fixture.preparation
  commit_read_complete(original, 32) |> ignore
  let view = original.finish_view().unwrap()
  let schema = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let schema_bytes = @utf8.encode(schema)
  let limits = committed_model_test_limits()
  let request = @run_publication.project_publication_request_context(
    fixture.originals[5],
  ).unwrap()
  let context = ordering_test_cid("f")
  let plan = original
    .prepare_store_commit_rows_from_fixed_schemas(
      view,
      [schema],
      65536,
      4096,
      32,
    )
    .unwrap()
    .prepare_committed_publication(request, context, limits)
    .unwrap()
  let head_namespace = @run_publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let result_namespace = @run_publication.COMMITTED_RESULT_RECORD_NAMESPACE
  let rows : Map[(String, String), Bytes] = Map([])
  let heads : Array[(String, Bytes)] = []
  let records : Array[(String, Bytes)] = []
  plan
  .visit_store_rows(issue => issue, (namespace_name, key, data) => {
    if !heads.is_empty() {
      return Err(CommittedPublicationOriginal)
    }
    rows[(namespace_name, key)] = data
    if namespace_name == result_namespace {
      records.push((key, data))
    }
    if namespace_name == head_namespace {
      if records.length() != 1 {
        return Err(CommittedPublicationOriginal)
      }
      heads.push((key, data))
    }
    Ok(())
  })
  .unwrap()
  let index = fixture.originals[7]
  let manifest = fixture.originals[2]
  let index_cid = @run_publication.publication_contract_identity(index)
  let (written_key, record) = records[0]
  let (head_key, head) = heads[0]
  assert_eq(plan.head_row(), (head_key, head))
  let existing = Ref(0)
  let index_conflict = @run_publication.CommittedPublicationWire
  assert_true(
    plan.apply(issue => issue, index_conflict, (_, _, _) => Ok(false), (
      namespace_name,
      key,
      body,
    ) => {
      if namespace_name == head_namespace ||
        rows.get((namespace_name, key)) != Some(body) {
        return Err(CommittedPublicationOriginal)
      }
      existing.val += 1
      Ok(())
    })
    is Err(CommittedPublicationWire),
  )
  assert_eq(existing.val, rows.length() - 1)
  let writes = Ref(0)
  let staged : Map[(String, String), Bytes] = Map([])
  let acknowledged = plan.commit(
    issue => issue,
    index_conflict,
    stage => {
      writes.val += 1
      stage(
        (namespace_name, key, body) => {
          let selected = (namespace_name, key)
          guard !staged.contains(selected) else {
            return Err(CommittedPublicationOriginal)
          }
          staged[selected] = body
          Ok(true)
        },
        (_, _, _) => abort("a new publication has no retained originals"),
      ).unwrap()
      Committed(CommitReported)
    },
    _ => {
      abort("an acknowledged publication must not borrow a confirmation Read")
    },
  )
  assert_true(acknowledged is Ok(CommitReported))
  assert_eq(writes.val, 1)
  assert_eq(staged, rows)
  for missing_result in [false, true] {
    let acknowledgement = plan.commit(
      issue => issue,
      index_conflict,
      stage => {
        stage((_, _, _) => Ok(true), (_, _, _) => abort("unexpected collision")).unwrap()
        Unknown(@run_publication.CommittedPublicationBounds)
      },
      confirm => {
        confirm((namespace_name, key, body) => {
          if (missing_result && namespace_name == result_namespace) ||
            rows.get((namespace_name, key)) != Some(body) {
            Err(CommittedPublicationOriginal)
          } else {
            Ok(())
          }
        })
      },
    )
    if missing_result {
      assert_true(acknowledgement is Err(CommittedPublicationBounds))
    } else {
      assert_true(acknowledgement is Ok(CommitRecovered))
    }
  }
  assert_eq(
    head_key,
    @run_publication.publication_index_storage_key(index, 65536, 4096, 32).unwrap(),
  )
  assert_eq(
    written_key,
    @run_publication.committed_result_record_key(index_cid, "answer", limits).unwrap(),
  )
  assert_eq(
    @run_publication.decode_committed_publication_head(head, limits)
    .unwrap()
    .encode(limits)
    .unwrap(),
    head,
  )
  assert_eq(
    @run_publication.decode_committed_result_record(record, limits)
    .unwrap()
    .encode(limits)
    .unwrap(),
    record,
  )
  assert_true(
    @run_publication.decode_committed_publication_head(
      @utf8.encode(" " + @utf8.decode(head)),
      limits,
    )
    is Err(CommittedPublicationWire),
  )
  assert_true(
    @run_publication.decode_committed_result_record(record, {
      ..limits,
      wire_bytes: record.length() - 1,
    })
    is Err(CommittedPublicationBounds),
  )
  assert_true(
    @run_publication.decode_committed_result_record(record, {
      ..limits,
      nodes: 2,
    })
    is Err(CommittedPublicationBounds),
  )
  assert_true(
    @run_publication.decode_committed_result_record(
      @utf8.encode(
        @utf8.decode(record).replace(
          old="effective_retention_policy_cid",
          new="unrecognized_retention_policy_cid",
        ),
      ),
      limits,
    )
    is Err(CommittedPublicationRetention),
  )
  let read = (namespace_name, key, limit) => {
    let original = rows.get((namespace_name, key))
    if original is Some(bytes) && bytes.length().to_int64() == limit {
      Ok(original)
    } else {
      Err(@run_publication.CommittedPublicationBounds)
    }
  }
  assert_true(
    original.admit_stored_publication(
      view,
      request,
      context,
      limits,
      issue => issue,
      (namespace_name, key, limit) => {
        if namespace_name == result_namespace {
          Ok(None)
        } else {
          read(namespace_name, key, limit)
        }
      },
    )
    is Err(CommittedPublicationOriginal),
  )
  assert_true(
    original.admit_stored_publication(
      view,
      request,
      context,
      limits,
      issue => issue,
      (namespace_name, key, limit) => {
        if namespace_name == head_namespace {
          Ok(Some(b"[]"))
        } else {
          read(namespace_name, key, limit)
        }
      },
    )
    is Err(CommittedPublicationOriginal),
  )
  let admitted = original
    .admit_stored_publication(
      view,
      request,
      context,
      limits,
      issue => issue,
      read,
    )
    .unwrap()
  original.release_view(view).unwrap()
  assert_true(
    original.admit_stored_publication(
      view,
      request,
      context,
      limits,
      issue => issue,
      read,
    )
    is Err(CommittedPublicationValidation(CommitEncoding)),
  )
  let head = @run_publication.decode_committed_publication_head(head, limits).unwrap()
  assert_eq(head.index_cid(), index_cid)
  let read_audit = (namespace_name, key) => {
    if namespace_name == @run_publication.PUBLICATION_STORE_CONTRACT_NAMESPACE {
      Ok(rows.get((namespace_name, key)))
    } else {
      Err(1)
    }
  }
  let listed_keys = []
  let names = @run_publication.read_committed_publication_result_names(
    head,
    (namespace_name, key) => {
      listed_keys.push(key)
      read_audit(namespace_name, key)
    },
    limits,
  ).unwrap()
  assert_eq(names, ["answer"])
  assert_eq(listed_keys, [
    index_cid,
    @run_publication.publication_contract_identity(manifest),
  ])
  assert_true(
    @run_publication.read_committed_publication_result_names(
      head,
      (namespace_name, key) => {
        if key == index_cid {
          Ok(None)
        } else {
          read_audit(namespace_name, key)
        }
      },
      limits,
    )
    is Err(Missing(_)),
  )
  let retained = fixture.originals[12]
  head
  .check_retained_metadata(
    request, context, retained, "2026-09-18T00:00:02.000Z",
  )
  .unwrap()
  assert_true(
    head.check_retained_metadata(
      request, context, retained, "2027-09-18T00:00:00.000Z",
    )
    is Err(CommittedPublicationRetention),
  )
  assert_true(
    head.check_retained_metadata(
      request,
      ordering_test_cid("9"),
      retained,
      "2026-09-18T00:00:02.000Z",
    )
    is Err(CommittedPublicationOriginal),
  )
  let mut manifest_reads = 0
  @run_publication.confirm_undeclared_committed_result(
    head,
    "other",
    (namespace_name, key) => {
      manifest_reads += 1
      if key == @run_publication.publication_contract_identity(manifest) {
        read_audit(namespace_name, key)
      } else {
        Err(2)
      }
    },
    limits,
  ).unwrap()
  assert_eq(manifest_reads, 1)
  assert_true(
    @run_publication.confirm_undeclared_committed_result(
      head, "answer", read_audit, limits,
    )
    is Err(References),
  )
  assert_true(
    @run_publication.confirm_undeclared_committed_result(
      head,
      "other",
      fn(_, _) -> Result[Bytes?, Int32] { Ok(None) },
      limits,
    )
    is Err(Missing(_)),
  )
  assert_true(
    @run_publication.confirm_undeclared_committed_result(
      head,
      "other",
      fn(_, _) -> Result[Bytes?, Int32] { Ok(Some(b"{}")) },
      limits,
    )
    is Err(Contract(_)),
  )
  let raw = heads[0].1
  let zero = @utf8.encode(@utf8.decode(raw).replace(old=",1]", new=",0]"))
  assert_true(
    @run_publication.decode_committed_publication_head(zero, limits)
    is Err(CommittedPublicationWire),
  )
  let audit_head = @run_publication.decode_committed_publication_head(
    zero,
    limits,
    effect_audit=true,
  ).unwrap()
  assert_false(audit_head.has_results())
  assert_true(
    @run_publication.read_committed_publication_result_names(
      audit_head, read_audit, limits,
    )
    is Err(References),
  )
  assert_true(
    @run_publication.read_committed_publication(
      audit_head,
      zero.length(),
      request,
      fn(_, _) -> Result[Bytes?, Int32] {
        abort(
          "an Effect Preview is required before reading zero-result originals",
        )
      },
      () => Ok(()),
      24,
      1048576,
      limits,
      32768,
    )
    is Err(References),
  )
  let reopened = @run_publication.read_committed_publication(
    head,
    raw.length(),
    request,
    (namespace_name, key) => {
      if key == head.request_cid() {
        Err(2)
      } else {
        read_audit(namespace_name, key)
      }
    },
    () => Ok(()),
    24,
    1048576,
    limits,
    32768,
    original_request=Some(fixture.originals[5]),
  ).unwrap()
  commit_read_complete(reopened, 32) |> ignore
  let reopened_view = reopened.finish_view().unwrap()
  reopened
  .admit_stored_publication(
    reopened_view,
    request,
    context,
    limits,
    issue => issue,
    read,
  )
  .unwrap()
  |> ignore
  reopened.release_view(reopened_view).unwrap()
  assert_true(
    @run_publication.read_committed_publication(
      head,
      raw.length(),
      { ..request, publication_request_cid: ordering_test_cid("9"), },
      read_audit,
      () => Ok(()),
      24,
      1048576,
      limits,
      32768,
    )
    is Err(References),
  )
  let body = record
  let record = @run_publication.decode_committed_result_record(body, limits).unwrap()
  let selected_reads : Array[String] = []
  let selected_read = (namespace_name, key) => {
    selected_reads.push(key)
    read_audit(namespace_name, key).map_err(_ => {
      @run_publication.CommittedPublicationOriginal
    })
  }
  let stored_selection = @run_publication.select_stored_committed_result(
    head,
    request,
    context,
    "answer",
    body,
    selected_read,
    key => {
      Ok(rows.get((@run_publication.PUBLICATION_STORE_SCHEMA_NAMESPACE, key)))
    },
    limits,
    issue => issue,
  ).unwrap()
  assert_eq(
    stored_selection.payload_deletion_due("2026-09-18T01:59:59.999Z"),
    Ok(false),
  )
  assert_eq(
    stored_selection.payload_deletion_due("2026-09-18T02:00:00.000Z"),
    Ok(true),
  )
  assert_true(stored_selection.metadata_retained_at("2026-09-18T02:00:00.000Z"))
  assert_true(stored_selection.payload_deletion_due("invalid clock") is Err(_))
  let retained_for_run = @run_publication.issue_result_retention_for_data_policy(
    retained,
    ordering_test_cid("9"),
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
  ).unwrap()
  assert_false(physical_equal(retained, retained_for_run))
  assert_true(stored_selection.matches_retention(retained, limits))
  assert_false(stored_selection.matches_retention(retained_for_run, limits))
  assert_false(
    stored_selection.matches_retention(
      retained_for_run,
      limits,
      data_policy_cid=ordering_test_cid("9"),
    ),
  )
  assert_true(
    stored_selection.matches_retention(
      retained_for_run,
      limits,
      data_policy_cid=stored_selection.material().effective_data_policy_cid,
    ),
  )
  let changed_deadline = manifest_test_retention(
    stored_selection.material().effective_data_policy_cid,
    available_until="2026-09-18T01:30:00.000Z",
  )
  assert_false(stored_selection.matches_retention(changed_deadline, limits))
  assert_false(
    stored_selection.matches_retention(
      changed_deadline,
      limits,
      data_policy_cid=stored_selection.material().effective_data_policy_cid,
    ),
  )
  let wrong_version = @run_publication.publication_contract_json(retained).replace(
    old="actql-result-retention-policy/0.1",
    new="invalid-version",
  )
  assert_true(
    @run_publication.admit_publication_contract(
      "result_retention_policy",
      wrong_version,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Err(InvalidField("version")),
  )
  assert_eq(
    selected_reads,
    [7, 2, 8, 9, 13, 12, 11, 10].map(index => {
      @run_publication.publication_contract_identity(fixture.originals[index])
    }),
  )
  let changed = @utf8.encode(
    @utf8.decode(body).replace(
      old=ordering_test_cid("2"),
      new=ordering_test_cid("9"),
    ),
  )
  assert_true(changed != body)
  assert_true(
    @run_publication.select_stored_committed_result(
      head,
      request,
      context,
      "answer",
      changed,
      selected_read,
      _ => Ok(None),
      limits,
      issue => issue,
    )
    is Err(CommittedPublicationOriginal),
  )
  assert_eq(
    rows.get(
      (@run_publication.PUBLICATION_STORE_SCHEMA_NAMESPACE, record.schema_cid()),
    ),
    Some(schema_bytes),
  )
  assert_true(
    rows.contains(
      (@run_publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, index_cid),
    ),
  )
  assert_true(
    admitted.select(
      { ..request, authority_scope_cid: ordering_test_cid("9"), },
      context,
      "answer",
      record,
      Some(schema_bytes),
      limits,
    )
    is Err(CommittedPublicationOriginal),
  )
  assert_true(
    admitted.select(
      request,
      ordering_test_cid("1"),
      "answer",
      record,
      Some(schema_bytes),
      limits,
    )
    is Err(CommittedPublicationOriginal),
  )
  assert_true(
    admitted.select(
      request,
      context,
      "other",
      record,
      Some(schema_bytes),
      limits,
    )
    is Err(CommittedPublicationOriginal),
  )
  assert_true(
    admitted.select(request, context, "answer", record, Some(b"{}"), limits)
    is Err(
      CommittedPublicationDelivery(
        DeliveryIssuanceReferenceMismatch("binding.result_schema"),
      ),
    ),
  )
  let selected = admitted
    .select(request, context, "answer", record, Some(schema_bytes), limits)
    .unwrap()
  assert_eq(
    stored_selection.material().result_artifact_cid,
    selected.material().result_artifact_cid,
  )
  let attempt = admitted
    .select(request, context, "answer", record, None, limits)
    .unwrap()
  assert_eq(
    attempt.material().result_artifact_cid,
    selected.material().result_artifact_cid,
  )
  assert_eq(attempt.material_schema(), None)
  assert_eq(
    selected.describe("json", limits).unwrap(),
    @run_publication.describe_committed_result(
      index,
      manifest,
      "answer",
      [fixture.originals[13]],
      fixture.originals[8],
      schema,
      "json",
      65536,
      4096,
      32,
    ).unwrap(),
  )
  let terms : @run_publication.PublicationReadGrantTerms = {
    principal_id: "reader",
    purpose: "read",
    data_ceiling_cid: ordering_test_cid("1"),
    max_bytes: 4096,
    max_uses: 1,
    expires_at: "2026-09-18T02:00:00.000Z",
    authorization_context_cid: ordering_test_cid("2"),
  }
  let egress = ordering_test_cid("3")
  let grant = selected
    .issue_result_grant(["jsonl", "json"], terms, egress, limits)
    .unwrap()
  let legacy_grant = @run_publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["jsonl", "json"],
    terms.principal_id,
    terms.purpose,
    terms.data_ceiling_cid,
    terms.max_bytes,
    terms.max_uses,
    terms.expires_at,
    terms.authorization_context_cid,
    egress,
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_json(grant),
    @run_publication.publication_contract_json(legacy_grant),
  )
  let manifest_grant = selected.issue_manifest_grant(terms, limits).unwrap()
  let legacy_manifest_grant = @run_publication.issue_manifest_read_grant(
    index,
    manifest,
    terms.principal_id,
    terms.purpose,
    terms.data_ceiling_cid,
    terms.max_bytes,
    terms.max_uses,
    terms.expires_at,
    terms.authorization_context_cid,
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_json(manifest_grant),
    @run_publication.publication_contract_json(legacy_manifest_grant),
  )
  let at = "2026-09-18T01:00:00.000Z"
  let scope : @run_publication.DeliveryAttemptLookupScope = {
    namespace_id: request.namespace_id,
    authority_scope_cid: request.authority_scope_cid,
    run_definition_cid: request.run_definition_cid,
    principal_id: terms.principal_id,
    purpose: terms.purpose,
    result_name: "answer",
    attempt_id: "attempt-1",
  }
  let attempt = selected
    .issue_attempt_in_scope(grant, scope, "json", at, limits)
    .unwrap()
  assert_true(
    selected.issue_attempt_in_scope(
      grant,
      { ..scope, run_definition_cid: ordering_test_cid("f"), },
      "json",
      at,
      limits,
    )
    is Err(DeliveryIssuanceReferenceMismatch("delivery_scope")),
  )
  let legacy_attempt = @run_publication.issue_delivery_attempt(
    index, manifest, legacy_grant, "answer", "json", "attempt-1", at, 65536, 4096,
    32,
  ).unwrap()
  assert_eq(
    @run_publication.publication_contract_json(attempt),
    @run_publication.publication_contract_json(legacy_attempt),
  )
  let streamed = @run_publication.issue_delivery_start_record(
    attempt, at, 65536, 4096, 32,
  ).unwrap()
  let digest = "b".repeat(64)
  let (receipt, terminal) = selected
    .prepare_delivery_success(grant, attempt, streamed, 32L, digest, at, limits)
    .unwrap()
  let (legacy_receipt, legacy_terminal) = @run_publication.prepare_result_delivery_success(
    index, manifest, legacy_grant, legacy_attempt, streamed, 32L, digest, at, 65536,
    4096, 32,
  ).unwrap()
  for
    (actual, expected) in [
      (receipt, legacy_receipt),
      (terminal, legacy_terminal),
    ] {
    assert_eq(
      @run_publication.publication_contract_identity(actual),
      @run_publication.publication_contract_identity(expected),
    )
    assert_eq(
      @run_publication.publication_contract_json(actual),
      @run_publication.publication_contract_json(expected),
    )
  }
  assert_true(
    selected.issue_attempt(grant, "csv", "attempt-1", at, limits)
    is Err(DeliveryIssuanceUnsupportedFormat("csv")),
  )
}

///|
test "owned publication comparison survives the checker return and requires every original row" {
  let contracts = commit_read_fixture().originals
  let owned = @run_publication.prepare_original_effect_free_commit_validation(
    contracts[0],
    contracts[1],
    [contracts[8]],
    [contracts[9]],
    [contracts[10]],
    [contracts[11]],
    [contracts[12]],
    [contracts[13]],
    contracts[2],
    contracts[3],
    contracts[4],
    contracts[5],
    contracts[6],
    contracts[7],
  ).unwrap()
  let preparation = @run_publication.start_planned_commit_validation(owned).unwrap()
  commit_read_complete(preparation, 32) |> ignore
  let view = preparation.finish_view().unwrap()
  let limits = committed_model_test_limits()
  let request = @run_publication.project_publication_request_context(
    contracts[5],
  ).unwrap()
  let plan = preparation
    .prepare_store_commit_rows_from_fixed_schemas(
      view,
      ["{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"],
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .unwrap()
    .prepare_committed_publication(request, ordering_test_cid("f"), limits)
    .unwrap()
  let invalid = (issue : @run_publication.CommittedPublicationIssue) => issue
  let rows : Array[(String, String, Bytes)] = []
  plan
  .visit_store_rows(invalid, (namespace_name, key, body) => {
    rows.push((namespace_name, key, body))
    Ok(())
  })
  .unwrap()
  let confirmation = plan.confirmation().unwrap()
  preparation.release_view(view).unwrap()
  assert_true(plan.confirmation() is Err(CommittedPublicationValidation(_)))
  let read = (namespace_name : String, key : String, expected : Bytes) => {
    if rows.contains((namespace_name, key, expected)) {
      Ok(())
    } else {
      Err(@run_publication.CommittedPublicationOriginal)
    }
  }
  confirmation.compare(invalid, read).unwrap()
  let committed_result = @run_publication.COMMITTED_RESULT_RECORD_NAMESPACE
  let i = rows.search_by(row => row.0 == committed_result).unwrap()
  let (namespace_name, key, _) = rows[i]
  rows[i] = (namespace_name, key, b"different original")
  assert_true(
    confirmation.compare(invalid, read) is Err(CommittedPublicationOriginal),
  )
  rows.remove(i) |> ignore
  assert_true(
    confirmation.compare(invalid, read) is Err(CommittedPublicationOriginal),
  )
}

///|
test "owning Native commit inputs preserves validated rows and confirms each original row" {
  let fixture = commit_read_fixture()
  let contracts = fixture.originals
  let definitions = [contracts[8]]
  let limits = committed_model_test_limits()
  let request = @run_publication.project_publication_request_context(
    contracts[5],
  ).unwrap()
  let owned = @run_publication.start_owned_effect_free_publication_commit_check(
    contracts[0],
    contracts[1],
    definitions,
    [contracts[9]],
    [contracts[10]],
    [contracts[11]],
    [contracts[12]],
    [contracts[13]],
    contracts[2],
    contracts[3],
    contracts[4],
    contracts[5],
    contracts[6],
    contracts[7],
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
    @run_publication.publication_evidence_workspace(limits.nodes),
  )
  // The caller no longer owns the definition inventory used by the checker.
  definitions[0] = contracts[9]
  let snapshots = []
  let validation_work = []
  for preparation in [fixture.preparation, owned] {
    validation_work.push(commit_read_complete(preparation, 32))
    let view = preparation.finish_view().unwrap()
    let plan = preparation
      .prepare_store_commit_rows_from_fixed_schemas(
        view,
        ["{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"],
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      )
      .unwrap()
      .prepare_committed_publication(request, ordering_test_cid("f"), limits)
      .unwrap()
    let invalid = (issue : @run_publication.CommittedPublicationIssue) => issue
    let rows = []
    plan
    .visit_store_rows(invalid, (namespace_name, key, body) => {
      rows.push((namespace_name, key, body))
      Ok(())
    })
    .unwrap()
    if physical_equal(preparation, owned) {
      let confirmation = plan.confirmation().unwrap()
      preparation.release_view(view).unwrap()
      let confirmed = []
      confirmation
      .compare(invalid, (namespace_name, key, body) => {
        confirmed.push((namespace_name, key, body))
        Ok(())
      })
      .unwrap()
      assert_eq(confirmed, rows)
    } else {
      assert_true(plan.confirmation() is Err(CommittedPublicationOriginal))
      preparation.release_view(view).unwrap()
    }
    snapshots.push(rows)
  }
  assert_eq(validation_work[0], validation_work[1])
  assert_eq(snapshots[0], snapshots[1])
}
