///|
/// A Command uses the already selected Catalog contract and the original
/// Result occurrence. This audit issues no target, authority or dispatch.
pub fn effect_program_registered_command_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
) -> Result[LocalCommonNormalizationInventory, CompletionFreeInventoryIssue] {
  let (computation, work) = match
    audit_common_effect_source_inventory(candidate, true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let checked = candidate.computation.checked
  let headers = candidate.computation.headers
  let count = @syntax.effect_header_count(headers)
  let effects = candidate.effects
  let results = @results.effect_static_candidate_results(effects)
  let targets = @results.effect_static_candidate_command_targets(effects)
  let inputs = @results.effect_static_candidate_command_inputs(effects)
  let stages = checked_stage_results(checked)
  let static_work = @results.effect_static_candidate_work(effects)
  guard count > 0 &&
    static_work >= 0 &&
    static_work <= 10000 - work &&
    @results.effect_result_binding_count(results) == count &&
    @results.effect_command_target_count(targets) == count &&
    @results.effect_command_input_count(inputs) == count &&
    physical_equal(@results.effect_result_bindings_owner(results), stages) &&
    physical_equal(@results.effect_result_bindings_headers(results), headers) &&
    physical_equal(
      @results.effect_command_targets_references(targets),
      checked_catalog_references(checked),
    ) &&
    physical_equal(@results.effect_command_targets_effects(targets), results) &&
    physical_equal(@results.effect_command_inputs_targets(inputs), targets) else {
    return Err(ProfileNotInstalled)
  }
  let mut remaining = 10000 - work - static_work
  for index in 0..<count {
    guard remaining > 0 &&
      @syntax.effect_header_at(headers, index) is Some(header) &&
      @results.effect_result_binding_at(results, index) is Some(binding) &&
      @results.effect_command_target_at(targets, index) is Some(target) &&
      @results.effect_command_input_at(inputs, index) is Some(input) &&
      physical_equal(@results.effect_result_binding_header(binding), header) &&
      physical_equal(@results.effect_command_target_effect(target), binding) &&
      physical_equal(@results.effect_command_input_target(input), target) else {
      return Err(ProfileNotInstalled)
    }
    remaining -= 1
    let fields = @results.effect_result_field_binding_count(binding)
    // Charge the target and authored fields, then each contract-ordered input.
    guard fields > 0 &&
      fields <= remaining &&
      fields - 1 <= remaining - fields &&
      registered_command_result_fields(stages, header, binding, target, input) else {
      return Err(ProfileNotInstalled)
    }
    remaining -= fields
    remaining -= fields - 1
  }
  Ok(computation)
}

///|
/// The field target and every supplied input must belong to the very same
/// Result. Empty input has no hidden payload or implicit field selection.
fn registered_command_result_fields(
  stages : @results.Checked,
  header : @syntax.EffectHeader,
  binding : @results.EffectResultBinding,
  target : @results.EffectCommandTargetBinding,
  input : @results.EffectCommandInputBinding,
) -> Bool {
  let contract = @results.effect_command_target_contract(target)
  let body = @syntax.effect_header_body(header)
  guard @syntax.effect_header_kind(header) == "command" &&
    @syntax.effect_header_contract_ref(header) ==
    @environment.command_target_id(contract) &&
    @results.effect_command_target_published_binding(target) is None &&
    @results.effect_command_target_store_binding(target) is None &&
    @results.effect_command_input_key(input) is None &&
    @results.effect_result_binding_result(binding) is Some(result) &&
    @syntax.effect_header_source_result(header) is Some(source_result) &&
    @results.stage_at(stages, @syntax.effect_header_stage(header))
    is Some(stage) &&
    @publication.lookup(stage, source_result) is Some(occurrence) &&
    physical_equal(occurrence, result) &&
    @decode.lookup_original_field(body, "target") is Some(authored) &&
    @decode.lookup_original_field(authored, "field") is Some(selector) &&
    @decode.text(selector) is Ok(name) &&
    @results.effect_result_field_binding_at(binding, 0) is Some(first) &&
    @results.effect_result_field_binding_role(first) is EffectCommandTarget else {
    return false
  }
  let field = @results.effect_result_field_binding_field(first)
  let count = @results.effect_command_input_field_count(input)
  guard @schema.field_reference_name(field) == name &&
    @contract.nonnull_resource_ref_kind(@schema.field_contract(field)) ==
    Some(@environment.command_target_resource_kind(contract)) &&
    @results.effect_result_field_binding_count(binding) - 1 == count &&
    @decode.lookup_original_field(body, "input") is Some(values) &&
    @decode.object_length(values) == Some(count) else {
    return false
  }
  // Bindings keep authored order. Contract inputs can have another order.
  let originals : Map[String, @schema.Field] = Map([])
  for index in 0..<count {
    guard @results.effect_result_field_binding_at(binding, index + 1)
      is Some(selected) &&
      @results.effect_result_field_binding_role(selected) is EffectValue(key) &&
      @decode.field_at(values, index) is Some((authored_key, value)) &&
      key == authored_key &&
      @decode.lookup_original_field(value, "field") is Some(source) &&
      @decode.text(source) is Ok(source_name) else {
      return false
    }
    let bound = @results.effect_result_field_binding_field(selected)
    guard @schema.field_reference_name(bound) == source_name else {
      return false
    }
    originals[key] = bound
  }
  for index in 0..<count {
    guard @results.effect_command_input_field_at(input, index) is Some(entry) &&
      @results.effect_command_input_field_value(entry) is ResultField(supplied) &&
      originals.get(@results.effect_command_input_field_name(entry))
      is Some(expected) &&
      physical_equal(supplied, expected) else {
      return false
    }
    originals.remove(@results.effect_command_input_field_name(entry))
  }
  originals.is_empty()
}
