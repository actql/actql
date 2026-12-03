///|
pub fn client_values_host_effect_task_keys(
  compilation : @host.ClientEffectCompilation,
) -> Result[Array[String], @host.ClientTaskFragmentIssue] {
  @host.client_effect_compilation_task_keys(compilation)
}

///|
pub fn client_values_host_effect_result_names(
  compilation : @host.ClientEffectCompilation,
) -> Array[String] {
  @host.client_effect_compilation_result_names(compilation)
}

///|
pub fn client_values_host_effect_result_definitions(
  compilation : @host.ClientEffectCompilation,
) -> Result[Array[String], @publication.PublicationInventoryIssue] {
  let inventory = match
    @host.prepare_client_effect_publication_inventory(compilation) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let fields = []
  for index in 0..<@publication.checked_publication_inventory_count(inventory) {
    let name = match
      @publication.checked_publication_inventory_name(inventory, index) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let cid = match
      @publication.checked_publication_inventory_definition_cid(
        inventory, index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let wire = match
      @publication.checked_publication_inventory_definition_json(
        inventory, index,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    fields.push(name)
    fields.push(cid)
    fields.push(wire)
  }
  Ok(fields)
}

///|
pub fn client_values_host_effect_result_schema(
  compilation : @host.ClientEffectCompilation,
  result : Int32,
) -> Result[Array[String], @host.ClientTaskOutputSchemaIssue] {
  let schema = match
    @host.issue_client_effect_result_schema(compilation, result, {
      max_fields: 100,
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let facts = [
    @execution.relation_schema_cid(schema),
    @execution.relation_schema_wire(schema),
  ]
  for field in @execution.relation_schema_field_names(schema) {
    facts.push(field)
  }
  Ok(facts)
}

///|
pub fn client_values_host_effect_source_evidence_facts(
  compilation : @host.ClientEffectCompilation,
  stage : Int32,
  source_index : Int32,
) -> Array[String]? {
  @host.client_effect_source_evidence_facts(compilation, stage, source_index).map(
    @planning.query_source_evidence_fact_values,
  )
}

///|
#export_name("clientValuesHostEffectTaskKeys")
pub fn client_values_host_effect_task_keys__js(
  js_arg_0 : @host.ClientEffectCompilation,
) -> Result[FixedArray[String], @host.ClientTaskFragmentIssue] {
  let js_boundary_export_result = client_values_host_effect_task_keys(js_arg_0)
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostEffectResultNames")
pub fn client_values_host_effect_result_names__js(
  js_arg_0 : @host.ClientEffectCompilation,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_effect_result_names(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostEffectResultDefinitions")
pub fn client_values_host_effect_result_definitions__js(
  js_arg_0 : @host.ClientEffectCompilation,
) -> Result[FixedArray[String], @publication.PublicationInventoryIssue] {
  let js_boundary_export_result = client_values_host_effect_result_definitions(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostEffectResultSchema")
pub fn client_values_host_effect_result_schema__js(
  js_arg_0 : @host.ClientEffectCompilation,
  js_arg_1 : Int32,
) -> Result[FixedArray[String], @host.ClientTaskOutputSchemaIssue] {
  let js_boundary_export_result = client_values_host_effect_result_schema(
    js_arg_0, js_arg_1,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}

///|
#export_name("clientValuesHostEffectSourceEvidenceFacts")
pub fn client_values_host_effect_source_evidence_facts__js(
  js_arg_0 : @host.ClientEffectCompilation,
  js_arg_1 : Int32,
  js_arg_2 : Int32,
) -> FixedArray[String]? {
  let js_boundary_export_result = client_values_host_effect_source_evidence_facts(
    js_arg_0, js_arg_1, js_arg_2,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}
