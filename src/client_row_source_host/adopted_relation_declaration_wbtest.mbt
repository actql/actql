///|
fn adopted_relation_environment_fixture(
  catalog : String,
) -> (Bytes, @environment.WireEnvironment) {
  let prefix = "{\"command_contracts\":[],\"connector_capabilities\":[],\"connector_catalogs\":[" +
    catalog +
    "],\"contract_registry\":[],"
  let suffix = "\"host_policy_profile\":{},\"mapping_contracts\":[],\"model_task_contracts\":[],\"schema_snapshots\":[],\"source_views\":[],\"version\":\"actql-check-environment/0.1\"}"
  let cid = "sha256:" + @sha.hex(@utf8.encode(prefix + suffix))
  let original = @utf8.encode(
    prefix + "\"evidence_bundle_cid\":\"" + cid + "\"," + suffix,
  )
  (
    original,
    @environment.read(original, cid, {
      max_bytes: Int32::max(65536, original.length()),
      max_nodes: 8192,
      max_depth: 64,
      max_members: 32,
    }).unwrap(),
  )
}

///|
test "an adopted Relation declaration separates workspace and exact Catalog retention" {
  let view = saved_relation_view()
  let classifications = Some([@environment.Public])
  let original_declaration = generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [view],
    relation_restore_limits,
    classifications~,
  ).unwrap()
  let (bytes, environment) = adopted_relation_environment_fixture(
    original_declaration.catalog,
  )
  let charges = []
  let read = adopted_relation_catalog_read(environment, bytes, (r, e, live) => {
    charges.push((r, e, live))
    true
  })
  let generate = adopted => {
    generate_funded_relation_row_declaration(
      "content-fixture",
      "fixture",
      "fixture/0.1",
      [view],
      _ => Err(RowHostIssue::InvalidSpecification),
      issue => issue,
      classifications~,
      adopted=Some(adopted),
      retain_unadopted=_ => Err(RowHostIssue::InvalidSpecification),
    )
  }
  let result = generate(read).unwrap()
  assert_eq(result.catalog, original_declaration.catalog)
  assert_eq(result.catalog_cid, original_declaration.catalog_cid)
  assert_eq(result.view_bodies, original_declaration.view_bodies)
  assert_eq(charges.length(), 3)
  let (retained, working, live) = charges[1]
  assert_true(charges[0].0 == 0L && !charges[0].2)
  assert_true(retained > 0L && working > retained && !live)
  assert_eq(charges[2], (retained, retained, true))
  let mut retained_calls = 0
  let short = adopted_relation_catalog_read(environment, bytes, (_, e, live) => {
    if live {
      retained_calls += 1
    }
    e <= working - 1L
  })
  assert_true(generate(short) is Err(Physical(ExecutionLimit)))
  assert_eq(retained_calls, 0)
}

///|
test "a different original cannot supply a Relation declaration workspace quote" {
  let view = saved_relation_view()
  let declaration = generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [view],
    relation_restore_limits,
  ).unwrap()
  let (bytes, environment) = adopted_relation_environment_fixture(
    declaration.catalog,
  )
  let foreign = @utf8.encode(
    @utf8.decode_lossy(bytes).replace(
      old="content-fixture",
      new="content-foreign",
    ),
  )
  assert_eq(foreign.length(), bytes.length())
  assert_true(foreign != bytes)
  let mut declarations = 0
  let fund = (_, _, live) => {
    if live {
      declarations += 1
    }
    true
  }
  let changed = { ..view, schema_cid: "sha256:" + "0".repeat(64), }
  let wrong_bytes = adopted_relation_catalog_read(environment, foreign, fund)
  assert_true(
    generate_funded_relation_row_declaration(
      "content-fixture",
      "fixture",
      "fixture/0.1",
      [view],
      _ => Ok(()),
      issue => issue,
      adopted=Some(wrong_bytes),
    )
    is Err(ForeignDeclaration),
  )
  let read = adopted_relation_catalog_read(environment, bytes, fund)
  assert_true(
    read.generate("content-fixture", "fixture", "fixture/0.1", [changed])
    is None,
  )
  assert_eq(declarations, 0)
}

///|
test "wide adopted Relation quotes original field geometry on a bounded Read" {
  let schema = Json::object(
    Map::from_array(
      Array::makei(481, index => {
        (
          "field_\{index}_" +
          (if index == 480 { "é" } else { "x" }).repeat(230),
          { "nullable": false, "type": "string" },
        )
      }),
    ),
  )
  let canonical = @identity.from_json(schema, 8192, 16, 262144)
  let schema_wire = @identity.stringify_value(canonical, 262144, 8192, 16)
  let schema_cid = @identity.cid_value(canonical, 262144, 8192, 16)
  let view = { ..saved_relation_view(), schema_wire, schema_cid, }
  let declaration = generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [view],
    relation_restore_limits,
  ).unwrap()
  assert_true(declaration.catalog.length() > 131072)
  let (bytes, environment) = adopted_relation_environment_fixture(
    declaration.catalog,
  )
  let read_limit = 96L * 1048576L
  let mut peak = 0L
  let read = adopted_relation_catalog_read(environment, bytes, (_, working, _) => {
    peak = Int64::max(peak, working)
    working <= read_limit
  })
  let generate = adopted => {
    generate_funded_relation_row_declaration(
      "content-fixture",
      "fixture",
      "fixture/0.1",
      [view],
      _ => Err(RowHostIssue::InvalidSpecification),
      issue => issue,
      adopted=Some(adopted),
    )
  }
  let result = generate(read).unwrap()
  assert_eq(result.catalog_cid, declaration.catalog_cid)
  assert_eq(result.catalog, declaration.catalog)
  assert_eq(result.view_bodies, declaration.view_bodies)
  let mut retained = false
  let short = adopted_relation_catalog_read(environment, bytes, (
    _,
    working,
    survives,
  ) => {
    retained = retained || survives
    working < peak
  })
  assert_true(generate(short) is Err(Physical(ExecutionLimit)))
  assert_false(retained)
}
