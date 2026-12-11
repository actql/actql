///|
fn verify_node_values_first_write(
  first : ClientLocalNodeValuesAdmission,
  installed : ClientLocalNodeValuesInstalledPolicy,
  foreign_policy : @publication.CapturedEffectDependencyBody,
  policy : @publication.PublicationContract,
) -> Unit raise {
  let (preparing, reference, request, definition, _, _) = client_local_node_values_admission_originals(
    first,
  )
  let key = client_request_scope_cid(request)
  let locator_by_id = client_saved_run_id_locator_point(
    client_request_authority_scope_cid(request),
    @publication.run_definition_run_id(definition).unwrap(),
  )
  let (locator, locator_body) = client_saved_run_reference_locator(
    reference, request, definition,
  ).unwrap()
  let retained_locator : Ref[ClientJournalPhysicalRow?] = Ref(None)
  let anchor = inventory_row("issued", b"0", revision=2L)
  let caps = Ref(0)
  let observed = Ref(0)
  let cancelled : Ref[ClientJournalPhysicalRow?] = Ref(None)
  let publication_namespace = "local-results"
  let store_authority = "sha256:" + "d".repeat(64)
  let binding = select_client_local_node_values_publication_binding(
    definition, publication_namespace, store_authority, 9007199254740993UL, 18446744073709551615UL,
  ).unwrap()
  assert_true(
    @publication.run_definition_namespace(definition) !=
    Some(publication_namespace),
  )
  assert_eq(
    binding.body,
    "[\"local-results\",\"" +
    store_authority +
    "\",\"9007199254740993\",\"18446744073709551615\"]",
  )
  assert_true(
    select_client_local_node_values_publication_binding(
      definition, "", store_authority, 7UL, 9UL,
    )
    is None,
  )
  assert_true(
    select_client_local_node_values_publication_binding(
      definition,
      publication_namespace,
      "sha256:" + "D".repeat(64),
      7UL,
      9UL,
    )
    is None,
  )
  fn select(
    issued,
    occupied,
    fund,
    selected_binding,
    original : ClientLocalNodeValuesAdmission,
  ) {
    prepare_client_local_node_values_first_write(
      original,
      installed,
      policy,
      selected_binding,
      1024,
      (namespace_name, read_key, limit) => {
        observed.val += 1
        if namespace_name == CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE &&
          read_key == key &&
          limit == CLIENT_SUBMISSION_PREPARING_ATTEMPT_BODY_BYTES.to_int64() {
          return Ok(Some(request_cancellation_fixture_attempt(original)))
        }
        if namespace_name == CLIENT_REQUEST_CANCELLATION_NAMESPACE {
          if read_key == key &&
            limit == CLIENT_REQUEST_CANCELLATION_BODY_BYTES.to_int64() {
            return Ok(cancelled.val)
          }
          return Err("foreign cancellation point")
        }
        if namespace_name == locator_by_id.key.namespace_name {
          if read_key == locator_by_id.key.key &&
            limit == locator_by_id.max_body_bytes {
            return Ok(None)
          }
          return Err("foreign locator")
        }
        if namespace_name == CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE {
          if read_key == locator &&
            limit == CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES.to_int64() {
            return Ok(retained_locator.val)
          }
          return Err("foreign definition locator")
        }
        assert_eq(namespace_name, "client_run_custody") catch {
          _ => abort("namespace")
        }
        assert_eq(read_key, "issued") catch {
          _ => abort("key")
        }
        assert_eq(limit, 4L) catch {
          _ => abort("bound")
        }
        Ok(Some(issued))
      },
      (namespace_name, read_key) => {
        observed.val += 1
        if namespace_name == "client_runs" && read_key == key {
          Ok(occupied)
        } else {
          Err("unselected header")
        }
      },
      (_, _, _) => {
        caps.val += 1
        if fund {
          Ok(())
        } else {
          Err(CapacityExceeded)
        }
      },
      "foreign",
    )
  }
  let foreign_definition = @publication.admit_publication_contract(
    "run_definition",
    @publication.publication_contract_json(definition),
    65536,
    8192,
    64,
  ).unwrap()
  let mismatched = select_client_local_node_values_publication_binding(
    foreign_definition, publication_namespace, store_authority, 9007199254740993UL,
    18446744073709551615UL,
  ).unwrap()
  assert_true(
    select(anchor, None, true, mismatched, first) is Err(InvalidOriginal),
  )
  assert_true(
    select(anchor, None, true, binding, {
      ..first,
      compiled: {
        ..first.compiled,
        source_free_result_policy: Some(foreign_policy),
      },
    })
    is Err(InvalidOriginal),
  )
  assert_eq(caps.val, 0)
  assert_eq(observed.val, 0)
  let receipt = request_cancellation_fixture_row(first)
  cancelled.val = Some(receipt)
  assert_true(
    select(anchor, None, true, binding, first) is Err(RequestCancelled),
  )
  cancelled.val = Some({ ..receipt, revision: 1L, })
  assert_true(
    select(anchor, None, true, binding, first) is Err(Observation("foreign")),
  )
  assert_eq(caps.val, 0)
  assert_eq(observed.val, 3)
  cancelled.val = None
  retained_locator.val = Some(inventory_row(locator, locator_body))
  assert_true(select(anchor, None, true, binding, first) is Err(ForeignRun))
  assert_eq(caps.val, 0)
  retained_locator.val = None
  let selected = select(anchor, None, true, binding, first).unwrap()
  assert_true(caps.val > 0)
  verify_node_values_publisher(
    selected, installed, publication_namespace, store_authority,
  )
  let guards = client_local_node_values_first_write_guards(selected)
  assert_eq(guards.map(entry => (entry.namespace_name, entry.row.revision)), [
    ("client_submitted_intents", preparing.revision),
    ("client_run_custody", 2L),
  ])
  assert_true(physical_equal(guards[0].row, preparing))
  let visited : Array[(String, String, Int64?, Bytes)] = []
  assert_true(
    visit_client_local_node_values_first_writes(selected, (
      table,
      row,
      revision,
      body,
    ) => {
      visited.push((table, row, revision, body))
      true
    }),
  )
  assert_eq(visited.map(row => (row.0, row.1, row.2)), [
    ("client_run_custody", "issued", Some(2L)),
    ("client_runs", key, None),
    ("client_run_reference_index", locator, None),
    (locator_by_id.key.namespace_name, locator_by_id.key.key, None),
  ])
  assert_eq(visited[0].3, b"1")
  let (first_run, _, _) = decode_client_run_journal_row_with_retained_identity(
    visited[1].3,
    request,
    definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(
    first_run.publication_policy_originals,
    Some(source_free_policy_originals_wire),
  )
  assert_eq(visited[2].3, locator_body)
  assert_eq(visited[3].3, locator_body)
  let original_rows = visited.map(item => {
    (
      item.0,
      inventory_row(
        item.1,
        item.3,
        revision=item.2.map(rev => rev + 1L).unwrap_or(0L),
      ),
    )
  })
  original_rows.insert(3, ("client_submitted_intents", preparing))
  fn confirm(rows) {
    confirm_client_local_node_values_first_write(
      selected,
      reference,
      (table, row, _) => inventory_read(rows, table, row),
      "foreign",
    )
  }
  assert_true(confirm(original_rows) is Ok(_))
  let public_locator = original_rows[4]
  original_rows[4] = (public_locator.0, { ..public_locator.1, revision: 1L, })
  assert_true(confirm(original_rows) is Err("foreign"))
  original_rows[4] = public_locator
  verify_local_saved_run_original(first, installed, binding, original_rows)
  verify_node_values_submission_completion(first, installed, original_rows)
  verify_node_values_pending_start(first, installed, selected, original_rows)
  let other_reference = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(reference),
    "first-write-foreign",
  ).unwrap()
  assert_true(
    confirm_client_local_node_values_first_write(
      selected,
      other_reference,
      (_, _, _) => Err("should not read"),
      "foreign",
    )
    is Err("foreign"),
  )
  let original_run = original_rows[1]
  original_rows[1] = (original_run.0, { ..original_run.1, revision: 1L, })
  assert_true(confirm(original_rows) is Err("foreign"))
  original_rows[1] = original_run
  let original_locator = original_rows[2]
  original_rows[2] = (
    original_locator.0,
    {
      ..original_locator.1,
      body: Bytes::makei(locator_body.length(), _ => 65),
    },
  )
  assert_true(confirm(original_rows) is Err("foreign"))
  original_rows[2] = original_locator
  original_rows[0] = (
    "client_run_custody",
    inventory_row("issued", b"2", revision=4L),
  )
  assert_true(confirm(original_rows) is Ok(_))
  original_rows[3] = (
    "client_submitted_intents",
    { ..preparing, revision: preparing.revision + 1L, },
  )
  assert_true(confirm(original_rows) is Err("foreign"))
  let before_failure = caps.val
  assert_true(
    select(
      anchor,
      Some({ key, revision: 0L, body_bytes: 20L, }),
      true,
      binding,
      first,
    )
    is Err(ForeignRun),
  )
  assert_true(
    select({ ..anchor, body: b"1024", }, None, true, binding, first)
    is Err(CapacityExceeded),
  )
  assert_eq(caps.val, before_failure)
  assert_true(
    select(anchor, None, false, binding, first)
    is Err(Encoding(CapacityExceeded)),
  )
}
