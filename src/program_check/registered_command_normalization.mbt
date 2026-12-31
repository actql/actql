///|
/// A Command uses the already selected Catalog contract and the original
/// Result occurrence. This audit issues no target, authority or dispatch.
pub fn effect_program_registered_command_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
  published_store~ : Bool = false,
) -> Result[LocalCommonNormalizationInventory, CompletionFreeInventoryIssue] {
  let (computation, work) = match
    audit_common_effect_source_inventory(candidate, true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // A published STORE carries the completed relation into its existing
  // checked Content input. Other Command profiles retain their catalogue.
  if !published_store &&
    local_common_normalization_uses_relation_completion(computation) {
    return Err(CompletionObserved)
  }
  let effects = candidate.effects
  let inputs = @results.effect_static_candidate_command_inputs(effects)
  let count = @results.effect_command_input_count(inputs)
  let static_work = @results.effect_static_candidate_work(effects)
  // The static candidate constructs Command inputs only for Command members.
  guard count > 0 &&
    count == @syntax.effect_header_count(candidate.computation.headers) &&
    static_work >= 0 &&
    static_work <= 10000 - work else {
    return Err(ProfileNotInstalled)
  }
  let mut remaining = 10000 - work - static_work
  for index in 0..<count {
    let input = @results.effect_command_input_at(inputs, index).unwrap()
    let target = @results.effect_command_input_target(input)
    let fields = @results.effect_command_input_field_count(input)
    // Charge one member, its target and each input in both binding orders.
    guard remaining >= 2 &&
      fields <= (remaining - 2) / 2 &&
      @results.effect_command_target_published_binding(target) is None &&
      (@results.effect_command_target_store_binding(target) is Some(_)) ==
      published_store &&
      @results.effect_command_input_key(input) is None else {
      return Err(ProfileNotInstalled)
    }
    // Keep the original Result-backed inputs. The published STORE also
    // accepts the checked literal destination path from its same Command.
    for field in 0..<fields {
      let original = @results.effect_command_input_field_at(input, field).unwrap()
      match @results.effect_command_input_field_value(original) {
        ResultField(_) => ()
        Literal(_) if published_store &&
          @results.effect_command_input_field_name(original) == "path" => ()
        Literal(_) => return Err(ProfileNotInstalled)
      }
    }
    remaining -= 2 + 2 * fields
  }
  Ok(computation)
}
