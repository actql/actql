///|
pub(all) enum NativeResidentEffectCatalogPolicyIssue {
  Unavailable
  InvalidLimits
  OriginalScopeMismatch
  OriginalMappingMismatch
  UnsupportedWrite
  Member(@host.ClientEffectMemberDescriptorIssue)
  RowFields(@environment.MappingRowFieldsIssue)
  Declaration(@catalog.DeclarationIssue)
  Mapping(@catalog.ExecutionMappingIssue)
  Projection(@catalog.WriteProjectionIssue)
  MappingUse(@catalog.DeclarationUseIssue)
}

///|
/// Reuse the checked row-field and Connector Mapping Owners. Catalog supplies
/// physical metadata, never the expected authored Mapping identity. This first
/// adapter accepts the existing result-backed create capability only.
fn native_resident_create_mapping_from_shape(
  original : @environment.MappingContractShape,
  catalog : @catalog.CatalogObservation,
  binding : @catalog.CatalogObservationBinding,
  connector_id : String,
  resource : String,
  limits : @catalog.DeclarationLimits,
  max_fields : Int32,
  max_work : Int32,
) -> Result[
  (@catalog.ExecutionMapping, @catalog.WriteProjection),
  NativeResidentEffectCatalogPolicyIssue,
] {
  if max_fields < 1 ||
    max_work < 1 ||
    max_work > 1000000 ||
    limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 {
    return Err(InvalidLimits)
  }
  if !@catalog.catalog_observation_matches_binding(catalog, binding) {
    return Err(OriginalScopeMismatch)
  }
  let rows = match @environment.check_mapping_row_fields(original, max_work) {
    Ok(value) => value
    Err(issue) => return Err(RowFields(issue))
  }
  let count = @environment.mapping_row_fields_count(rows)
  if count > max_fields {
    return Err(InvalidLimits)
  }
  let sources : Array[@catalog.RowSource] = []
  for index in 0..<count {
    guard @environment.mapping_row_fields_source_at(rows, index)
      is Some((target, Some(source))) &&
      @environment.mapping_row_fields_literal_at(rows, index) is None &&
      @environment.mapping_row_fields_null_behavior_at(rows, index)
      is Some(null_behavior) else {
      return Err(UnsupportedWrite)
    }
    sources.push({ target, source, null_behavior, })
  }
  let implementation = match
    @catalog.salesforce_implementation(binding.connector_revision) {
    Some(value) => value
    None => return Err(UnsupportedWrite)
  }
  let declaration = match
    @catalog.generate_static_declaration(
      catalog,
      binding,
      implementation,
      connector_id,
      [resource],
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Declaration(issue))
  }
  let mapping = match
    @catalog.prepare_execution_mapping(
      declaration,
      resource,
      @catalog.CreateFromResult(sources),
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Mapping(issue))
  }
  if mapping.mapping_ref != @environment.mapping_shape_reference(original) ||
    mapping.mapping_cid != @environment.mapping_shape_cid(original) {
    return Err(OriginalMappingMismatch)
  }
  let projection = match
    @catalog.prepare_write_projection(
      catalog,
      binding,
      resource,
      @catalog.WriteCreate,
      @environment.mapping_row_fields_names(rows),
      max_fields,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  match @catalog.check_execution_write(mapping, projection) {
    Ok(_) => Ok((mapping, projection))
    Err(issue) => Err(MappingUse(issue))
  }
}

///|
/// Select the authored Effect's Mapping from the original checked preparation.
/// A matching name in a new Catalog cannot replace that Owner or its CID.
pub fn prepare_native_resident_create_review_mapping(
  prepared : @host.PreparedClientEffectComputation,
  stage : Int32,
  effect_id : String,
  catalog : @catalog.CatalogObservation,
  binding : @catalog.CatalogObservationBinding,
  connector_id : String,
  resource : String,
  limits : @catalog.DeclarationLimits,
  max_fields : Int32,
  max_work : Int32,
) -> Result[
  (@catalog.ExecutionMapping, @catalog.WriteProjection),
  NativeResidentEffectCatalogPolicyIssue,
] {
  let descriptor = match
    @host.client_effect_member_descriptor(prepared, stage, effect_id, max_work) {
    Ok(value) => value
    Err(issue) => return Err(Member(issue))
  }
  if descriptor.0 != 0 || descriptor.2 != "create" {
    return Err(UnsupportedWrite)
  }
  let shapes = @results.effect_mapping_rules_shapes(
    @results.effect_static_candidate_mapping_rules(
      @checked.effect_program_static_effects(
        @host.prepared_client_effect_computation_candidate(prepared),
      ),
    ),
  )
  let count = @results.effect_mapping_shape_count(shapes)
  if count > max_work {
    return Err(InvalidLimits)
  }
  for index in 0..<count {
    let entry = @results.effect_mapping_shape_at(shapes, index).unwrap()
    let selected = @results.effect_result_binding_header(
      @results.effect_mapping_shape_effect(entry),
    )
    if @syntax.effect_header_stage(selected) == stage &&
      @syntax.effect_header_id(selected) == effect_id {
      let original = @results.effect_mapping_shape_contract(entry)
      if @environment.mapping_shape_cid(original) != descriptor.5 {
        return Err(OriginalMappingMismatch)
      }
      return native_resident_create_mapping_from_shape(
        original, catalog, binding, connector_id, resource, limits, max_fields, max_work,
      )
    }
  }
  Err(Unavailable)
}
