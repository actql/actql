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
      max_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
      max_members: 32,
    }).unwrap(),
  )
}

///|
test "an adopted Relation declaration separates workspace and exact Catalog retention" {
  let view = saved_relation_view()
  let original_declaration = generate_relation_row_declaration(
    "content-fixture",
    "fixture",
    "fixture/0.1",
    [view],
    relation_restore_limits,
  ).unwrap()
  let (bytes, environment) = adopted_relation_environment_fixture(
    original_declaration.catalog,
  )
  let charges = []
  let read = adopted_relation_catalog_read(environment, bytes, (r, e, live) => {
    charges.push((r, e, live))
    true
  })
  let result = read
    .generate("content-fixture", "fixture", "fixture/0.1", [view])
    .unwrap()
    .unwrap()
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
  assert_true(
    short.generate("content-fixture", "fixture", "fixture/0.1", [view])
    is Some(Err(Physical(ExecutionLimit))),
  )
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
  let foreign = @utf8.encode("{}")
  let mut declarations = 0
  let fund = (_, _, live) => {
    if live {
      declarations += 1
    }
    true
  }
  let changed = { ..view, schema_cid: "sha256:" + "0".repeat(64), }
  for
    (read, input) in [
      (adopted_relation_catalog_read(environment, foreign, fund), view),
      (adopted_relation_catalog_read(environment, bytes, fund), changed),
    ] {
    assert_true(
      read.generate("content-fixture", "fixture", "fixture/0.1", [input])
      is None,
    )
  }
  assert_eq(declarations, 0)
}
