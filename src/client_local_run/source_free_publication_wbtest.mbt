///|
// Test input captured from the installed Local default policy selector for
// a source-free request, including its finite Graph construction ceilings.
let s7_local_memory_environment : String =
  #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"evidence_bundle_cid":"sha256:738a87cd0899ff9a3d27dee04de8ebb955d9d9c46b6eeba50c84697e8e1169bc","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_analytic_frame_memberships":1000,"max_analytic_input_wire_bytes":1000,"max_analytic_output_wire_bytes":1000,"max_analytic_partition_wire_bytes":1000,"max_artifact_bytes":1000,"max_artifact_rows":2097152,"max_effect_items":1000,"max_file_listing_items":2097152,"max_graph_construction_edges":1000,"max_graph_construction_input_rows":1000,"max_graph_construction_nodes":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":65536,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":2097152,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"},"text_time_evaluation":{"max_input_codepoints":4096,"max_input_utf8_bytes":16384,"max_output_bytes":1048576,"max_pattern_bytes":4096,"max_replacements":4096,"version":"actql-text-time-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}

///|
fn exercise_source_free_named_publication(
  source_text : String,
  expected_rows : Array[String],
  expected_storage : String,
  expected_fields : Array[String],
  check_memory : (String, String, String) -> Unit raise,
  unordered~ : Bool = false,
  expected_failure~ : (String, Int32, Int32)? = None,
  expected_start_refusal~ : (String, Int32)? = None,
  values_max_rows~ : Int32? = None,
  original~ : (
    @input.LocalSubmittedPreparation,
    @host.ClientSubmissionReferenceRecord,
  )? = None,
  prepare~ : ((@input.LocalPreparedInput) -> TaskFixture)? = None,
  capture~ : ((TaskFixture, @host.PublicationOutputExport, String) -> Unit raise)? = None,
  before_compute~ : ((TaskFixture) -> Unit raise)? = None,
) -> Unit raise {
  let assets = @host.client_local_product_assets()
  let input = match original {
    Some((submitted, _)) => @input.local_submitted_preparation_input(submitted)
    None =>
      match
        prepare_ordinary_product_test_input(
          source_text,
          s7_local_memory_environment,
          local_profiles=true,
          values_max_rows~,
        ) {
        Ok(value) => value
        Err(Preparation(Check(diagnostic))) =>
          raise @checked.diagnostic_cause(diagnostic)
        Err(Preparation(_)) =>
          fail("ordinary product program preparation refused")
        Err(Frontend(_)) => fail("ordinary product frontend refused")
        Err(_) =>
          fail("ordinary product input preparation refused before compilation")
      }
  }
  let plan = match prepare {
    Some(make) => make(input)
    None => plan(input, "original-policy-run", original~)
  }
  let current = account(Allow)
  if before_compute is Some(check) {
    check(plan)
  }
  let installed = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let prepared = plan.prepared
  let requirements = @local.prepare_source_free_runtime_requirements_result(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let setup = @local.open_source_free_local_retained_host(
    prepared,
    installed,
    assets.values,
    1L,
    0L,
    0L,
    0L,
    requirements=Some(requirements),
    fragment_body=Some(assets.fragment),
    ordered_body=assets.ordered,
    provider_factory=@installed_families.providers,
  ).unwrap()
  let run = @driver.dispatch_driver_run(@builtin.configured_host_driver(setup))
  @strategy.require_captured_task_activation(run)
  let root = @strategy.captured_dag_ledger(run)
  let host : PackagedFixture = { plan, setup, }
  let limits : @host.PublicationOutputExportLimits = {
    max_result_fields: 100,
    max_result_mapping_work: 100000,
    max_result_order_work: 1000000,
    max_result_workspace_entries: 100000,
    max_rows: 100000,
    values: {
      max_nodes: 10000,
      max_text_bytes: 65536,
      max_depth: 64,
      max_work: 100000,
    },
    payload_wire: {
      max_columns: 100,
      max_order_work: 1000000,
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 64,
    },
    logical_wire: {
      max_columns: 100,
      max_order_work: 1000000,
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 64,
    },
    schema: {
      max_fields: 100,
      max_bytes: 65536,
      max_nodes: 10000,
      max_depth: 64,
    },
    max_batch_bytes: 65536,
  }
  exercise_packaged_compute(
    host,
    plan,
    expected_rows,
    32,
    minimum_tasks=1,
    unordered~,
    expected_failure~,
    expected_start_refusal~,
    current~,
    on_result=(completed, operations) => {
      let bridge = @execution.prepare_managed_publication_bridge(
        completed,
        (operations.material)().unwrap(),
        limits.max_rows,
        limits.values,
        100000,
        65536,
      ).unwrap()
      assert_eq((operations.output_rows)(), expected_rows.length())
      for index in 0..<expected_rows.length() {
        let row = (operations.output_row)(index).unwrap()
        @execution.append_managed_publication_bridge_wire(bridge, row, {
          max_bytes: 65536,
          max_nodes: 10000,
          max_depth: 64,
          max_text_bytes: 65536,
        }).unwrap()
      }
      let output = @execution.finish_managed_publication_bridge(bridge).unwrap()
      let transform = @host.start_captured_managed_result_publication_export(
        fixture_dag(host),
        0,
        completed,
        bridge,
        output,
        limits,
        max_pins=10,
      ).unwrap()
      let mut done = false
      for _ in 0..<1000 {
        if transform.advance(1).unwrap().0 {
          done = true
          break
        }
      }
      assert_true(done)
      let exported = transform.finish().unwrap()
      // The existing codec emits a canonical rows array in chunks, including
      // its final tail. A transport chunk is not a single SDK row.
      let bytes = StringBuilder()
      let mut eof = false
      for _ in 0..<(expected_rows.length() + 3) {
        match exported.next().unwrap() {
          Some(chunk) => bytes.write_string(chunk)
          None => {
            eof = true
            break
          }
        }
      }
      assert_true(eof)
      bytes.write_string(exported.finish().unwrap())
      // Declared field order is a separate checked contract from canonical payload keys.
      if unordered {
        guard @json.parse(bytes.to_string()) is Array(actual) &&
          @json.parse(expected_storage) is Array(expected) else {
          fail("the original Result must deliver rows")
        }
        assert_packaged_memory_rows(actual, expected, true)
      } else {
        assert_eq(bytes.to_string(), expected_storage)
      }
      assert_eq(exported.row_count().unwrap(), expected_rows.length())
      assert_eq(exported.result_fields().unwrap(), expected_fields)
      guard @host.client_task_compilation_result_names(plan.compilation)
        is [name] else {
        fail("expected one original named Result")
      }
      check_memory(
        name,
        bytes.to_string(),
        exported.result_schema_wire().unwrap(),
      )
      if capture is Some(save) {
        save(plan, exported, bytes.to_string())
      }
      exported.cancel()
      @execution.close_managed_publication_bridge(bridge)
    },
  )
  assert_eq(@resources.ledger_usage(root).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(root).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(root).reserved_execution_bytes, 0L)
  assert_eq(@resources.ledger_usage(root).reserved_transfer_bytes, 0L)
}

///|
test "source-free SELECT one exports the original managed Result" {
  exercise_source_free_named_publication(
    "SELECT 1 AS n",
    ["{\"n\":1}"],
    "[{\"n\":1}]",
    ["n"],
    (_, _, _) => (),
  )
}

///|
fn check_original_s7_named_publication(
  source_text : String,
  expected_rows : Array[String],
  expected_storage : String,
  expected_fields : Array[String],
  expected_schema : String,
  unordered~ : Bool = false,
) -> Unit raise {
  exercise_source_free_named_publication(
    source_text,
    expected_rows,
    expected_storage,
    expected_fields,
    (name, _, schema) => {
      assert_eq(name, "answer")
      assert_eq(schema, expected_schema)
    },
    unordered~,
  )
}

///|
test "S7 original compat-01 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) FROM r |> WHERE v >= 10 |> EXTEND id + v AS x |> SET x = x + 1 |> RENAME x AS score |> DROP v |> AS a |> SELECT a.id, a.score |> ORDER BY id DESC |> LIMIT 2 OFFSET 1
  let storage =
    #|[{"id":2,"score":23},{"id":1,"score":12}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"score":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"id\":2,\"score\":23}", "{\"id\":1,\"score\":12}"],
    storage,
    ["id", "score"],
    schema,
  )
}

///|
test "S7 original compat-02 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT n, p FROM UNNEST([10,20,30]) AS n WITH OFFSET AS p ORDER BY p
  let storage =
    #|[{"n":10,"p":0},{"n":20,"p":1},{"n":30,"p":2}]
  let schema =
    #|{"n":{"nullable":false,"type":"number"},"p":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"n\":10,\"p\":0}", "{\"n\":20,\"p\":1}", "{\"n\":30,\"p\":2}"],
    storage,
    ["n", "p"],
    schema,
  )
}

///|
test "S7 original compat-03 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT n FROM UNNEST(ARRAY<STRING>[]) AS n
  let storage =
    #|[]
  let schema =
    #|{"n":{"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    text,
    [],
    storage,
    ["n"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-04 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT NULL = 1 AS cmp, NULL AND FALSE AS a, NULL OR TRUE AS o, COALESCE(NULL, 'x') AS fallback, SAFE_DIVIDE(12,0) AS div
  let storage =
    #|[{"a":false,"cmp":null,"div":null,"fallback":"x","o":true}]
  let schema =
    #|{"a":{"nullable":true,"type":"boolean"},"cmp":{"nullable":true,"type":"boolean"},"div":{"nullable":true,"type":"number"},"fallback":{"max_utf8_bytes":1,"nullable":false,"type":"string"},"o":{"nullable":true,"type":"boolean"}}
  check_original_s7_named_publication(
    text,
    ["{\"cmp\":null,\"a\":false,\"o\":true,\"fallback\":\"x\",\"div\":null}"],
    storage,
    ["cmp", "a", "o", "fallback", "div"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-05 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT LENGTH('寿司😀') AS chars, BYTE_LENGTH('寿司😀') AS bytes, '寿司😀' LIKE '寿__' AS matched, TRIM('  x ' ) AS trimmed
  let storage =
    #|[{"bytes":10,"chars":3,"matched":true,"trimmed":"x"}]
  let schema =
    #|{"bytes":{"nullable":false,"type":"number"},"chars":{"nullable":false,"type":"number"},"matched":{"nullable":false,"type":"boolean"},"trimmed":{"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    text,
    ["{\"chars\":3,\"bytes\":10,\"matched\":true,\"trimmed\":\"x\"}"],
    storage,
    ["chars", "bytes", "matched", "trimmed"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-06 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT CAST('9007199254740993' AS INT64) AS n, MOD(9007199254740993, 2) AS rem, DIV(9007199254740993, 2) AS half
  let storage =
    #|[{"half":"4503599627370496","n":"9007199254740993","rem":"1"}]
  let schema =
    #|{"half":{"nullable":false,"type":"int64"},"n":{"nullable":false,"type":"int64"},"rem":{"nullable":false,"type":"int64"}}
  check_original_s7_named_publication(
    text,
    ["{\"n\":\"9007199254740993\",\"rem\":\"1\",\"half\":\"4503599627370496\"}"],
    storage,
    ["n", "rem", "half"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-07 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT CAST('0.10' AS DECIMAL(8,2)) + CAST('0.20' AS DECIMAL(8,2)) AS sum
  let storage =
    #|[{"sum":"0.30"}]
  let schema =
    #|{"sum":{"nullable":false,"precision":9,"scale":2,"type":"decimal"}}
  check_original_s7_named_publication(
    text,
    ["{\"sum\":\"0.30\"}"],
    storage,
    ["sum"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-08 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT UNIX_SECONDS(CAST('1969-12-31T23:59:59.999999999Z' AS TIMESTAMP)) AS sec, TIMESTAMP_DIFF(TIMESTAMP '2026-01-01 00:00:00.000003+00', TIMESTAMP '2026-01-01 00:00:00.000001+00', MICROSECOND) AS micros
  let storage =
    #|[{"micros":"2","sec":"-1"}]
  let schema =
    #|{"micros":{"nullable":false,"type":"int64"},"sec":{"nullable":false,"type":"int64"}}
  check_original_s7_named_publication(
    text,
    ["{\"sec\":\"-1\",\"micros\":\"2\"}"],
    storage,
    ["sec", "micros"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-09 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT id, v, x FROM r JOIN (SELECT 2 AS id, 7 AS x) USING(id)
  let storage =
    #|[{"id":2,"v":20,"x":7}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"v":{"nullable":false,"type":"number"},"x":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"id\":2,\"v\":20,\"x\":7}"],
    storage,
    ["id", "v", "x"],
    schema,
    unordered=true,
  )
}

///|
test "grouped singleton joins publish in either grouping notation" {
  let source =
    #|WITH a AS (SELECT 1 AS x, 20 AS y), b AS (SELECT 1 AS k), c AS (SELECT 1 AS z) SELECT *, COUNT(*) AS n FROM a JOIN b ON a.x = b.k JOIN c ON b.k = c.z GROUP BY
  let result =
    #|{"x":1,"y":20,"k":1,"z":1,"n":1}
  let storage =
    #|[{"k":1,"n":1,"x":1,"y":20,"z":1}]
  let schema =
    #|{"k":{"nullable":false,"type":"number"},"n":{"nullable":false,"type":"number"},"x":{"nullable":false,"type":"number"},"y":{"nullable":false,"type":"number"},"z":{"nullable":false,"type":"number"}}
  for grouping in ["4, 3, 2, 1", "c.z, b.k, a.y, a.x"] {
    check_original_s7_named_publication(
      source + " " + grouping + " ORDER BY x",
      [result],
      storage,
      ["x", "y", "k", "z", "n"],
      schema,
    )
  }
}

///|
test "S7 original compat-10 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT r.id, q.x FROM r LEFT JOIN (SELECT 2 AS id, 7 AS x) q ON r.id = q.id ORDER BY r.id
  let storage =
    #|[{"id":1,"x":null},{"id":2,"x":7},{"id":3,"x":null}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"x":{"nullable":true,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"id\":1,\"x\":null}", "{\"id\":2,\"x\":7}", "{\"id\":3,\"x\":null}"],
    storage,
    ["id", "x"],
    schema,
  )
}

///|
test "S7 original compat-11 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT 1 AS n, 'a' AS s UNION ALL BY NAME SELECT 'b' AS s, 2 AS n ORDER BY n
  let storage =
    #|[{"n":1,"s":"a"},{"n":2,"s":"b"}]
  let schema =
    #|{"n":{"nullable":false,"type":"number"},"s":{"max_utf8_bytes":1,"nullable":false,"type":"string"}}
  check_original_s7_named_publication(
    text,
    ["{\"n\":1,\"s\":\"a\"}", "{\"n\":2,\"s\":\"b\"}"],
    storage,
    ["n", "s"],
    schema,
  )
}

///|
test "S7 original compat-12 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT n FROM UNNEST([1,2,2,3]) AS n INTERSECT DISTINCT SELECT n FROM UNNEST([2,3,4]) AS n ORDER BY n
  let storage =
    #|[{"n":2},{"n":3}]
  let schema =
    #|{"n":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"n\":2}", "{\"n\":3}"],
    storage,
    ["n"],
    schema,
  )
}

///|
test "S7 original compat-13 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT n FROM UNNEST([1,2,2,3]) AS n EXCEPT DISTINCT SELECT n FROM UNNEST([2,4]) AS n ORDER BY n
  let storage =
    #|[{"n":1},{"n":3}]
  let schema =
    #|{"n":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"n\":1}", "{\"n\":3}"],
    storage,
    ["n"],
    schema,
  )
}

///|
test "S7 original compat-14 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT v, COUNT(*) AS n, SUM(id) AS s, COUNTIF(id > 1) AS c FROM r GROUP BY v HAVING COUNT(*) > 1
  let storage =
    #|[{"c":2,"n":2,"s":5,"v":20}]
  let schema =
    #|{"c":{"nullable":false,"type":"number"},"n":{"nullable":false,"type":"number"},"s":{"nullable":true,"type":"number"},"v":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"v\":20,\"n\":2,\"s\":5,\"c\":2}"],
    storage,
    ["v", "n", "s", "c"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-15 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT v, COUNT(*) AS n FROM r GROUP BY ROLLUP(v) ORDER BY v NULLS LAST
  let storage =
    #|[{"n":1,"v":10},{"n":2,"v":20},{"n":3,"v":null}]
  let schema =
    #|{"n":{"nullable":false,"type":"number"},"v":{"nullable":true,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"v\":10,\"n\":1}", "{\"v\":20,\"n\":2}", "{\"v\":null,\"n\":3}"],
    storage,
    ["v", "n"],
    schema,
  )
}

///|
test "S7 original compat-16 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT id, v, ROW_NUMBER() OVER w AS rn FROM r QUALIFY rn = 1 WINDOW w AS (PARTITION BY v ORDER BY id) ORDER BY id
  let storage =
    #|[{"id":1,"rn":1,"v":10},{"id":2,"rn":1,"v":20}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"rn":{"nullable":false,"type":"number"},"v":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"id\":1,\"v\":10,\"rn\":1}", "{\"id\":2,\"v\":20,\"rn\":1}"],
    storage,
    ["id", "v", "rn"],
    schema,
  )
}

///|
test "S7 original compat-17 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT (SELECT v FROM r WHERE id = 2) AS scalar
  let storage =
    #|[{"scalar":20}]
  let schema =
    #|{"scalar":{"nullable":true,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"scalar\":20}"],
    storage,
    ["scalar"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-18 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT (SELECT v FROM r WHERE id = 99) AS scalar
  let storage =
    #|[{"scalar":null}]
  let schema =
    #|{"scalar":{"nullable":true,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"scalar\":null}"],
    storage,
    ["scalar"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-19 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT id FROM r WHERE v IN (SELECT v FROM r WHERE v = 20) ORDER BY id
  let storage =
    #|[{"id":2},{"id":3}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"id\":2}", "{\"id\":3}"],
    storage,
    ["id"],
    schema,
  )
}

///|
test "S7 original compat-20 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT a.id FROM r a WHERE EXISTS (SELECT b.v FROM r b WHERE b.v = a.v) ORDER BY a.id
  let storage =
    #|[{"id":1},{"id":2},{"id":3}]
  let schema =
    #|{"id":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"id\":1}", "{\"id\":2}", "{\"id\":3}"],
    storage,
    ["id"],
    schema,
  )
}

///|
test "S7 original compat-21 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) FROM r |> ASSERT UNIQUE BY (id) |> AGGREGATE ARRAY_AGG(v ORDER BY id DESC) AS vals
  let storage =
    #|[{"vals":[20,20,10]}]
  let schema =
    #|{"vals":{"items":{"nullable":false,"type":"number"},"nullable":false,"type":"array"}}
  check_original_s7_named_publication(
    text,
    ["{\"vals\":[20,20,10]}"],
    storage,
    ["vals"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-22 exports its named Result with the original schema and rows" {
  let text =
    #|WITH r AS (SELECT 'east' AS side, 1 AS v UNION ALL SELECT 'west',2 UNION ALL SELECT 'west',3) FROM r |> PIVOT(SUM(v) FOR side IN ('east','west'))
  let storage =
    #|[{"east":1,"west":5}]
  let schema =
    #|{"east":{"nullable":true,"type":"number"},"west":{"nullable":true,"type":"number"}}
  check_original_s7_named_publication(
    text,
    ["{\"east\":1,\"west\":5}"],
    storage,
    ["east", "west"],
    schema,
    unordered=true,
  )
}

///|
test "S7 original compat-38 exports its named Result with the original schema and rows" {
  let text =
    #|SELECT a.n AS l, b.m AS r FROM (SELECT 1 AS n UNION ALL SELECT 2) a CROSS JOIN (SELECT 3 AS m UNION ALL SELECT 4) b MAX_OUTPUT_ROWS 4 ORDER BY l, r
  let storage =
    #|[{"l":1,"r":3},{"l":1,"r":4},{"l":2,"r":3},{"l":2,"r":4}]
  let schema =
    #|{"l":{"nullable":false,"type":"number"},"r":{"nullable":false,"type":"number"}}
  check_original_s7_named_publication(
    text,
    [
      "{\"l\":1,\"r\":3}", "{\"l\":1,\"r\":4}", "{\"l\":2,\"r\":3}", "{\"l\":2,\"r\":4}",
    ],
    storage,
    ["l", "r"],
    schema,
  )
}
