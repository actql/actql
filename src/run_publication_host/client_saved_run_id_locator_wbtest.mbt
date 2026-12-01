///|
test "Run ID locator retains the original reference and exact Write preimage" {
  let run = saved_snapshot_run()
  let reference = saved_snapshot_reference()
  let scope = client_request_authority_scope_cid(run.request)
  let run_id = @publication.run_definition_run_id(run.definition).unwrap()
  let point = client_saved_run_id_locator_point(scope, run_id)
  let plan = prepare_client_saved_run_id_locator(
    reference,
    run.request,
    run.definition,
    selected => {
      if selected.key.namespace_name == "client_run_id_index" &&
        selected.key.key == point.key.key &&
        selected.max_body_bytes == 4096L {
        Ok(None)
      } else {
        Err("wrong point")
      }
    },
    _ => Err("no competing original"),
  ).unwrap()
  let mutation = client_saved_run_id_locator_mutation(plan).unwrap()
  assert_true(mutation.expected_revision is None)
  let row = inventory_row(mutation.target.key, mutation.body)
  assert_true(client_saved_run_id_locator_matches_preimage(plan, None))
  assert_false(client_saved_run_id_locator_matches_preimage(plan, Some(row)))
  assert_true(client_saved_run_id_locator_matches_successor(plan, Some(row)))
  assert_false(
    client_saved_run_id_locator_matches_successor(
      plan,
      Some({ ..row, revision: 1L, }),
    ),
  )
  let retained = prepare_client_saved_run_id_locator(
    reference,
    run.request,
    run.definition,
    _ => Ok(Some(row)),
    _ => Err("no competing original"),
  ).unwrap()
  assert_true(client_saved_run_id_locator_mutation(retained) is None)
  assert_true(client_saved_run_id_locator_matches_preimage(retained, Some(row)))
  assert_false(
    client_saved_run_id_locator_matches_preimage(
      retained,
      Some({ ..row, body: b"ambiguous", }),
    ),
  )
}

///|
test "Run ID and Definition select both original mutations and authenticate competing references" {
  let run = saved_snapshot_run()
  let reference = saved_snapshot_reference()
  let scope = client_request_authority_scope_cid(run.request)
  let old = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(reference),
    "definition-competitor",
  ).unwrap()
  let old_request = derive_client_request_identity(
    {
      program_definition_cid: client_request_program_cid(run.request),
      parameter_values_cid: client_request_parameters_cid(run.request),
    },
    scope,
    client_submission_reference_record_request_id(old),
    client_request_input_cid(run.request),
  ).unwrap()
  let reads : Array[String] = []
  let plan = prepare_client_saved_run_locators(
    reference,
    run.request,
    run.definition,
    point => {
      if point.max_body_bytes != 4096L {
        return Err("wrong point extent")
      }
      reads.push(point.key.namespace_name)
      Ok(None)
    },
    _ => Err("unexpected retained original"),
  ).unwrap()
  assert_eq(reads, ["client_run_id_index", "client_run_reference_index"])
  assert_true(plan.first_insertions() is Some(_))
  let mutations = plan.mutations()
  assert_eq(mutations.length(), 2)
  assert_eq(mutations[0].target.namespace_name, "client_run_id_index")
  assert_eq(mutations[1].target.namespace_name, "client_run_reference_index")
  for row in mutations {
    assert_eq(row.body, @utf8.encode(reference.wire))
    assert_true(row.expected_revision is None)
  }
  let previous = inventory_row(
    mutations[1].target.key,
    @utf8.encode(old.wire),
    revision=4L,
  )
  let point_read = (point : ClientJournalPhysicalBodyTarget) => {
    if point.key == mutations[0].target {
      Ok(Some(inventory_row(point.key.key, mutations[0].body)))
    } else {
      Ok(Some(previous))
    }
  }
  assert_true(
    prepare_client_saved_run_locators(
      reference,
      run.request,
      run.definition,
      point_read,
      _ => Err("old epoch denied"),
    )
    is Err(Observation("old epoch denied")),
  )
  let retained = prepare_client_saved_run_locators(
    reference,
    run.request,
    run.definition,
    point_read,
    actual => {
      if actual.wire == old.wire {
        Ok((old_request, run.definition))
      } else {
        Err("wrong competing Reference")
      }
    },
  ).unwrap()
  assert_true(retained.first_insertions() is None)
  let retained_rows = retained.mutations()
  assert_eq(retained_rows.length(), 1)
  assert_true(retained_rows[0].target == mutations[1].target)
  assert_true(retained_rows[0].expected_revision is Some(4L))
  assert_eq(retained_rows[0].body, b"ambiguous")
  let inspected = Ref(0)
  let both = prepare_client_saved_run_locators(
    reference,
    run.request,
    run.definition,
    point => Ok(Some({ ..previous, key: point.key.key, })),
    actual => {
      inspected.val += 1
      if actual.wire == old.wire {
        Ok((old_request, run.definition))
      } else {
        Err("wrong competing Reference")
      }
    },
  ).unwrap()
  assert_eq(inspected.val, 1)
  let affected = both.mutations()
  assert_eq(affected.length(), 2)
  for row in affected {
    assert_true(row.expected_revision is Some(4L))
    assert_eq(row.body, b"ambiguous")
  }
}

///|
test "Run ID locator distinguishes a scoped original, a denied original and an ambiguous ID" {
  let run = saved_snapshot_run()
  let reference = saved_snapshot_reference()
  let scope = client_request_authority_scope_cid(run.request)
  let run_id = @publication.run_definition_run_id(run.definition).unwrap()
  let point = client_saved_run_id_locator_point(scope, run_id)
  let body = @utf8.encode(client_submission_reference_record_wire(reference))
  let original = inventory_row(point.key.key, body)
  let observed : Result[_, ClientSavedRunIdLocatorIssue[String]] = read_client_saved_run_by_id(
    scope,
    run_id,
    _ => Ok(Some(original)),
    actual => {
      if client_submission_reference_record_wire(actual) == reference.wire {
        Ok((run.request, run.definition))
      } else {
        Err("wrong reference")
      }
    },
  )
  assert_true(observed is Ok(_))
  assert_true(
    read_client_saved_run_by_id(scope, run_id, _ => Ok(Some(original)), _ => {
      Err("epoch authentication")
    })
    is Err(Observation("epoch authentication")),
  )
  assert_true(
    read_client_saved_run_by_id(
      scope,
      run_id,
      _ => Ok(Some({ ..original, body: b"ambiguous", })),
      _ => Err("must not inspect"),
    )
    is Err(Ambiguous),
  )
  assert_true(
    read_client_saved_run_by_id(scope, run_id, _ => Ok(None), _ => {
      Err("must not inspect")
    })
    is Err(Absent),
  )
  assert_true(
    read_client_saved_run_by_id(
      scope,
      run_id,
      _ => Ok(Some({ ..original, key: "foreign", })),
      _ => Err("must not inspect"),
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    read_client_saved_run_by_id(
      scope,
      run_id,
      _ => Ok(Some({ ..original, body: @utf8.encode(reference.wire + " "), })),
      _ => Err("must not inspect"),
    )
    is Err(InvalidOriginal),
  )
}

///|
test "Run ID collision can only become ambiguous from another authenticated original" {
  let run = saved_snapshot_run()
  let reference = saved_snapshot_reference()
  let scope = client_request_authority_scope_cid(run.request)
  let run_id = @publication.run_definition_run_id(run.definition).unwrap()
  let old = prepare_client_submission_reference_record(
    client_submission_reference_record_epoch(reference),
    "distinct-nonce",
  ).unwrap()
  let old_request = derive_client_request_identity(
    {
      program_definition_cid: client_request_program_cid(run.request),
      parameter_values_cid: client_request_parameters_cid(run.request),
    },
    scope,
    client_submission_reference_record_request_id(old),
    client_request_input_cid(run.request),
  ).unwrap()
  let point = client_saved_run_id_locator_point(scope, run_id)
  let row = inventory_row(
    point.key.key,
    @utf8.encode(client_submission_reference_record_wire(old)),
  )
  assert_true(
    prepare_client_saved_run_id_locator(
      reference,
      run.request,
      run.definition,
      _ => Ok(Some(row)),
      _ => Err("old HMAC denied"),
    )
    is Err(Observation("old HMAC denied")),
  )
  let foreign : Result[_, ClientSavedRunIdLocatorIssue[String]] = prepare_client_saved_run_id_locator(
    reference,
    run.request,
    run.definition,
    _ => Ok(Some(row)),
    _ => Ok((run.request, run.definition)),
  )
  assert_true(foreign is Err(InvalidOriginal))
  let plan : Result[_, ClientSavedRunIdLocatorIssue[String]] = prepare_client_saved_run_id_locator(
    reference,
    run.request,
    run.definition,
    _ => Ok(Some(row)),
    actual => {
      if actual.wire == old.wire {
        Ok((old_request, run.definition))
      } else {
        Err("wrong competing reference")
      }
    },
  )
  let selected = plan.unwrap()
  let mutation = client_saved_run_id_locator_mutation(selected).unwrap()
  assert_eq(mutation.body, b"ambiguous")
  assert_true(mutation.expected_revision is Some(0L))
  assert_true(client_saved_run_id_locator_matches_preimage(selected, Some(row)))
  assert_false(
    client_saved_run_id_locator_matches_preimage(
      selected,
      Some({ ..row, body: @utf8.encode(reference.wire), }),
    ),
  )
  assert_true(
    client_saved_run_id_locator_matches_successor(
      selected,
      Some({ ..row, body: b"ambiguous", revision: 1L, }),
    ),
  )
}

///|
test "Run ID locator transport carries its exact preimage inside the original admission packet" {
  let run = saved_snapshot_run()
  let reference = saved_snapshot_reference()
  let plan = prepare_client_saved_run_id_locator(
    reference,
    run.request,
    run.definition,
    _ => Ok(None),
    _ => Err("no competing original"),
  ).unwrap()
  assert_true(
    client_saved_run_id_locator_matches_candidate(
      plan,
      reference,
      run.request,
      run.definition,
    ),
  )
  let changed = admit_client_submission_reference_record(
    reference.wire.replace(
      old="cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
      new="dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd",
    ),
  ).unwrap()
  assert_eq(
    client_submission_reference_record_request_id(changed),
    client_submission_reference_record_request_id(reference),
  )
  assert_false(
    client_saved_run_id_locator_matches_candidate(
      plan,
      changed,
      run.request,
      run.definition,
    ),
  )
  let fields = (
    client_request_scope_cid(run.request),
    client_submission_reference_record_request_id(reference),
    b"preparing",
    b"run",
    b"submitted",
  )
  let wire = client_submitted_run_candidate_wire(
    fields,
    task_materials=(None : ClientTaskMaterialsOriginal[Unit]?),
    preparing_revision=0L,
    run_id_locator=Some(plan),
  ).unwrap()
  let decoded = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 8192,
    max_nodes: 32,
    max_depth: 4,
  }).unwrap()
  let canonical = @canonical.from_source(decoded, 32, 4, 8192, data_keys=true)
  let locator = @canonical.object_field(canonical, "run_id_locator").unwrap()
  assert_true(
    @canonical.object_field(locator, "expected_revision")
    is Some(@canonical.Null),
  )
  assert_true(
    @canonical.object_field(locator, "expected_body") is Some(@canonical.Null),
  )
  assert_true(
    @canonical.object_field(locator, "body") is Some(@canonical.String(body)) &&
    body == client_submission_reference_record_wire(reference),
  )
  assert_true(
    client_submitted_run_candidate_wire(
      ("foreign", fields.1, fields.2, fields.3, fields.4),
      task_materials=(None : ClientTaskMaterialsOriginal[Unit]?),
      preparing_revision=0L,
      run_id_locator=Some(plan),
    )
    is Err(Encoding),
  )
}
