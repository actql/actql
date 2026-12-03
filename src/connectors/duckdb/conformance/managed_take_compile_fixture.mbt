///|
/// Independent parameterized compiler vectors over an existing real managed
/// producer. Returns SQL and expected source occurrences, never completion.
pub fn managed_take_compile_fixture(
  source : OwnedFixedFixture,
  output : @execution.ManagedCompletedOutput[Int32],
  count : Int64,
  offset : Int64,
  table : String,
  ordinal : String,
  occurrence_alias : String,
  sql_bytes : Int32,
  rename_ordinal : Bool,
) -> Array[String] raise {
  let steps = "[{\"take\":{\"count\":" +
    count.to_string() +
    ",\"offset\":" +
    offset.to_string() +
    (if rename_ordinal {
      "}},{\"select\":[{\"rowid\":\"amount\"}]}]"
    } else {
      "}},{\"select\":[\"amount\"]}]"
    })
  managed_take_compile_steps(
    source, output, steps, table, ordinal, occurrence_alias, sql_bytes,
  )
}

///|
pub fn managed_take_chain_compile_fixture(
  source : OwnedFixedFixture,
  output : @execution.ManagedCompletedOutput[Int32],
  steps : String,
) -> Array[String] raise {
  managed_take_compile_steps(
    source, output, steps, "take_source", "rowid", "occurrence", 10000,
  )
}

///|
fn managed_take_compile_steps(
  source : OwnedFixedFixture,
  output : @execution.ManagedCompletedOutput[Int32],
  steps : String,
  table : String,
  ordinal : String,
  occurrence_alias : String,
  sql_bytes : Int32,
) -> Array[String] raise {
  let producer = @duckdb.fixed_query_owner(
    @duckdb.fixed_compute_query(source.compute),
  )
  let owner = issued_fixture_consumer(
    producer,
    steps~,
    target=@duckdb.fixed_query_target(
      @duckdb.fixed_compute_query(source.compute),
    ),
  )
  let input = @execution.prepare_managed_producer_read(
    owner, 0, producer, output, 100, 10000,
  ).unwrap()
  let query = @duckdb.prepare_managed_take_query(
    input,
    "main",
    table,
    ordinal,
    occurrence_alias,
    {
      max_entries: 1000,
      max_sql_bytes: sql_bytes,
      expressions: {
        max_nodes: 100,
        max_work: 1000,
        max_depth: 100,
        max_literal_nodes: 100,
        max_literal_text_bytes: 1000,
      },
    },
  ).unwrap()
  assert_true(@duckdb.managed_take_query_matches(query, input))
  let another = @execution.prepare_managed_producer_read(
    owner, 0, producer, output, 100, 10000,
  ).unwrap()
  assert_false(@duckdb.managed_take_query_matches(query, another))
  let result = [@duckdb.managed_take_query_sql(query)]
  match @duckdb.prepare_managed_take_selection(query, 100, 1000) {
    Ok(selected) =>
      for row in 0..<100 {
        match @execution.managed_view_selection_row(selected, row) {
          Some(occurrence) => result.push(occurrence.to_string())
          None => break
        }
      }
    Err(@execution.InvalidSelection) => () // sort order requires actual execution
    Err(_) => abort("managed take selection")
  }
  if result.length() > 1 {
    assert_true(
      @duckdb.prepare_managed_take_selection(query, 0, 1000) is Err(Limit),
    )
    assert_true(
      @duckdb.prepare_managed_take_selection(query, 100, 0) is Err(Limit),
    )
  }
  result
}

///|
#export_name("managedTakeCompileFixture")
pub fn managed_take_compile_fixture__js(
  js_arg_0 : OwnedFixedFixture,
  js_arg_1 : @execution.ManagedCompletedOutput[Int32],
  js_arg_2 : Int64,
  js_arg_3 : Int64,
  js_arg_4 : String,
  js_arg_5 : String,
  js_arg_6 : String,
  js_arg_7 : Int32,
  js_arg_8 : Bool,
) -> FixedArray[String] raise {
  let js_boundary_export_result = managed_take_compile_fixture(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5, js_arg_6, js_arg_7,
    js_arg_8,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("managedTakeChainCompileFixture")
pub fn managed_take_chain_compile_fixture__js(
  js_arg_0 : OwnedFixedFixture,
  js_arg_1 : @execution.ManagedCompletedOutput[Int32],
  js_arg_2 : String,
) -> FixedArray[String] raise {
  let js_boundary_export_result = managed_take_chain_compile_fixture(
    js_arg_0, js_arg_1, js_arg_2,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
