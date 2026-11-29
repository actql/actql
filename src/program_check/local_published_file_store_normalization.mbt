///|
/// The checked File STORE commands and their same computation occurrence
/// inventory. This carries no Target authority and starts no Source work.
struct LocalPublishedFileStoreNormalizationInventory {
  owner : EffectProgramStaticCandidate
  computation : LocalCommonNormalizationInventory
}

///|
/// Admit only the original published STORE pairs for File collections. The
/// common audit admits the checked computation's exact Source completions;
/// normalization never adds an input, effect member, or write permission.
pub fn effect_program_local_published_file_store_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
  max_work? : Int = 10000,
  work_out? : Ref[Int]? = None,
) -> Result[
  LocalPublishedFileStoreNormalizationInventory,
  CompletionFreeInventoryIssue,
] {
  let computation = candidate.computation
  let headers = computation.headers
  let effects = candidate.effects
  let bindings = @results.effect_static_candidate_results(effects)
  let commands = @results.effect_static_candidate_command_targets(effects)
  let count = @syntax.effect_header_count(headers)
  let static_work = @results.effect_static_candidate_work(effects)
  // Static validation has already spent its work. It remains part of the
  // catalog ceiling; this receipt observes only the new normalization audit.
  let available = if static_work >= 0 && static_work <= 10000 {
    Int::min(max_work, 10000 - static_work)
  } else {
    0
  }
  let nested_work = if work_out is Some(_) { Some(Ref(0)) } else { None }
  let mut visited = 0
  defer (if (work_out, nested_work) is (Some(output), Some(nested)) {
    output.val = visited + nested.val
  })
  guard count > 0 &&
    count <= available &&
    @results.effect_result_binding_count(bindings) == count &&
    @results.effect_command_target_count(commands) == count &&
    physical_equal(@results.effect_result_bindings_headers(bindings), headers) &&
    physical_equal(
      @results.effect_result_bindings_owner(bindings),
      checked_stage_results(computation.checked),
    ) else {
    return Err(ProfileNotInstalled)
  }
  for index in 0..<count {
    visited += 1
    let header = @syntax.effect_header_at(headers, index).unwrap()
    let command = @results.effect_command_target_at(commands, index).unwrap()
    let binding = @results.effect_command_target_effect(command)
    let contract = @results.effect_command_target_contract(command)
    guard @syntax.effect_header_kind(header) == "command" &&
      @syntax.effect_header_published_store_target(header)
      is Some((target_ref, mapping_ref)) &&
      @results.effect_command_target_store_binding(command) is Some(pair) &&
      physical_equal(
        binding,
        @results.effect_result_binding_at(bindings, index).unwrap(),
      ) &&
      physical_equal(@results.effect_result_binding_header(binding), header) &&
      @results.effect_result_binding_result(binding) is Some(_) &&
      physical_equal(contract, @environment.store_command_target(pair)) &&
      @environment.command_target_id(contract) ==
      @syntax.effect_header_contract_ref(header) &&
      @environment.command_target_resource_kind(contract) == "file_collection" else {
      return Err(ProfileNotInstalled)
    }
    let mapping = @environment.store_command_mapping(pair)
    if @environment.mapping_shape_reference(mapping) != mapping_ref ||
      @environment.mapping_shape_target(mapping) != target_ref {
      return Err(ProfileNotInstalled)
    }
  }
  let inventory = match
    audit_local_common_normalization_inventory(
      computation.checked,
      available - count,
      work_out=nested_work,
    ) {
    Ok(value) => value
    Err(CompletionObserved) => return Err(CompletionObserved)
    Err(_) => return Err(ProfileNotInstalled)
  }
  let entries = local_common_normalization_entry_count(inventory)
  if entries >
    available - count - local_common_normalization_inventory_work(inventory) {
    return Err(ProfileNotInstalled)
  }
  for entry in inventory.entries {
    visited += 1
    if !(entry.original is Source(_)) {
      return Err(CompletionObserved)
    }
  }
  Ok({ owner: candidate, computation: inventory, })
}

///|
pub fn local_published_file_store_normalization_computation(
  inventory : LocalPublishedFileStoreNormalizationInventory,
) -> LocalCommonNormalizationInventory {
  inventory.computation
}

///|
pub fn local_published_file_store_normalization_inventory_matches(
  inventory : LocalPublishedFileStoreNormalizationInventory,
  candidate : EffectProgramStaticCandidate,
) -> Bool {
  physical_equal(inventory.owner, candidate) &&
  local_common_normalization_inventory_matches(
    inventory.computation,
    candidate.computation.checked,
  )
}
