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
  let schema = match
    read_result_schema_wire(
      selected.result_schema_cid,
      schema_wire,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(schema) => schema
    Err(issue) => return Err(issue)
  }
  describe_selected_result(
    selected,
    contract_string(definition, "program_definition_cid").unwrap(),
    schema,
    format,
    { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, },
    { wire_bytes: max_wire_bytes, nodes: max_nodes, depth: max_depth, },
  ).map(result => result.0)
}

///|
pub fn CommittedResultSelection::describe(
  self : CommittedResultSelection,
  format : String,
  limits : CommittedPublicationLimits,
) -> Result[String, DeliveryIssuanceIssue] {
  guard self.schema is Some((_, schema)) else {
    return Err(DeliveryIssuanceReferenceMismatch("description.schema"))
  }
  describe_selected_result(
    self.record.result,
    self.record.program_definition_cid,
    schema,
    format,
    limits,
    limits,
  ).map(result => result.0)
}

///|
/// Project and measure the full description reply using the admitted schema.
pub fn CommittedResultSelection::describe_reply(
  self : Self,
  request : PublicationRequestContext,
  format : String,
  contract_limits : CommittedPublicationLimits,
  reply_limits : CommittedPublicationLimits,
) -> Result[(String, Int32), DeliveryIssuanceIssue] {
  guard self.schema is Some((_, schema)) else {
    return Err(DeliveryIssuanceReferenceMismatch("description.schema"))
  }
  describe_selected_result(
    self.record.result,
    self.record.program_definition_cid,
    schema,
    format,
    contract_limits,
    reply_limits,
    request~,
  )
}

///|
fn describe_selected_result(
  selected : CommittedResultRead,
  program_definition_cid : String,
  schema : @json.CanonicalValue,
  format : String,
  contract_limits : CommittedPublicationLimits,
  reply_limits : CommittedPublicationLimits,
  request? : PublicationRequestContext,
) -> Result[(String, Int32), DeliveryIssuanceIssue] {
  if delivery_format_rank(format) is None ||
    !validate_delivery_fields(schema, selected.result_fields.exact_view()) {
    return Err(DeliveryIssuanceReferenceMismatch("description.delivery"))
  }
  let serialization_cid = match
    result_serialization_contract_cid(
      format,
      contract_limits.wire_bytes,
      contract_limits.nodes,
      contract_limits.depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let writer = @encode.writer(
    reply_limits.wire_bytes,
    reply_limits.nodes,
    reply_limits.depth,
  ) catch {
    _ => return Err(DeliveryIssuanceEncoding)
  }
  try {
    @encode.begin_object(writer)
    if request is Some(request) {
      @encode.key(writer, "ref")
      @encode.begin_object(writer)
      @encode.key(writer, "namespaceId")
      @encode.string_value(writer, request.namespace_id)
      @encode.key(writer, "authorityScopeCid")
      @encode.string_value(writer, request.authority_scope_cid)
      @encode.key(writer, "runDefinitionCid")
      @encode.string_value(writer, request.run_definition_cid)
      @encode.end_object(writer)
    }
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
    let (reply, bytes, _, _) = @encode.finish_text_usage(writer)
    Ok((reply, bytes))
  } catch {
    _ => Err(DeliveryIssuanceEncoding)
  }
}
