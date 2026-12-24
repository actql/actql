///|
#derive(Debug)
pub(all) enum ClientEffectMemberDescriptorIssue {
  InvalidMember
  MissingMapping
  WorkLimit
}

///|
/// The original checked permission rule already covers the entire write set.
/// A write codec does not select a rule or supply its minimum approval.
pub fn client_effect_member_mapping_policy(
  owner : PreparedClientEffectComputation,
  stage_index : Int32,
  effect_id : String,
  max_work : Int32,
) -> Result[
  @environment.MappingPermissionSelection,
  ClientEffectMemberDescriptorIssue,
] {
  let effects = @checked.effect_program_static_effects(
    prepared_client_effect_computation_candidate(owner),
  )
  let rules = @stage_results.effect_static_candidate_mapping_rules(effects)
  let count = @stage_results.effect_mapping_rule_count(rules)
  guard count <= max_work else { return Err(WorkLimit) }
  for index in 0..<count {
    let rule = @stage_results.effect_mapping_rule_at(rules, index).unwrap()
    let shape = @stage_results.effect_mapping_rule_effect(rule)
    let header = @stage_results.effect_result_binding_header(
      @stage_results.effect_mapping_shape_effect(shape),
    )
    if @syntax.effect_header_stage(header) == stage_index &&
      @syntax.effect_header_id(header) == effect_id {
      return Ok(@stage_results.effect_mapping_rule_selection(rule))
    }
  }
  Err(MissingMapping)
}

///|
/// Resolve one authored Effect and its selected contract from the same checked
/// Program owner. For Command, the target is its checked ResourceRef kind and
/// the reference/CID name its Command Contract, never a synthetic Mapping.
/// Physical observations and current authority remain separate.
pub fn client_effect_member_descriptor(
  owner : PreparedClientEffectComputation,
  stage_index : Int32,
  effect_id : String,
  max_work : Int32,
) -> Result[
  (Int32, String, String, String, String, String, String?, String, String?),
  ClientEffectMemberDescriptorIssue,
] {
  if stage_index < 0 || effect_id.is_empty() || max_work < 1 {
    return Err(InvalidMember)
  }
  let candidate = prepared_client_effect_computation_candidate(owner)
  let headers = @checked.effect_program_static_headers(candidate)
  let mut header_index = -1
  let mut remaining = max_work
  for index in 0..<@syntax.effect_header_count(headers) {
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    let header = @syntax.effect_header_at(headers, index).unwrap()
    if @syntax.effect_header_stage(header) == stage_index &&
      @syntax.effect_header_id(header) == effect_id {
      header_index = index
      break
    }
  }
  if header_index < 0 {
    return Err(InvalidMember)
  }
  let header = @syntax.effect_header_at(headers, header_index).unwrap()
  let effects = @checked.effect_program_static_effects(candidate)
  if @syntax.effect_header_kind(header) == "command" {
    let commands = @stage_results.effect_static_candidate_command_inputs(
      effects,
    )
    for index in 0..<@stage_results.effect_command_input_count(commands) {
      if remaining == 0 {
        return Err(WorkLimit)
      }
      remaining -= 1
      let input = @stage_results.effect_command_input_at(commands, index).unwrap()
      let target = @stage_results.effect_command_input_target(input)
      let selected = @stage_results.effect_result_binding_header(
        @stage_results.effect_command_target_effect(target),
      )
      if @syntax.effect_header_stage(selected) == stage_index &&
        @syntax.effect_header_id(selected) == effect_id {
        let contract = @stage_results.effect_command_target_contract(target)
        return Ok(
          (
            header_index,
            effect_id,
            "command",
            @environment.command_target_resource_kind(contract),
            @environment.command_target_id(contract),
            @environment.command_target_cid(contract),
            @syntax.effect_header_source_result(header),
            @syntax.effect_header_failure_policy(header),
            None,
          ),
        )
      }
    }
    return Err(InvalidMember)
  }
  let shapes = @stage_results.effect_mapping_rules_shapes(
    @stage_results.effect_static_candidate_mapping_rules(effects),
  )
  for index in 0..<@stage_results.effect_mapping_shape_count(shapes) {
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    let shape = @stage_results.effect_mapping_shape_at(shapes, index).unwrap()
    let selected = @stage_results.effect_result_binding_header(
      @stage_results.effect_mapping_shape_effect(shape),
    )
    if @syntax.effect_header_stage(selected) ==
      @syntax.effect_header_stage(header) &&
      @syntax.effect_header_id(selected) == @syntax.effect_header_id(header) {
      let mapping = @stage_results.effect_mapping_shape_contract(shape)
      return Ok(
        (
          header_index,
          @syntax.effect_header_id(header),
          @syntax.effect_header_kind(header),
          @environment.mapping_shape_target(mapping),
          @environment.mapping_shape_reference(mapping),
          @environment.mapping_shape_cid(mapping),
          @syntax.effect_header_source_result(header),
          @syntax.effect_header_failure_policy(header),
          @syntax.effect_header_source_table_input(header),
        ),
      )
    }
  }
  Err(MissingMapping)
}

///|
/// Read Table authoring facts from the same checked Effect owner. Absence
/// means this store has no text Table intent, not that a malformed binding can
/// be ignored. Mapping identity remains checked by the member descriptor.
pub fn client_effect_table_write_binding(
  owner : PreparedClientEffectComputation,
  stage_index : Int32,
  effect_id : String,
  max_work : Int32,
) -> Result[
  (String, String, String?, String?, String, String)?,
  ClientEffectMemberDescriptorIssue,
] {
  if stage_index < 0 || effect_id.is_empty() || max_work < 1 {
    return Err(InvalidMember)
  }
  let headers = @checked.effect_program_static_headers(
    prepared_client_effect_computation_candidate(owner),
  )
  let mut remaining = max_work
  for index in 0..<@syntax.effect_header_count(headers) {
    if remaining < 1 {
      return Err(WorkLimit)
    }
    remaining -= 1
    let header = @syntax.effect_header_at(headers, index).unwrap()
    if @syntax.effect_header_stage(header) != stage_index ||
      @syntax.effect_header_id(header) != effect_id {
      continue
    }
    guard @syntax.effect_header_table_write(header) is Some(binding) else {
      return Ok(None)
    }
    if remaining < 8 {
      return Err(WorkLimit)
    }
    // Admission validated this closed object and every required member before
    // producing the owner; this projection does not parse new Host input.
    let body = @decode.open_object(binding).unwrap()
    let intent = @decode.text(@decode.required(body, "intent").unwrap()).unwrap()
    let action = @decode.text(@decode.required(body, "action").unwrap()).unwrap()
    let capability = @decode.text(
      @decode.required(body, "capability_cid").unwrap(),
    ).unwrap()
    let installation = @decode.text(
      @decode.required(body, "installation_binding_cid").unwrap(),
    ).unwrap()
    // A checked CREATE has explicit NULL, not an absent binding member.
    let expected = @decode.lookup(body, "expected_table").unwrap()
    let (uuid, generation) = if action == "replace" {
      let expected = @decode.open_object(expected).unwrap()
      (
        Some(
          @decode.text(@decode.required(expected, "table_uuid").unwrap()).unwrap(),
        ),
        Some(
          @decode.text(@decode.required(expected, "generation_cid").unwrap()).unwrap(),
        ),
      )
    } else {
      (None, None)
    }
    return Ok(
      Some((intent, action, uuid, generation, capability, installation)),
    )
  }
  Err(InvalidMember)
}
