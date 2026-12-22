///|
fn checked_duckdb_applicability_fixture(steps : String) -> @lower.BoundPrepared {
  let input = @schema.from_fields(
    [
      (
        @schema.Unqualified("K"),
        @value_contract.primitive(NumberType, nullable=false),
      ),
    ],
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  let document = @source.parse_json(
    steps,
    { max_input_bytes: 1024, max_nodes: 128, max_depth: 16, },
    source_path="duckdb-applicability.json",
  ).unwrap()
  let cursor = @decode.admit(document, {
    max_nodes: 128,
    max_depth: 16,
    max_string_bytes: 1024,
    max_total_string_bytes: 1024,
  }).unwrap()
  let checked = @pipeline.check(cursor, [("input", input)], None, None, {
    max_steps: 2,
    max_work: 10000,
    max_text_bytes: 1024,
    max_nodes: 128,
    max_tokens: 128,
    max_depth: 16,
  }).unwrap()
  let prepared = @lower.prepare(checked, {
    max_nodes: 128,
    max_references: 128,
    max_work: 10000,
    max_identifier_bytes: 128,
  }).unwrap()
  @lower.bind_parameters(prepared, None, max_parameters=0, max_name_bytes=0).unwrap()
}

///|
test "DuckDB distinguishes resident name exclusion from unsupported Compute predicates" {
  let compilation : @duckdb.NativeQueryLimits = {
    max_entries: 100,
    max_sql_bytes: 10000,
    expressions: {
      max_nodes: 1000,
      max_work: 10000,
      max_depth: 100,
      max_literal_nodes: 1000,
      max_literal_text_bytes: 10000,
    },
  }
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: 100,
    max_value_bytes: 1000,
    common_fragment: None,
  }
  let distinct = checked_duckdb_applicability_fixture(
    (
      #|[{"group":{"by":["K"],"aggregates":{"n":{"fn":"count"}}}}]
    ),
  )
  let collision = checked_duckdb_applicability_fixture(
    (
      #|[{"group":{"by":["K"],"aggregates":{"k":{"fn":"count"}}}}]
    ),
  )
  assert_eq(
    duckdb_compute_static_rejection(distinct, capacity, compilation),
    None,
  )
  assert_eq(duckdb_resident_static_rejection(distinct), None)
  assert_eq(
    duckdb_compute_static_rejection(collision, capacity, compilation),
    None,
  )
  assert_eq(
    duckdb_resident_static_rejection(collision),
    Some("unsupported_resident_output_names"),
  )
  let predicate = checked_duckdb_applicability_fixture(
    (
      #|[{"filter":"K + 0 > 2"},{"select":["K"]}]
    ),
  )
  assert_eq(
    duckdb_compute_static_rejection(predicate, capacity, compilation),
    Some("unsupported_predicate"),
  )
}
