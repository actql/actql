///|
let common_local_empty_journal : String =
  #|{"entries":[],"journal_cid":"sha256:e245b445e5014e5764dab4bf1b9ddc3b3abdf821ddf75950f9bee9df29007164","rule_catalog_cid":"sha256:f93d91b468d850cbc63a8c8350578af8431a2256eb2b1ef3f60586fdc640561d","version":"actql-normalization-journal/0.1"}

///|
test "same preparation restores its admitted journal without rebuilding typed evidence" {
  for
    (owner, expected_wire) in [
      (local_completed_sort_original(), common_local_sort_journal),
      (
        local_explicit_cast_original(
          text="SELECT ABS(CAST(-3 AS NUMBER)) AS value",
        ),
        common_local_empty_journal,
      ),
    ] {
    let original = issue_prepared_client_local_normalization(owner).unwrap()
    let evidence = prepared_client_local_normalization_evidence(owner, original).unwrap()
    let wire = @publication.run_evidence_value_json(evidence)
    let catalog = local_normalization_catalog_cid(original.audit)
    for _ in 0..<100 {
      let issued = issue_prepared_client_local_normalization(owner).unwrap()
      assert_true(physical_equal(original, issued))
      let restored = restore_prepared_client_local_normalization(
        owner, issued, wire, catalog,
      ).unwrap()
      assert_true(physical_equal(evidence, restored))
    }
    assert_eq(wire, expected_wire)
    let copy = { ..owner, }
    assert_true(
      restore_prepared_client_local_normalization(copy, original, wire, catalog)
      is Err(ForeignPreparation),
    )
    assert_true(
      restore_prepared_client_local_normalization(
        owner,
        original,
        wire + " ",
        catalog,
      )
      is Err(SubstitutedJournal),
    )
    assert_true(
      restore_prepared_client_local_normalization(
        owner,
        original,
        wire,
        client_local_completion_free_catalog_cid(),
      )
      is Err(ForeignCatalog),
    )
  }
}

///|
test "SQL searched and simple CASE journal the omitted ELSE at the checked occurrence" {
  for
    text in [
      "SELECT CASE WHEN TRUE THEN CAST(1 AS INT64) END AS value", "SELECT CASE 1 WHEN 1 THEN CAST(1 AS INT64) END AS value",
    ] {
    let owner = local_explicit_cast_original(text~)
    let original = issue_prepared_client_local_normalization(owner).unwrap()
    let evidence = prepared_client_local_normalization_evidence(owner, original).unwrap()
    let wire = @publication.run_evidence_value_json(evidence)
    let catalog = local_normalization_catalog_cid(original.audit)
    assert_eq(catalog, local_case_else_normalization_catalog_cid())
    assert_true(wire.contains("expression.case_implicit_else"))
    assert_true(wire.contains("int64"))
    assert_true(
      restore_prepared_client_local_normalization(
        owner, original, wire, catalog,
      )
      is Ok(_),
    )
    assert_true(
      restore_prepared_client_local_normalization(
        owner,
        original,
        wire,
        local_common_normalization_catalog_cid(),
      )
      is Err(ForeignCatalog),
    )
  }
}

///|
test "eight CASE entries share exact journal geometry for issuance and saved comparison" {
  let text = "SELECT " +
    [1, 2, 3, 4, 5, 6, 7, 8]
    .map(index => {
      "CASE WHEN " +
      index.to_string() +
      " > 0 THEN " +
      index.to_string() +
      " END AS c" +
      index.to_string()
    })
    .join(", ")
  let limits : ClientLocalNormalizationLimits = {
    max_work: 10000,
    max_wire_bytes: 10000,
    max_nodes: 1000,
    max_depth: 32,
  }
  let (prepared, work) = observe_prepare_client_local_normalization(
    local_explicit_cast_original(text~),
    limits,
  )
  let prepared = prepared.unwrap()
  assert_true(work > 0 && work <= limits.max_work)
  assert_eq(
    @checked.local_common_normalization_entry_count(prepared.inventory),
    8,
  )
  let construction = measure_client_local_normalization_construction(prepared).unwrap()
  assert_true(construction.complete.bytes > 1024)
  assert_true(construction.complete.nodes > 32)
  let value = finish_measured_prepared_client_local_normalization(
    prepared, construction,
  ).unwrap()
  let wire = @publication.run_evidence_value_json(value.evidence)
  assert_eq(@utf8.encode(wire).length(), construction.complete.bytes)
  let (cold, _) = observe_prepare_client_local_normalization(
    local_explicit_cast_original(text~),
    limits,
  )
  let cold = cold.unwrap()
  assert_eq(
    measure_client_local_normalization_construction(cold).unwrap().complete.bytes,
    construction.complete.bytes,
  )
  assert_true(admit_prepared_client_local_normalization(cold, wire) is Ok(_))
  assert_true(
    admit_prepared_client_local_normalization(cold, wire + " ")
    is Err(SubstitutedJournal),
  )
  for
    smaller in [
      { ..limits, max_wire_bytes: construction.complete.bytes - 1, },
      { ..limits, max_nodes: construction.complete.nodes - 1, },
    ] {
    let (refused, _) = observe_prepare_client_local_normalization(
      local_explicit_cast_original(text~),
      smaller,
    )
    assert_true(
      measure_client_local_normalization_construction(refused.unwrap())
      is Err(_),
    )
  }
}

///|
test "fresh fixed scalar Join Group and ordinary Sort share one normalization identity" {
  for
    original in [
      local_explicit_cast_original(
        text="SELECT ABS(CAST(-3 AS NUMBER)) AS value",
      ),
      local_explicit_cast_original(text=local_join_public_sql),
      local_explicit_cast_original(text=local_decimal_sum_public_sql),
      local_explicit_cast_original(
        text="SELECT 1 AS k, COUNT(*) AS n GROUP BY k ORDER BY k ASC NULLS LAST",
      ),
    ] {
    let proof = issue_prepared_client_local_normalization(original).unwrap()
    assert_eq(
      local_normalization_catalog_cid(proof.audit),
      local_common_normalization_catalog_cid(),
    )
    assert_eq(
      @publication.run_evidence_value_json(
        prepared_client_local_normalization_evidence(original, proof).unwrap(),
      ),
      common_local_empty_journal,
    )
    assert_true(
      physical_equal(
        proof,
        issue_prepared_client_local_normalization(original).unwrap(),
      ),
    )
  }
}

///|
test "common Join audit keeps original Default and Supplied values without a new catalog" {
  let declarations = "{\"cap\":{\"type\":\"int64\",\"nullable\":false,\"default\":\"4\"}}"
  let text = "WITH left_rows AS (SELECT @cap AS id), right_rows AS (SELECT @cap AS id) SELECT l.id AS id FROM left_rows AS l JOIN right_rows AS r ON l.id = r.id MAX_OUTPUT_ROWS 4"
  let defaulted = local_supplied_parameter_preparation(
    @source_frontend.Sql,
    declarations,
    None,
    text~,
  )
  let supplied = local_supplied_parameter_preparation(
    @source_frontend.Sql,
    declarations,
    Some("{\"cap\":\"4\"}"),
    text~,
  )
  let proof = issue_prepared_client_local_normalization(defaulted).unwrap()
  let other = issue_prepared_client_local_normalization(supplied).unwrap()
  assert_eq(
    local_parameter_values_identity(defaulted),
    local_parameter_values_identity(supplied),
  )
  assert_true(
    @parameter.bound_value_at(local_default_bound_values(defaulted), 0).unwrap().origin
    is @parameter.Default,
  )
  assert_true(
    @parameter.bound_value_at(local_default_bound_values(supplied), 0).unwrap().origin
    is @parameter.Supplied,
  )
  assert_eq(
    @publication.run_evidence_value_json(
      prepared_client_local_normalization_evidence(defaulted, proof).unwrap(),
    ),
    common_local_empty_journal,
  )
  assert_eq(
    @publication.run_evidence_value_json(
      prepared_client_local_normalization_evidence(supplied, other).unwrap(),
    ),
    common_local_empty_journal,
  )
  assert_true(
    prepared_client_local_normalization_evidence(supplied, proof)
    is Err(ForeignPreparation),
  )
}

///|
let common_local_sort_journal : String = "{\"entries\":[{\"authored\":\"[{\\\"dir\\\":\\\"asc\\\",\\\"field\\\":\\\"n\\\",\\\"nulls\\\":\\\"last\\\"}]\",\"canonical\":\"[{\\\"dir\\\":\\\"asc\\\",\\\"field\\\":\\\"n\\\",\\\"nulls\\\":\\\"last\\\"},{\\\"dir\\\":\\\"asc\\\",\\\"field\\\":\\\"key\\\",\\\"nulls\\\":\\\"last\\\"}]\",\"path\":\"$.stages[0].steps[2].sort\",\"rule\":\"sort.candidate_key_completion\"}],\"journal_cid\":\"sha256:e344b4ba74ce5e4e2f2608554e2a6a0fcfe0771a0050dd27b5fa8a8c4b238465\",\"rule_catalog_cid\":\"sha256:f93d91b468d850cbc63a8c8350578af8431a2256eb2b1ef3f60586fdc640561d\",\"version\":\"actql-normalization-journal/0.1\"}"

///|
test "common audit emits the real Sort completion and never substitutes empty evidence" {
  let original = local_completed_sort_original()
  let proof = issue_prepared_client_local_normalization(original).unwrap()
  guard proof.audit is Common(inventory, _) else {
    fail("same common audit expected")
  }
  assert_eq(@checked.local_common_normalization_entry_count(inventory), 1)
  let wire = @publication.run_evidence_value_json(
    prepared_client_local_normalization_evidence(original, proof).unwrap(),
  )
  assert_eq(wire, common_local_sort_journal)
  assert_true(
    restore_prepared_client_local_normalization(
      original,
      proof,
      wire,
      local_common_normalization_catalog_cid(),
    )
    is Ok(_),
  )
  assert_true(
    restore_prepared_client_local_normalization(
      original,
      proof,
      common_local_empty_journal,
      local_common_normalization_catalog_cid(),
    )
    is Err(SubstitutedJournal),
  )
  let foreign = local_completed_sort_original()
  assert_true(
    prepared_client_local_normalization_evidence(foreign, proof)
    is Err(ForeignPreparation),
  )
}

///|
test "legacy original restore keeps its exact issued catalogue after fresh defaults change" {
  let original = local_explicit_cast_original(text="SELECT ABS(-3) AS value")
  let old = _issue_prepared_client_legacy_local_normalization(original).unwrap()
  let old_wire = @publication.run_evidence_value_json(
    prepared_client_local_normalization_evidence(original, old).unwrap(),
  )
  assert_eq(old_wire, local_checked_expression_journal)
  assert_true(
    physical_equal(
      old,
      issue_prepared_client_local_normalization(original).unwrap(),
    ),
  )
  assert_true(
    restore_prepared_client_local_normalization(
      original, old, old_wire, local_checked_expression_catalog_cid,
    )
    is Ok(_),
  )
  let fresh = local_explicit_cast_original(text="SELECT ABS(-3) AS value")
  let current = issue_prepared_client_local_normalization(fresh).unwrap()
  assert_eq(
    local_normalization_catalog_cid(current.audit),
    local_common_normalization_catalog_cid(),
  )
  assert_true(
    restore_prepared_client_local_normalization(
      fresh, current, old_wire, local_checked_expression_catalog_cid,
    )
    is Err(ForeignCatalog),
  )
}

///|
test "one original public Join Group Sort and scalar Parameter combination has one common audit" {
  let declarations = "{\"cap\":{\"type\":\"number\",\"nullable\":false,\"default\":4}}"
  let text = "WITH left_rows AS (SELECT ABS(CAST(@cap AS NUMBER)) AS id), right_rows AS (SELECT ABS(CAST(@cap AS NUMBER)) AS id) SELECT l.id AS id, COUNT(*) AS n FROM left_rows AS l JOIN right_rows AS r ON l.id = r.id MAX_OUTPUT_ROWS 4 GROUP BY l.id ORDER BY n ASC NULLS LAST"
  for supplied in [None, Some("{\"cap\":4}")] {
    let owner = local_supplied_parameter_preparation(
      @source_frontend.Sql,
      declarations,
      supplied,
      text~,
    )
    let proof = issue_prepared_client_local_normalization(owner).unwrap()
    guard proof.audit is Common(inventory, _) else {
      fail("one common original expected")
    }
    assert_eq(
      local_normalization_catalog_cid(proof.audit),
      local_common_normalization_catalog_cid(),
    )
    assert_true(
      @checked.local_common_normalization_inventory_matches(
        inventory,
        @strategy.graph_program(owner.graph),
      ),
    )
    assert_true(@checked.local_common_normalization_entry_count(inventory) > 0)
  }
}

///|
test "common audit never supplies an int64 to Number CAST conversion" {
  let environment = admit_client_check_environment(
    run_materials_environment_wire,
    run_materials_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let declarations = @parameter.read_declarations(
    Some(
      scalar_profile_cursor(
        "{\"cap\":{\"type\":\"int64\",\"nullable\":false,\"default\":\"4\"}}",
      ),
    ),
    {
      max_parameters: 100,
      max_nodes: 1000,
      max_depth: 32,
      max_text_bytes: 10000,
    },
  ).unwrap()
  let context = @source_frontend.bind_query_context(
    [],
    @checked.checking_environment_cid(environment),
    parameter_declarations=Some(declarations),
  ).unwrap()
  let source = "WITH left_rows AS (SELECT ABS(CAST(@cap AS NUMBER)) AS id), right_rows AS (SELECT ABS(CAST(@cap AS NUMBER)) AS id) SELECT l.id AS id, COUNT(*) AS n FROM left_rows AS l JOIN right_rows AS r ON l.id = r.id MAX_OUTPUT_ROWS 4 GROUP BY l.id ORDER BY n ASC NULLS LAST"
  assert_true(
    @source_frontend.lower(source, @source_frontend.Sql, Some(context))
    is Err(
      QueryLowering(
        BindingPreparation(
          LocalProgram(
            Pipeline(
              _,
              {
                kind: Operation(Expression(UnsupportedSigned64ToNumberCast)),
                ..
              },
            ),
          ),
        ),
      ),
    ),
  )
}
