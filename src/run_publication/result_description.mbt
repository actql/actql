///|
/// Project retained publication evidence without opening the payload generation.
/// The environment must authorize the request and confirm the committed index.
pub fn describe_committed_result(
  index : PublicationContract,
  manifest : PublicationContract,
  result_name : String,
  bindings : Array[PublicationContract],
  definition : PublicationContract,
  schema_wire : String,
  format : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, DeliveryIssuanceIssue] {
  let selected = match
    project_committed_result_read(index, manifest, result_name, bindings) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if definition.name != "result_definition" ||
    definition.identity != selected.result_definition_cid ||
    contract_string(definition, "result_name") != Some(result_name) {
    return Err(DeliveryIssuanceReferenceMismatch("description.definition"))
  }
  match
    validate_result_schema_wire(
      selected.result_schema_cid,
      schema_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  describe_selected_result(
    selected,
    contract_string(definition, "program_definition_cid").unwrap(),
    schema_wire,
    format,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
pub fn CommittedResultSelection::describe(
  self : CommittedResultSelection,
  format : String,
  limits : CommittedPublicationLimits,
) -> Result[String, DeliveryIssuanceIssue] {
  describe_selected_result(
    self.record.result,
    self.record.program_definition_cid,
    self.schema,
    format,
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
  )
}

///|
fn describe_selected_result(
  selected : CommittedResultRead,
  program_definition_cid : String,
  schema_wire : String,
  format : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, DeliveryIssuanceIssue] {
  let schema = match
    parse_contract_wire(schema_wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(_) => return Err(DeliveryIssuanceEncoding)
  }
  if delivery_format_rank(format) is None ||
    !validate_delivery_fields(schema, selected.result_fields.exact_view()) {
    return Err(DeliveryIssuanceReferenceMismatch("description.delivery"))
  }
  let serialization_cid = match
    result_serialization_contract_cid(
      format, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(DeliveryIssuanceEncoding)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "columns")
    @encode.begin_array(writer)
    for field in selected.result_fields {
      guard @json.object_field(schema, field) is Some(contract) else {
        return Err(DeliveryIssuanceReferenceMismatch("description.columns"))
      }
      @encode.begin_object(writer)
      @encode.key(writer, "contract")
      @json.emit_value(contract, writer)
      @encode.key(writer, "name")
      @encode.string_value(writer, field)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.key(writer, "programDefinitionCid")
    @encode.string_value(writer, program_definition_cid)
    @encode.key(writer, "resultArtifactCid")
    @encode.string_value(writer, selected.result_artifact_cid)
    @encode.key(writer, "resultDefinitionCid")
    @encode.string_value(writer, selected.result_definition_cid)
    @encode.key(writer, "resultName")
    @encode.string_value(writer, selected.result_name)
    @encode.key(writer, "resultSchemaCid")
    @encode.string_value(writer, selected.result_schema_cid)
    @encode.key(writer, "serialization")
    @encode.begin_object(writer)
    @encode.key(writer, "contractCid")
    @encode.string_value(writer, serialization_cid)
    @encode.key(writer, "format")
    @encode.string_value(writer, format)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-" + format + "/0.1")
    @encode.end_object(writer)
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(DeliveryIssuanceEncoding)
  }
}
