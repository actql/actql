// Same-runtime installed Snowflake response plumbing. These wrappers expose
// the original Core types; no opaque value crosses another runtime or wire.

///|
#export_name("clientProgramSnowflakeResponseLimits")
pub fn client_program_snowflake_response_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_columns : Int32,
  max_name_units : Int32,
  max_handle_units : Int32,
  max_partitions : Int32,
  max_rows : Int32,
  max_total_rows : Int64,
) -> @snowflake_response.ResponseLimits {
  {
    max_bytes,
    max_nodes,
    max_depth,
    max_columns,
    max_name_units,
    max_handle_units,
    max_partitions,
    max_rows,
    max_total_rows,
  }
}

///|
#export_name("clientProgramSnowflakeDescriptionLimits")
pub fn client_program_snowflake_description_limits(
  max_columns : Int32,
  max_name_bytes : Int32,
  max_schema_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @snowflake_description.DescriptionLimits {
  { max_columns, max_name_bytes, max_schema_bytes, max_nodes, max_depth, }
}

///|
#export_name("clientProgramSnowflakeDeclarationLimits")
pub fn client_program_snowflake_declaration_limits(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_views : Int32,
  max_fields : Int32,
) -> @client_row_source_host.RowDeclarationLimits {
  { max_bytes, max_nodes, max_depth, max_views, max_fields, }
}

///|
pub fn client_program_snowflake_describe_table(
  database : String,
  schema : String,
  table : String,
  bodies : Array[Bytes],
  response_limits : @snowflake_response.ResponseLimits,
  description_limits : @snowflake_description.DescriptionLimits,
) -> Result[@snowflake_description.TableDescription, @snowflake_read.ReadIssue] {
  if bodies.is_empty() {
    return Err(Response(InvalidResponse))
  }
  let target = match
    @snowflake_description.table_target(
      database,
      schema,
      table,
      description_limits.max_name_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Description(issue))
  }
  let original = match
    @snowflake_response.project_result_set(bodies[0], response_limits) {
    Ok(value) => value
    Err(issue) => return Err(Response(issue))
  }
  let partitions = []
  for index in 1..<bodies.length() {
    let page = match
      @snowflake_response.project_partition(
        bodies[index],
        original,
        index,
        response_limits,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Response(issue))
    }
    partitions.push(page)
  }
  @snowflake_description.project_table_description(
    target, original, partitions, description_limits,
  ).map_err(issue => @snowflake_read.Description(issue))
}

///|
#export_name("clientProgramSnowflakeGenerateReadDeclaration")
pub fn client_program_snowflake_generate_read_declaration(
  description : @snowflake_description.TableDescription,
  resource : String,
  connector : String,
  revision : String,
  description_limits : @snowflake_description.DescriptionLimits,
  declaration_limits : @client_row_source_host.RowDeclarationLimits,
) -> Result[@client_row_source_host.RowDeclaration, @snowflake_read.ReadIssue] {
  let fields = []
  for index in 0..<@snowflake_description.description_column_count(description) {
    fields.push(
      @snowflake_description.description_column_name(description, index).unwrap(),
    )
  }
  let projection = match
    @snowflake_description.prepare_read_projection(
      description, fields, description_limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Description(issue))
  }
  @snowflake_description.generate_read_declaration(
    projection, resource, connector, revision, declaration_limits,
  ).map_err(issue => @snowflake_read.Host(issue))
}

///|
#export_name("clientProgramSnowflakeAdoptManagedRead")
pub fn client_program_snowflake_adopt_managed_read(
  description : @snowflake_description.TableDescription,
  borrow : @client_row_source_host.RowRunResponseBorrow,
  limits : @snowflake_response.ResponseLimits,
  description_limits : @snowflake_description.DescriptionLimits,
  max_contract_pairs : Int32,
) -> Result[@snowflake_read.Read, @snowflake_read.ReadIssue] {
  @snowflake_read.adopt_managed_read(
    description, borrow, limits, description_limits, max_contract_pairs,
  )
}

///|
#export_name("clientProgramSnowflakeRetireManagedRead")
pub fn client_program_snowflake_retire_managed_read(
  read : @snowflake_read.Read,
) -> Bool {
  @snowflake_read.retire_managed_read(read)
}

///|
#export_name("clientProgramSnowflakeAdoptManagedResponse")
pub fn client_program_snowflake_adopt_managed_response(
  read : @snowflake_read.StatementRead,
  request : @snowflake_read.StatementRequest,
  status : Int32,
  charge : @client_row_source_host.RowPageCharge,
) -> Result[@snowflake_read.StatementResponse, @snowflake_read.StatementIssue] {
  @snowflake_read.adopt_statement_response(read, request, status, charge)
}

///|
pub fn client_program_snowflake_managed_read_capacity(
  reader_limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  response : @snowflake_response.ResponseLimits,
  description : @snowflake_description.DescriptionLimits,
  request_bytes : Int32,
  contract_pairs : Int32,
) -> @execution.ExecutionCapacity? {
  let capacity = @snowflake_description.managed_read_construction_capacity(
    response, description, request_bytes, contract_pairs,
  )
  @client_local_host.installed_native_source_reader_capacity(
    reader_limits, columns, secret_bytes, capacity,
  )
}

///|
#export_name("clientProgramSnowflakePrepareStatement")
pub fn client_program_snowflake_prepare_statement(
  read : @snowflake_read.Read,
  request_id : String,
  warehouse : String,
  role : String,
  timeout_seconds : Int32,
  max_requests : Int32,
  max_request_bytes : Int32,
) -> Result[@snowflake_read.StatementRead, @snowflake_read.StatementIssue] {
  @snowflake_read.prepare_statement_read(
    read, request_id, warehouse, role, timeout_seconds, max_requests, max_request_bytes,
  )
}

///|
#export_name("clientProgramSnowflakeNextRequest")
pub fn client_program_snowflake_next_request(
  value : @snowflake_read.StatementRead,
) -> Result[@snowflake_read.StatementRequest?, @snowflake_read.StatementIssue] {
  @snowflake_read.next_statement_request(value)
}

///|
#export_name("clientProgramSnowflakeRequestMaterial")
pub fn client_program_snowflake_request_material(
  request : @snowflake_read.StatementRequest,
) -> (String, String, String?, Int32) {
  (
    @snowflake_read.statement_request_method(request),
    @snowflake_read.statement_request_path(request),
    @snowflake_read.statement_request_body(request),
    @snowflake_read.statement_request_sequence(request),
  )
}

///|
#export_name("clientProgramSnowflakeAttemptRequest")
pub fn client_program_snowflake_attempt_request(
  value : @snowflake_read.StatementRead,
  request : @snowflake_read.StatementRequest,
) -> Result[Unit, @snowflake_read.StatementIssue] {
  @snowflake_read.attempt_statement_request(value, request)
}

///|
#export_name("clientProgramSnowflakeAcceptResponse")
pub fn client_program_snowflake_accept_response(
  value : @snowflake_read.StatementRead,
  response : @snowflake_read.StatementResponse,
  body : Bytes,
) -> Result[Unit, @snowflake_read.StatementIssue] {
  @snowflake_read.accept_charged_statement_response(value, response, body)
}

///|
#export_name("clientProgramSnowflakeStatementComplete")
pub fn client_program_snowflake_statement_complete(
  value : @snowflake_read.StatementRead,
) -> Bool {
  @snowflake_read.statement_read_complete(value)
}

///|
#export_name("clientProgramSnowflakeStatementOriginal")
pub fn client_program_snowflake_statement_original(
  value : @snowflake_read.StatementRead,
) -> (String, String?) {
  (
    @snowflake_read.statement_read_request_id(value),
    @snowflake_read.statement_read_handle(value),
  )
}

///|
#export_name("clientProgramSnowflakeReadUsage")
pub fn client_program_snowflake_read_usage(
  value : @snowflake_read.Read,
) -> (Int32, Int64) {
  @snowflake_read.result_read_usage(value)
}

///|
/// Unit means the original refusal was recorded, never response acceptance.
#export_name("clientProgramSnowflakeRecordDecoderRefusal")
pub fn client_program_snowflake_record_decoder_refusal(
  value : @snowflake_read.StatementRead,
  response : @snowflake_read.StatementResponse,
) -> Result[Unit, @snowflake_read.StatementIssue] {
  match @snowflake_read.reject_statement_response(value, response) {
    Err(InvalidResponse) => Ok(())
    other => other
  }
}

///|
/// Unit records the original loss; it grants no successful completion or ACK.
#export_name("clientProgramSnowflakeRecordResponseLoss")
pub fn client_program_snowflake_record_response_loss(
  value : @snowflake_read.StatementRead,
  request : @snowflake_read.StatementRequest,
) -> Result[Unit, @snowflake_read.StatementIssue] {
  match @snowflake_read.mark_statement_response_unknown(value, request) {
    Err(TransportUnknown) => Ok(())
    other => other
  }
}

///|
pub fn client_program_snowflake_read_declaration_construction_capacity(
  body_lengths : Array[Int32],
  encoded_units : Int32,
  target_units : Int32,
  resource_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  response : @snowflake_response.ResponseLimits,
  description : @snowflake_description.DescriptionLimits,
  declaration : @client_row_source_host.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  @snowflake_description.read_declaration_construction_capacity(
    body_lengths, encoded_units, target_units, resource_units, connector_units, revision_units,
    response, description, declaration,
  )
}

///|
#export_name("clientProgramSnowflakeDescribeTable")
pub fn client_program_snowflake_describe_table__js(
  js_arg_0 : String,
  js_arg_1 : String,
  js_arg_2 : String,
  js_arg_3 : FixedArray[Bytes],
  js_arg_4 : @snowflake_response.ResponseLimits,
  js_arg_5 : @snowflake_description.DescriptionLimits,
) -> Result[@snowflake_description.TableDescription, @snowflake_read.ReadIssue] {
  let js_boundary_export_result = client_program_snowflake_describe_table(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSnowflakeManagedReadCapacity")
pub fn client_program_snowflake_managed_read_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : @snowflake_response.ResponseLimits,
  js_arg_4 : @snowflake_description.DescriptionLimits,
  js_arg_5 : Int32,
  js_arg_6 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_snowflake_managed_read_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramSnowflakeReadDeclarationConstructionCapacity")
pub fn client_program_snowflake_read_declaration_construction_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
  js_arg_4 : Int32,
  js_arg_5 : Int32,
  js_arg_6 : @snowflake_response.ResponseLimits,
  js_arg_7 : @snowflake_description.DescriptionLimits,
  js_arg_8 : @client_row_source_host.RowDeclarationLimits,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_snowflake_read_declaration_construction_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    js_arg_5,
    js_arg_6,
    js_arg_7,
    js_arg_8,
  )
  js_boundary_export_result
}
