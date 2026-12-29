///|
fn run_append_validate(
  row : ClientJournalPhysicalRow,
) -> Result[ClientRunJournalInspection, String] {
  let record = match decode_client_run_journal_row_with_local_policy(row.body) {
    Ok(value) => value
    Err(_) => return Err("custody")
  }
  // These independent fixtures have no nested publication/Effect/Checkpoint.
  // Production callers must use the full existing originals/custody validator.
  if record.0.publication_binding is Some(_) ||
    record.0.publication_policy_originals is Some(_) ||
    record.0.effect_material_originals is Some(_) ||
    record.0.checkpoint is Some(_) {
    return Err("custody")
  }
  if record.1 is Some(wire) {
    if validate_client_local_run_policy_original_run(
        @utf8.encode(wire),
        record.0.request,
        record.0.definition,
      )
      is Err(_) {
      return Err("custody")
    }
  }
  Ok({
    request: record.0.request,
    definition: record.0.definition,
    checkpoint: None,
    cancellation_head: record.0.cancellation_head,
    task_materials_cid: record.0.task_materials_cid,
  })
}

///|
test "initial Run codec projects fixed issued CAS and initial Run flags only" {
  let original = journal_encoding_original()
  let plan = prepare_client_run_journal_initial_append(
    original.request,
    original.definition,
    (0, 17L),
  ).unwrap()
  let (key, body, revision, count) = client_run_journal_append_rows(plan)
  assert_eq(
    key, "sha256:11db8fa880c5aaf9c54a60dffecdb102d4b7c0cfbeb4ea3c0b86eb8b46f0b2c6",
  )
  assert_eq(revision, 17L)
  assert_eq(count, b"1")
  let (control, scoped) = plan.admission_writes()
  let issued = control.physical()
  let insert = scoped.physical()
  assert_eq(
    (issued.target.namespace_name, issued.target.key),
    ("client_run_custody", "issued"),
  )
  assert_eq(issued.expected_revision, Some(revision))
  assert_eq(issued.body, count)
  assert_eq(
    (insert.target.namespace_name, insert.target.key),
    ("client_runs", key),
  )
  assert_eq(insert.expected_revision, None)
  assert_eq(insert.body, body)
  let (row, policy) = decode_client_run_journal_row_with_local_policy(body).unwrap()
  assert_eq(row.request, journal_encoding_original().request)
  assert_eq(
    @publication.publication_contract_json(row.definition),
    journal_encoding_definition,
  )
  assert_false(row.dispatch_reserved)
  assert_false(row.physical_start_claimed)
  assert_false(row.cancellation_requested())
  assert_true(
    row.publication_binding is None && row.checkpoint is None && policy is None,
  )
}

///|
test "original Run point Read preserves exact bytes and revision and refuses foreign custody" {
  let original = journal_encoding_original()
  let key = client_request_scope_cid(original.request)
  let row = inventory_row(
    key,
    client_run_journal_row_body(original).unwrap(),
    revision=9007199254740993L,
  )
  let points : Array[(String, String)] = []
  fn observe(request, result) {
    read_client_retained_run_journal(
      request,
      (table, key) => {
        points.push((table, key))
        result
      },
      run_append_validate,
      "custody",
    )
  }
  let retained = observe(original.request, Ok(Some(row))).unwrap().unwrap()
  let saved = client_retained_run_journal_row(retained)
  assert_eq(
    (saved.key, saved.body, saved.revision),
    (key, row.body, 9007199254740993L),
  )
  assert_eq(points, [("client_runs", key)])
  assert_true(
    observe(original.request, Err("sqlite-query"))
    is Err(Observation("sqlite-query")),
  )
  assert_true(observe(original.request, Ok(None)) is Ok(None))
  let changed = {
    ..original.request,
    caller_input_intent_cid: "sha256:" + "e".repeat(64),
  }
  assert_true(observe(changed, Ok(Some(row))) is Err(ChangedIntent))
  for
    foreign in [
      { ..row, key: "foreign", },
      { ..row, body: b"{}", },
      { ..row, revision: -1L, },
    ] {
    assert_true(
      observe(original.request, Ok(Some(foreign)))
      is Err(Observation("custody")),
    )
  }
  assert_true(
    read_client_retained_run_journal(
      original.request,
      (_, _) => Ok(Some(row)),
      _ => Err("original-publication-custody"),
      "custody",
    )
    is Err(Observation("original-publication-custody")),
  )
}
