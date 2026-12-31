///|
// Three checked occurrences; the first and third deliberately reuse one
// Catalog Source and equal row values while retaining different nominal owners.
let pure_three_source_document : String =
  #|{"version":"actql/0.1","id":"three-original-direct-sources","stages":[{"id":"first","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0","as":"filtered"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"second","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"steps":[{"filter":"id >= 0","as":"filtered"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"third","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0","as":"filtered"},{"select":["id","amount"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id","amount"]}}},{"id":"join_pair","inputs":{"left_rows":{"result":{"stage":"first","result":"rows"}},"right_rows":{"result":{"stage":"second","result":"rows"}}},"steps":[{"from":"left_rows","join":{"kind":"inner","with":"right_rows","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","amount":"left.amount"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","amount"]}}},{"id":"join_all","inputs":{"left_rows":{"result":{"stage":"join_pair","result":"rows"}},"right_rows":{"result":{"stage":"third","result":"rows"}}},"steps":[{"from":"left_rows","join":{"kind":"inner","with":"right_rows","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","amount":"right.amount"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id","amount"]}}}],"results":{"answer":{"from":{"stage":"join_all","result":"rows"}}}}

///|
fn pure_three_source_capture(
  prepared : PreparedClientProgram,
  stage : Int32,
  live : Ref[Bool],
  count~ : Int32 = 1,
  registered_rows~ : @local_query_time.ClientQueryRowBound? = None,
) -> (
  @query.CapturedInputSource,
  @query.CapturedSourceRelationIdentity,
  @planning.QueryRequirement,
  @publication.RunEvidenceValue,
  @publication.RunEvidenceValue,
) raise {
  let fragment = Some(product_test_fragment_wire())
  let ordered = Some(compiler_registered_ordered_wire())
  let contracts = @local_query_time.prepare_installed_sequence_contracts(
    compiler_registered_body_wire(),
    compiler_registered_values_wire(),
    fragment,
    ordered,
  ).unwrap()
  let requirement = @local_query_time.prepare_local_query_requirement(
    prepared,
    stage,
    0,
    contracts,
    compiler_registered_values_wire(),
    fragment,
    ordered,
    registered_rows~,
  ).unwrap()
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let standard = string_try_number_execution_limits()
  let limits = {
    ..standard,
    rows: {
      ..standard.rows,
      max_rows: Int32::max(standard.rows.max_rows, count),
    },
  }
  let receipt = @query.admit_query_receipt(
    sequence,
    Array::makei(count, index => {
      scalar_profile_cursor(
        "{\"amount\":7,\"id\":" + (index + 1).to_string() + "}",
      )
    }),
    count,
    limits.rows.input_values,
  ).unwrap()
  let completed = @query.execute_query_receipt(sequence, receipt, limits).unwrap()
  let target = @acquisition.query_acquisition_capture(
    @query.query_sequence_requirement(sequence),
  )
  let output = @execution.completed_output(completed, target).unwrap()
  assert_eq(@execution.completed_row_count(output), count)
  let port = @query.prepare_trusted_capture_port(
    sequence,
    @planning.query_requirement_program(requirement),
    fn(_ : Unit) { if live.val { Some((output, 21)) } else { None } },
  ).unwrap()
  let captured = @query.capture_verified_source(port, ()).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: Int32::max(1000, count * 1000),
    max_bytes: Int32::max(10000, count * 100),
    max_nodes: Int32::max(1000, count * 10),
    max_depth: 100,
  }
  let identity = @query.identify_captured_source_relation(
    captured,
    count,
    limits.rows.input_values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 100, },
    wire.max_order_work,
  ).unwrap()
  let logical = issue_captured_source_input_logical(
    prepared.graph,
    captured,
    identity,
    requirement,
    task=stage,
  ).unwrap()
  let fields = pure_source_observation_fields(requirement, logical, stage)
  let evidence = @publication.seal_completed_source_observation(fields).unwrap()
  (captured, identity, requirement, evidence, logical)
}

///|
fn pure_source_observation_fields(
  requirement : @planning.QueryRequirement,
  logical : @publication.RunEvidenceValue,
  stage : Int32,
) -> @publication.CompletedSourceObservationBody {
  let facts = @planning.query_source_evidence_fact_values(
    @planning.query_requirement_source_evidence_facts(requirement).unwrap(),
  )
  {
    input: logical,
    source_ref: facts[0],
    source_contract_cid: facts[1],
    schema_evidence_cid: facts[2],
    capability_evidence_cid: "sha256:" + "7".repeat(64),
    authority_scope_cid: "sha256:" + "a".repeat(64),
    source_data_policy_cid: facts[3],
    data_classification: facts[4],
    source_view_contract_cid: facts[5],
    observed_at: "2026-11-11T00:00:01.000Z",
    snapshot_ref: "original-" + stage.to_string(),
  }
}

///|
test "Pure three Source captured invocation retains every original occurrence and refuses substitutions" {
  let prepared = multi_source_prepared(pure_three_source_document)
  assert_eq(prepared_client_captured_prefix_count(prepared), 3)
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let run = issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    run, "pure-three", "original-run", "2026-11-11T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let live = Ref(true)
  let tuples = [0, 1, 2].map(stage => {
    pure_three_source_capture(prepared, stage, live)
  })
  let captures = tuples.map(value => value.0)
  let identities = tuples.map(value => value.1)
  let requirements = tuples.map(value => value.2)
  let sources = tuples.map(value => value.3)
  let inputs = tuples.map(value => value.4)
  assert_eq(
    @query.captured_source_relation_logical_cid(identities[0]),
    @query.captured_source_relation_logical_cid(identities[2]),
  )
  assert_false(physical_equal(captures[0], captures[2]))
  let policy = prepared_client_publication_data_policy_cid(prepared).unwrap()
  let issue = (
    actual_captures,
    actual_identities,
    actual_requirements,
    actual_sources,
    actual_inputs,
    bytes,
  ) => {
    issue_client_compiled_captured_invocation(
      run,
      definition,
      actual_captures,
      actual_identities,
      actual_requirements,
      actual_sources,
      actual_inputs,
      None,
      "sha256:" + "a".repeat(64),
      policy,
      "2026-11-11T00:00:00.000Z",
      "2026-11-11T00:00:01.000Z",
      bytes,
      100000,
      100,
      retained_source_metadata=0L,
    )
  }
  let (observation, _) = match
    issue(captures, identities, requirements, sources, inputs, 1000000) {
    Ok(value) => value
    Err(@publication.RunEvidenceReferenceMismatch(name)) =>
      fail("complete original inventory refused: " + name)
    Err(_) => fail("complete original inventory refused")
  }
  let (wire_observation, _) = issue_client_compiled_multi_task_invocation(
    run,
    definition,
    captures,
    identities,
    requirements,
    sources.map(@publication.run_evidence_value_json),
    inputs.map(@publication.run_evidence_value_json),
    "sha256:" + "a".repeat(64),
    policy,
    "2026-11-11T00:00:00.000Z",
    "2026-11-11T00:00:01.000Z",
    1000000,
    100000,
    100,
  ).unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(wire_observation),
    @publication.run_evidence_value_identity(observation),
  )
  let body = parse_plan_identity_value(
    @publication.run_evidence_value_json(observation),
    1000000,
    100000,
    100,
  ).unwrap()
  guard @canonical.object_field(body, "source_evidence_cids")
    is Some(@canonical.Array(values)) else {
    fail("missing ordered Source evidence")
  }
  let listed = @canonical.array_values(values)
  assert_eq(listed.length(), 3)
  for index in 0..<3 {
    guard listed[index] is @canonical.String(cid) else {
      fail("Source evidence identity must remain a String")
    }
    assert_eq(cid, @publication.run_evidence_value_identity(sources[index]))
  }
  assert_true(
    issue(
      [captures[0], captures[1]],
      identities,
      requirements,
      sources,
      inputs,
      1000000,
    )
    is Err(_),
  )
  assert_true(
    issue(
      [captures[0], captures[1], captures[0]],
      identities,
      requirements,
      sources,
      inputs,
      1000000,
    )
    is Err(_),
  )
  assert_true(
    issue(
      captures,
      [identities[2], identities[1], identities[0]],
      requirements,
      sources,
      inputs,
      1000000,
    )
    is Err(_),
  )
  assert_true(
    issue(
      captures,
      identities,
      [requirements[2], requirements[1], requirements[0]],
      sources,
      inputs,
      1000000,
    )
    is Err(_),
  )
  assert_true(
    issue(
      captures,
      identities,
      requirements,
      [sources[1], sources[0], sources[2]],
      inputs,
      1000000,
    )
    is Err(_),
  )
  assert_true(
    issue(captures, identities, requirements, sources, inputs, 1)
    is Err(@publication.RunEvidenceInvalidWire),
  )
  let foreign = multi_source_prepared(pure_three_source_document)
  let (foreign_capture, foreign_identity, foreign_requirement, _, _) = pure_three_source_capture(
    foreign, 0, live,
  )
  assert_true(
    issue(
      [foreign_capture, captures[1], captures[2]],
      [foreign_identity, identities[1], identities[2]],
      [foreign_requirement, requirements[1], requirements[2]],
      sources,
      inputs,
      1000000,
    )
    is Err(_),
  )
  live.val = false
  assert_true(
    issue(captures, identities, requirements, sources, inputs, 1000000)
    is Err(_),
  )
}

///|
test "Pure three Source policy refuses an uncovered checked response and equal foreign owners" {
  let prepared = multi_source_prepared(pure_three_source_document)
  let program = @strategy.graph_program(prepared.graph)
  let policy = @checked.publication_source_policy(
    @checked.unit_publication_at(program, 4, 0).unwrap(),
  ).unwrap()
  assert_eq(@checked.publication_policy_source_count(policy), 3)
  assert_true(
    client_publication_policy_covers_source_responses(program, policy),
  )
  assert_true(prepared_client_publication_data_policy_cid(prepared) is Some(_))
  let partial = multi_source_prepared(
    pure_three_source_document.replace(
      old="\"stage\":\"join_all\",\"result\":\"rows\"",
      new="\"stage\":\"join_pair\",\"result\":\"rows\"",
    ),
  )
  assert_eq(prepared_client_captured_prefix_count(partial), 3)
  assert_eq(prepared_client_publication_data_policy_cid(partial), None)
  let foreign = multi_source_prepared(pure_three_source_document)
  let foreign_program = @strategy.graph_program(foreign.graph)
  let foreign_policy = @checked.publication_source_policy(
    @checked.unit_publication_at(foreign_program, 4, 0).unwrap(),
  ).unwrap()
  assert_eq(policy.cid, foreign_policy.cid)
  assert_false(
    client_publication_policy_covers_source_responses(program, foreign_policy),
  )
}

///|
test "Pure invocation inventory keeps original one and two Source coverage and rejects zero" {
  for document in [retained_input_program, multi_source_program] {
    let prepared = multi_source_prepared(document)
    let count = prepared_client_captured_prefix_count(prepared)
    assert_true(count == 1 || count == 2)
    let compilation = issue_prepared_client_task_compilation(
      prepared,
      run_materials_manifests(),
      client_standard_values_sequence_limits(),
      1000,
      1000,
      1000000,
      100000,
      100,
    ).unwrap()
    let run = issue_client_task_compiled_run(
      prepared,
      compilation,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let definition = issue_client_compiled_run_definition(
      run, "pure-original", "original-run", "2026-11-11T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let live = Ref(true)
    let tuples = Array::makei(count, stage => {
      pure_three_source_capture(prepared, stage, live)
    })
    let captures = tuples.map(value => value.0)
    let identities = tuples.map(value => value.1)
    let requirements = tuples.map(value => value.2)
    let sources = tuples.map(value => {
      @publication.run_evidence_value_json(value.3)
    })
    let inputs = tuples.map(value => {
      @publication.run_evidence_value_json(value.4)
    })
    let policy = prepared_client_publication_data_policy_cid(prepared).unwrap()
    assert_true(
      issue_client_compiled_multi_task_invocation(
        run,
        definition,
        captures,
        identities,
        requirements,
        sources,
        inputs,
        "sha256:" + "a".repeat(64),
        policy,
        "2026-11-11T00:00:00.000Z",
        "2026-11-11T00:00:01.000Z",
        1000000,
        100000,
        100,
      )
      is Ok(_),
    )
  }
  let (prepared, run, definition) = local_values_invocation_fixture(true)
  assert_eq(prepared_client_captured_prefix_count(prepared), 0)
  assert_true(
    issue_client_compiled_captured_invocation(
      run,
      definition,
      [],
      [],
      [],
      [],
      [],
      None,
      "sha256:" + "a".repeat(64),
      local_values_original_policy_cid,
      "2026-11-11T00:00:00.000Z",
      "2026-11-11T00:00:01.000Z",
      1000000,
      100000,
      100,
      retained_source_metadata=0L,
    )
    is Err(@publication.RunEvidenceReferenceMismatch("source_coverage")),
  )
}

///|
fn original_file_listing_reports(
  count : Int32,
) -> Array[@publication.CompletedFileListingReportRow] {
  Array::makei(count, index => {
    row_ordinal: index,
    resource_ref_cid: "sha256:" + @sha.hex(@utf8.encode(index.to_string())),
    version: Some("sha256:" + "9".repeat(64)),
    reported_media_type: Some("text/csv"),
    media_type: Some("text/csv"),
  })
}

///|
fn original_source_listing_fixture(
  source : @publication.RunEvidenceValue,
  input : @publication.RunEvidenceValue,
  authority_scope_cid? : String,
  count~ : Int32 = 256,
) -> @publication.RunEvidenceValue {
  let original = @publication.run_evidence_value_data(source)
  let field = name => {
    guard @canonical.object_field(original, name)
      is Some(@canonical.String(value)) else {
      abort("missing original Source field " + name)
    }
    value
  }
  @publication.seal_completed_file_listing_observation(
    {
      input,
      source_ref: field("source_ref"),
      source_contract_cid: field("source_contract_cid"),
      schema_evidence_cid: field("schema_evidence_cid"),
      capability_evidence_cid: field("capability_evidence_cid"),
      authority_scope_cid: authority_scope_cid.unwrap_or(
        field("authority_scope_cid"),
      ),
      source_data_policy_cid: field("source_data_policy_cid"),
      data_classification: field("data_classification"),
      source_view_contract_cid: field("source_view_contract_cid"),
      observed_at: field("observed_at"),
      snapshot_ref: field("snapshot_ref"),
    },
    count,
    original_file_listing_reports(count),
    max_bytes=1048576,
  ).unwrap()
}

///|
test "Query and Direct invocation retain the exact sealed Source under separate byte budgets" {
  let prepared = multi_source_prepared(retained_input_program)
  let compilation = issue_prepared_client_task_compilation(
    prepared,
    run_materials_manifests(),
    client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let scope = "sha256:" + "a".repeat(64)
  let run = issue_client_task_compiled_run(
    prepared,
    compilation,
    scope,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    run, "original-source-extent", "original-run", "2026-11-11T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let count = 256
  let original = prepare_client_query_acquisition(prepared, 0, 0).unwrap()
  let source_ref = @planning.query_acquisition_source_evidence_facts(original).unwrap().source_ref
  // Use the selected Source's exact bound to prepare its Filter and receipt.
  // Changing the driver row limit does not change the checked Filter budget.
  let (capture, identity, requirement, _, input) = pure_three_source_capture(
    prepared,
    0,
    Ref(true),
    count~,
    registered_rows=Some({ source_ref, max_rows: count, }),
  )
  let fields = pure_source_observation_fields(requirement, input, 0)
  let reports = original_file_listing_reports(count + 1)
  let rows = reports[:count].to_owned()
  let measured = @publication.seal_completed_file_listing_observation(
    fields,
    count,
    rows,
    max_bytes=1048576,
  ).unwrap()
  let (source_bytes, _, _) = @publication.run_evidence_value_wire_usage(
    measured,
  ).unwrap()
  let source = @publication.seal_completed_file_listing_observation(
    fields,
    count,
    rows,
    max_bytes=source_bytes,
  ).unwrap()
  assert_true(
    @publication.seal_completed_file_listing_observation(
      fields,
      count,
      rows,
      max_bytes=source_bytes - 1,
    )
    is Err(@publication.FileListingEvidenceCapacity),
  )
  assert_true(
    @publication.seal_completed_file_listing_observation(
      fields,
      count + 1,
      reports,
      max_bytes=source_bytes,
    )
    is Err(@publication.FileListingEvidenceCapacity),
  )
  let wire = @publication.run_evidence_value_json(source)
  let tampered = wire.replace(
    old="\"version\":\"sha256:" + "9".repeat(64),
    new="\"version\":\"sha256:" + "8".repeat(64),
  )
  assert_true(tampered != wire)
  assert_true(
    @publication.admit_run_evidence_value(
      "source_evidence", tampered, source_bytes, 8192, 64,
    )
    is Err(@publication.RunEvidenceIdentityMismatch),
  )
  let unsealed_body = @canonical.object_without_field(
    @publication.run_evidence_value_data(source),
    "source_evidence_cid",
  ).unwrap()
  let unsealed = @canonical.stringify_value(
    unsealed_body, source_bytes, 8192, 64,
  )
  assert_true(
    @publication.admit_run_evidence_value(
      "source_evidence", unsealed, source_bytes, 8192, 64,
    )
    is Err(_),
  )
  let foreign = @publication.seal_completed_file_listing_observation(
    { ..fields, authority_scope_cid: "sha256:" + "c".repeat(64), },
    count,
    rows,
    max_bytes=source_bytes,
  ).unwrap()
  let (start, finish) = ("2026-11-11T00:00:00.000Z", "2026-11-11T00:00:01.000Z")
  let policy = prepared_client_publication_data_policy_cid(prepared).unwrap()
  let limit = 65536
  let nodes = 8192
  let depth = 64
  let needed = client_invocation_source_metadata_growth([source], limit, nodes).unwrap()
  assert_eq(needed, 16L * (source_bytes - limit).to_int64())
  assert_true(needed > 0L)
  let base = 32L
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 0L,
    retained_bytes: base + needed,
    execution_bytes: base + needed,
  }).unwrap()
  let reservation = @resources.reserve_attempt(ledger, 0L, base, base).unwrap()
  let original_usage = @resources.ledger_usage(ledger)
  assert_true(
    @resources.grow_execution_reservation_capacity(
      ledger,
      reservation,
      base + needed + 1L,
      base + needed + 1L,
    )
    is Err(@resources.RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), original_usage)
  @resources.grow_execution_reservation_capacity(
    ledger,
    reservation,
    base + needed,
    base + needed,
  ).unwrap()
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 0)
  assert_eq(usage.live_reservations, 1)
  assert_eq(usage.reserved_retention_bytes, base + needed)
  assert_eq(usage.reserved_execution_bytes, base + needed)
  for direct in [false, true] {
    let issue = (source, bytes, retained) => {
      if direct {
        issue_client_compiled_direct_sources_invocation(
          run,
          definition,
          select_client_direct_acquisition_occurrences(prepared, 1000000).unwrap(),
          [capture],
          [identity],
          [QuerySourceOriginal(requirement)],
          [source],
          [input],
          scope,
          policy,
          start,
          finish,
          bytes,
          nodes,
          depth,
          retained_source_metadata=retained,
          keyed=None,
        )
      } else {
        issue_client_compiled_captured_invocation(
          run,
          definition,
          [capture],
          [identity],
          [requirement],
          [source],
          [input],
          None,
          scope,
          policy,
          start,
          finish,
          bytes,
          nodes,
          depth,
          retained_source_metadata=retained,
        )
      }
    }
    let (observation, invocation) = issue(source, limit, needed).unwrap()
    assert_true(
      @publication.run_evidence_value_json(observation).contains(
        @publication.run_evidence_value_identity(source),
      ),
    )
    assert_eq(@publication.run_evidence_value_json(source), wire)
    assert_true(
      issue(source, limit, needed - 1L)
      is Err(@publication.RunEvidenceInvalidWire),
    )
    assert_true(
      issue(foreign, limit, needed)
      is Err(@publication.RunEvidenceReferenceMismatch("source_evidence")),
    )
    let (observation_bytes, _, _) = @publication.run_evidence_value_wire_usage(
      observation,
    ).unwrap()
    let (invocation_bytes, _, _) = @publication.publication_contract_wire_usage(
      invocation,
    ).unwrap()
    let exact = Int32::max(observation_bytes, invocation_bytes)
    for bytes in [exact, exact - 1] {
      let required = client_invocation_source_metadata_growth(
        [source],
        bytes,
        nodes,
      ).unwrap()
      assert_eq(issue(source, bytes, required) is Ok(_), bytes == exact)
    }
    assert_eq(@resources.ledger_usage(ledger), usage)
  }
  @resources.settle_reservation(ledger, reservation).unwrap()
  assert_false(
    @resources.ledger_usage_has_pending_resources(
      @resources.ledger_usage(ledger),
    ),
  )
}
