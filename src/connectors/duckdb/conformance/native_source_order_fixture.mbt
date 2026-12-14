///|
#export_name("nativeSourceOrderSql")
pub fn native_source_order_sql(
  environment_json : String,
  environment_cid : String,
  program_json : String,
) -> FixedArray[String] {
  native_source_order_sql_checked(environment_json, environment_cid, program_json) catch {
    issue => abort("ordered Source fixture: " + issue.to_string())
  }
}

///|
fn native_source_order_sql_checked(
  environment_json : String,
  environment_cid : String,
  program_json : String,
) -> FixedArray[String] raise {
  let checked = issued_fixture_checked(
    environment_json, environment_cid, source_override=Some(program_json),
  )
  let identity = @program_check.source_identity(checked)
  let requests = @context.program_identity_stage_requests(identity, 0).unwrap()
  let source = @acquisition.derive_source_acquisition(requests, 0, 10000).unwrap()
  let pipeline = @acquisition.source_acquisition_pipeline(source)
  let owner = @lower.bind_parameters(
    @lower.prepare(pipeline, {
      max_nodes: 100, max_references: 100, max_work: 10000, max_identifier_bytes: 1000,
    }).unwrap(),
    Some(@acquisition.request_parameter_values(
      @acquisition.pipeline_requests_parameters(requests),
    )),
    max_parameters=100,
    max_name_bytes=1000,
  ).unwrap()
  let declaration = @context.program_identity_source_pushdown(
    identity,
    @acquisition.selected_contract(
      @acquisition.mode_input(@acquisition.source_acquisition_mode(source)),
    ),
  )
  match @duckdb.compile_native_source_order(
    source, owner, declaration, "main", "records", {
      max_entries: 100, max_sql_bytes: 10000,
      expressions: {
        max_nodes: 100, max_work: 10000, max_depth: 100,
        max_literal_nodes: 100, max_literal_text_bytes: 1000,
      },
    },
  ) {
    Ok(candidate) => [candidate.validation_sql, candidate.result_sql]
    Err(@duckdb.UnsupportedShape) => []
    Err(_) => fail("ordered Source SQL fixture failed")
  }
}
