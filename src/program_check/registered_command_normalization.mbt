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
      @results.effect_command_target_store_binding(target) is None &&
      @results.effect_command_input_key(input) is None else {
      return Err(ProfileNotInstalled)
    }
    // Static input admission also permits literals. This profile uses the
    // original Result for every input, so keep this narrower selection.
    for field in 0..<fields {
      let original = @results.effect_command_input_field_at(input, field).unwrap()
      guard @results.effect_command_input_field_value(original)
        is ResultField(_) else {
        return Err(ProfileNotInstalled)
      }
    }
    remaining -= 2 + 2 * fields
  }
  Ok(computation)
}
