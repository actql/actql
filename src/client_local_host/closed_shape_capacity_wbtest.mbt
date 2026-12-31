///|
test "closed checked Values derive their row envelopes" {
  let assets = @publication_host.client_local_product_assets()
  let environment = @publication_host.admit_client_check_environment(
    assets.environment,
    "sha256:4ca19033465f664fef34cbfa33dabbb397d0293ffd6f9bf554f1f2635a99d9d6",
    { text_time: true, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  for (width, rows) in [(101, 0), (101, 1), (1, 101)] {
    let schema = []
    let cells = []
    let fields = []
    for field in 0..<width {
      let name = "\"v" + field.to_string() + "\""
      fields.push(name)
      schema.push(name + ":{\"type\":\"number\",\"nullable\":false}")
      cells.push(name + ":0")
    }
    let row = "{" + cells.join(",") + "}"
    let data = Array::make(rows, row).join(",")
    let document = "{\"version\":\"actql/0.1\",\"id\":\"closed-shape\",\"stages\":[{\"id\":\"main\",\"inputs\":{},\"steps\":[{\"as\":\"v\",\"values\":{\"schema\":{" +
      schema.join(",") +
      "},\"rows\":[" +
      data +
      "]}}],\"results\":{\"rows\":{\"from\":\"v\",\"fields\":[" +
      fields.join(",") +
      "]}}}],\"results\":{\"answer\":{\"from\":{\"stage\":\"main\",\"result\":\"rows\"}}}}"
    let result = @publication_host.prepare_effect_free_client_program(
      document,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    )
    let prepared = result.unwrap()
    assert_eq(
      @publication_host.prepared_client_values_max_rows(prepared),
      Int32::max(1, rows),
    )
    let sequences = prepare_client_local_sequences_owned(
        Pure(prepared),
        prepare_installed_sequence_contracts(
          assets.registry,
          assets.values,
          Some(assets.fragment),
          assets.ordered,
        ).unwrap(),
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        complete_input_rows=None,
      )
      .to_option()
      .unwrap()
    let plan = client_local_capacity_plan(
      sequences,
      @publication_host.prepared_client_values_max_rows(prepared),
      scalar_values=true,
      graph=Some(@publication_host.prepared_client_graph(prepared)),
    )
    assert_eq(plan.imports.wire.max_columns, width)
    assert_eq(plan.metadata.schema.max_fields, width)
    assert_eq(plan.execution.rows.max_rows, Int32::max(1, rows))
    if rows == 0 {
      let demand = plan.scalar_demand.unwrap()
      assert_eq(demand.rows, 1)
      assert_eq(demand.value_nodes, width + 1)
      assert_true(
        physical_equal(demand.original, plan.schema_inventory.unwrap()),
      )
      assert_true(
        client_local_capacity_plan_matches(
          plan,
          sequences,
          @publication_host.prepared_client_values_max_rows(prepared),
        ),
      )
    }
    assert_true(
      prepare_installed_zero_acquisition_plan(
        Pure(prepared),
        prepare_installed_sequence_contracts(
          assets.registry,
          assets.values,
          Some(assets.fragment),
          assets.ordered,
        ).unwrap(),
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        BuiltModels([]),
        NoEffectContent,
      ).to_option()
      is Some(_),
    )
    println(
      "CLOSED_SHAPE width=\{width} rows=\{rows} nodes=\{plan.values.max_nodes}",
    )
  }
}

///|
fn relation_row_policy_environment(
  ceiling : Int32?,
) -> @checked.CheckEnvironment raise {
  let source = @json.parse(
    @publication_host.client_local_product_assets().environment,
  )
  guard source is Object(fields) &&
    fields["host_policy_profile"] is Object(profile) &&
    profile["capacity"] is Object(capacity) else {
    fail("Local fixture capacity")
  }
  fields.remove("evidence_bundle_cid")
  capacity["max_artifact_rows"] = Json(1001)
  match ceiling {
    None => ignore(capacity.remove("max_relation_output_rows"))
    Some(rows) => capacity["max_relation_output_rows"] = Json(rows)
  }
  let body = @identity.from_json(source, 100000, 100, 1000000)
  let cid = @identity.cid_value(body, 1000000, 100000, 100)
  fields["evidence_bundle_cid"] = Json(cid)
  let wire = @identity.stringify_value(
    @identity.from_json(source, 100000, 100, 1000000),
    1000000,
    100000,
    100,
  )
  @publication_host.admit_local_relation_check_environment(wire, cid).unwrap()
}

///|
fn preparation_with_relation_row_policy(
  cross_join : Bool,
  ceiling : Int32?,
) -> Result[
  @publication_host.PreparedClientProgram,
  @publication_host.ClientProgramPreparationIssue,
] raise {
  fn values(name : String, field : String, count : Int32) -> String {
    let schema = "\"" + field + "\":{\"type\":\"number\",\"nullable\":false}"
    let row = "{\"" + field + "\":0}"
    "{\"as\":\"" +
    name +
    "\",\"values\":{\"schema\":{" +
    schema +
    "},\"rows\":[" +
    Array::make(count, row).join(",") +
    "]}}"
  }
  let steps = if cross_join {
    let join =
      #|,{"as":"out","from":"a","cross_join":{"with":"b","select":{"id":"left.left_id"}}}
    values("a", "left_id", 11) + "," + values("b", "right_id", 91) + join
  } else {
    values("out", "id", 1001)
  }
  let prefix =
    #|{"version":"actql/0.1","id":"relation-ceiling","stages":[{"id":"s","inputs":{},"steps":[
  let suffix =
    #|],"results":{"r":{"from":"out","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"s","result":"r"}}}}
  @publication_host.prepare_effect_free_client_program(
    prefix + steps + suffix,
    Json,
    relation_row_policy_environment(ceiling),
    None,
    @publication_host.client_standard_program_preparation_limits(),
  )
}

///|
test "explicit Host relation ceiling rejects 1001 Values and Cross JOIN rows during preparation" {
  for cross_join in [false, true] {
    guard preparation_with_relation_row_policy(cross_join, Some(1000))
      is Err(Check(issue)) else {
      fail("explicit Host relation ceiling was bypassed")
    }
    assert_eq(@checked.diagnostic_category(issue), @checked.InvalidInput)
  }
}

///|
test "Values and Cross JOIN admit 1001 small rows without a Host relation ceiling" {
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  for cross_join in [false, true] {
    let prepared = preparation_with_relation_row_policy(cross_join, None).unwrap()
    assert_eq(@publication_host.prepared_client_values_max_rows(prepared), 1001)
    assert_true(
      prepare_installed_zero_acquisition_plan(
        Pure(prepared),
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        BuiltModels([]),
        NoEffectContent,
      ).to_option()
      is Some(_),
    )
  }
}
