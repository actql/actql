///|
/// A distinct applicability projection over the original computation and its
/// closed update owners. It cannot be used as a mapped-create inventory.
struct LocalUpdateCompletionFreeInventory {
  owner : EffectProgramStaticCandidate
  audited_work : Int32
}

///|
/// Retain this audit when the existing checker closes the static Effect. The
/// computation audit, header, selector, changes and Mapping owners all share
/// the same finite work ceiling. No current JSON or check-success flag can
/// substitute for those original owners.
fn audit_local_update_completion_free(
  computation : EffectComputationCandidate,
  effects : @results.EffectStaticCandidate,
) -> CompletionFreeAudit {
  let checked = computation.checked
  let work = match checked.completion_free_audit {
    Complete(work) => work
    ProfileNotInstalled => return ProfileNotInstalled
    CompletionObserved => return CompletionObserved
  }
  audit_local_mapped_write(computation, effects, work)
}

///|
#derive(Eq)
priv enum LocalMappedWriteProfile {
  UpdateOnly
  ScalarUpsert
  MappedCreateOnly
  ScalarFile
  OrderedFile
}

///|
fn audit_local_mapped_write(
  computation : EffectComputationCandidate,
  effects : @results.EffectStaticCandidate,
  work : Int32,
  profile~ : LocalMappedWriteProfile = UpdateOnly,
) -> CompletionFreeAudit {
  let checked = computation.checked
  let headers = computation.headers
  let member_count = @syntax.effect_header_count(headers)
  let results = @results.effect_static_candidate_results(effects)
  let rules = @results.effect_static_candidate_mapping_rules(effects)
  let literals = @results.effect_static_candidate_mapping_literals(effects)
  if member_count == 0 ||
    !physical_equal(
      @results.effect_result_bindings_owner(results),
      checked_stage_results(checked),
    ) ||
    !physical_equal(@results.effect_result_bindings_headers(results), headers) ||
    !physical_equal(@results.effect_mapping_literals_rules(literals), rules) ||
    @results.effect_result_binding_count(results) != member_count ||
    @results.effect_mapping_rule_count(rules) != member_count {
    return ProfileNotInstalled
  }
  let static_work = @results.effect_static_candidate_work(effects)
  if work < 0 || static_work < 0 || static_work > 10000 - work {
    return ProfileNotInstalled
  }
  let mut remaining = 10000 - work - static_work
  // The existing single-member audit already includes the first member.
  if member_count - 1 > remaining {
    return ProfileNotInstalled
  }
  remaining -= member_count - 1
  let literal_count = @results.effect_mapping_literal_count(literals)
  let mut next_literal = 0
  let mut seen_delete = false
  let ordered = profile == OrderedFile
  let scalar_upsert = profile == ScalarUpsert
  let mapped_create = profile == MappedCreateOnly
  if (scalar_upsert || mapped_create) && member_count != 1 {
    return ProfileNotInstalled
  }
  for index in 0..<member_count {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    let rule = @results.effect_mapping_rule_at(rules, index).unwrap()
    let binding = @results.effect_mapping_shape_effect(
      @results.effect_mapping_rule_effect(rule),
    )
    let operation = @syntax.effect_header_kind(header)
    let allowed = match profile {
      UpdateOnly => operation == "update"
      ScalarUpsert => operation == "upsert"
      MappedCreateOnly => operation == "create"
      ScalarFile => operation == "update" || operation == "delete"
      OrderedFile =>
        operation == "update" || operation == "delete" || operation == "upsert"
    }
    if !allowed ||
      !@syntax.effect_header_contract_ref(header).has_prefix("mapping:") ||
      !physical_equal(
        binding,
        @results.effect_result_binding_at(results, index).unwrap(),
      ) ||
      !physical_equal(@results.effect_result_binding_header(binding), header) ||
      @results.effect_result_binding_result(binding) is None ||
      @environment.mapping_conversion_count(
        @results.effect_mapping_rule_conversions(rule),
      ) !=
      0 {
      return ProfileNotInstalled
    }
    let (kind, selector, fields) = @environment.mapping_permission_rule(
      @results.effect_mapping_rule_selection(rule),
    )
    if mapped_create {
      guard kind == operation &&
        selector == "none" &&
        literal_count == 0 &&
        @results.effect_mapping_rule_row_fields(rule) is Some(row_fields) else {
        return ProfileNotInstalled
      }
      let field_count = @environment.mapping_row_fields_count(row_fields)
      if field_count == 0 ||
        field_count != fields.length() ||
        field_count > remaining {
        return ProfileNotInstalled
      }
      remaining -= field_count
      continue
    }
    let selector_field = if ordered {
      if operation == "upsert" {
        "key_tuple"
      } else {
        "match_tuple"
      }
    } else if scalar_upsert {
      "key"
    } else {
      "id"
    }
    let mapping = @results.effect_mapping_shape_contract(
      @results.effect_mapping_rule_effect(rule),
    )
    let selector_count = if ordered {
      @environment.mapping_shape_tuple_field_count(mapping)
    } else {
      1
    }
    if kind != operation ||
      selector != selector_field ||
      (ordered && selector_count < 2) {
      return ProfileNotInstalled
    }
    // Checked Mapping rules already bind the tuple result field types and
    // exact authored order. Walk the same original bindings within this audit.
    let body = @decode.open_object(@syntax.effect_header_body(header)).unwrap()
    guard @decode.lookup(body, selector_field) is Some(_) else {
      return ProfileNotInstalled
    }
    let binding_count = @results.effect_result_field_binding_count(binding)
    if operation == "delete" {
      // DELETE binds only its correlated identity. There are no changed
      // fields, literals or values to normalize.
      if !fields.is_empty() || binding_count != selector_count {
        return ProfileNotInstalled
      }
      seen_delete = true
    }
    if binding_count > remaining {
      return ProfileNotInstalled
    }
    remaining -= binding_count
    let mut selectors = 0
    let mut field_changes = 0
    for field in 0..<binding_count {
      match
        @results.effect_result_field_binding_role(
          @results.effect_result_field_binding_at(binding, field).unwrap(),
        ) {
        EffectSelector if !ordered && !scalar_upsert => selectors += 1
        EffectUpsertKey if scalar_upsert => selectors += 1
        EffectTupleSelector(name) if ordered &&
          @environment.mapping_shape_tuple_field_at(mapping, selectors) ==
          Some(name) => selectors += 1
        EffectValue(_) if operation != "delete" => field_changes += 1
        _ => return ProfileNotInstalled
      }
    }
    if selectors != selector_count {
      return ProfileNotInstalled
    }
    if operation == "delete" {
      if next_literal < literal_count &&
        physical_equal(
          @results.effect_mapping_literal_rule(
            @results.effect_mapping_literal_at(literals, next_literal).unwrap(),
          ),
          rule,
        ) {
        return ProfileNotInstalled
      }
      continue
    }
    guard @decode.lookup(body, "set") is Some(changes) &&
      @decode.open_object(changes) is Ok(changes_object) else {
      return ProfileNotInstalled
    }
    let count = @decode.object_length(changes).unwrap()
    if count == 0 || count != fields.length() || count > remaining {
      return ProfileNotInstalled
    }
    remaining -= count
    let mut literal_changes = 0
    // Static admission appends literals in rule order. Consume only this
    // member's contiguous entries without regrouping or resetting work.
    while next_literal < literal_count {
      let literal = @results.effect_mapping_literal_at(literals, next_literal).unwrap()
      if !physical_equal(@results.effect_mapping_literal_rule(literal), rule) {
        break
      }
      if remaining <= 0 ||
        @results.effect_mapping_literal_origin(literal) != @results.InlineSet {
        return ProfileNotInstalled
      }
      remaining -= 1
      next_literal += 1
      match @results.effect_mapping_literal_value(literal) {
        Written(_) => ()
        Omitted => return CompletionObserved
      }
      let target = @results.effect_mapping_literal_target(literal)
      guard @decode.lookup(changes_object, target) is Some(entry) &&
        @decode.open_object(entry) is Ok(wrapper) &&
        @decode.lookup(wrapper, "literal") is Some(value) else {
        return ProfileNotInstalled
      }
      if @decode.object_length(value) is Some(_) ||
        @decode.array_length(value) is Some(_) {
        return ProfileNotInstalled
      }
      literal_changes += 1
    }
    if field_changes + literal_changes != count {
      return ProfileNotInstalled
    }
  }
  if next_literal != literal_count || (profile == ScalarFile && !seen_delete) {
    return ProfileNotInstalled
  }
  Complete(10000 - remaining)
}

///|
pub fn effect_program_local_update_completion_free_inventory(
  candidate : EffectProgramStaticCandidate,
) -> Result[LocalUpdateCompletionFreeInventory, CompletionFreeInventoryIssue] {
  match candidate.local_update_completion_free_audit {
    Complete(work) => Ok({ owner: candidate, audited_work: work, })
    ProfileNotInstalled => Err(ProfileNotInstalled)
    CompletionObserved => Err(CompletionObserved)
  }
}

///|
pub fn local_update_completion_free_inventory_matches(
  inventory : LocalUpdateCompletionFreeInventory,
  candidate : EffectProgramStaticCandidate,
) -> Bool {
  physical_equal(inventory.owner, candidate)
}

///|
pub fn local_update_completion_free_inventory_work(
  inventory : LocalUpdateCompletionFreeInventory,
) -> Int32 {
  inventory.audited_work
}

///|
/// Same original computation requirement closure plus the original static
/// scalar selector and Mapping audit. This is normalization custody, not support,
/// Source, Model, Preview, apply or physical resource authority.
struct LocalCommonUpdateCompletionFreeInventory {
  owner : EffectProgramStaticCandidate
  computation : LocalCommonNormalizationInventory
  audited_work : Int32
}

///|
/// An original ordered mapped UPDATE whose computation requires only
/// Source-view selection. The checked candidate still owns every Source.
struct LocalCommonUpdateSourceNormalizationInventory {
  owner : EffectProgramStaticCandidate
  computation : LocalCommonNormalizationInventory
  audited_work : Int32
}

///|
pub(all) enum LocalCommonUpdateNormalizationInventory {
  CompletionFree(LocalCommonUpdateCompletionFreeInventory)
  SourceCompleted(LocalCommonUpdateSourceNormalizationInventory)
}

///|
pub fn effect_program_common_update_completion_free_inventory(
  candidate : EffectProgramStaticCandidate,
) -> Result[
  LocalCommonUpdateCompletionFreeInventory,
  CompletionFreeInventoryIssue,
] {
  match audit_common_update_normalization_inventory(candidate, false) {
    Ok(CompletionFree(value)) => Ok(value)
    Ok(SourceCompleted(_)) => Err(CompletionObserved)
    Err(issue) => Err(issue)
  }
}

///|
/// Admit one completion-free mapped UPSERT with the checked scalar key.
/// The same requirement and Mapping walk grants no Catalog or write authority.
pub fn effect_program_common_scalar_upsert_completion_free_inventory(
  candidate : EffectProgramStaticCandidate,
) -> Result[
  LocalCommonUpdateCompletionFreeInventory,
  CompletionFreeInventoryIssue,
] {
  audit_common_mapped_write_normalization_inventory(
    candidate,
    false,
    ScalarUpsert,
  ).map(inventory => {
    let (computation, audited_work) = inventory
    { owner: candidate, computation, audited_work, }
  })
}

///|
/// Walk the checked computation once. Every completion must be the existing
/// resolver's exact Source occurrence and the entire ordered mapped set must
/// pass the existing shared audit within the same cumulative limit.
pub fn effect_program_common_update_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
) -> Result[
  LocalCommonUpdateNormalizationInventory,
  CompletionFreeInventoryIssue,
] {
  audit_common_update_normalization_inventory(candidate, true)
}

///|
fn audit_common_update_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
  allow_source_completion : Bool,
) -> Result[
  LocalCommonUpdateNormalizationInventory,
  CompletionFreeInventoryIssue,
] {
  audit_common_mapped_write_normalization_inventory(
    candidate,
    allow_source_completion,
    UpdateOnly,
  ).map(fn(inventory) {
    let (computation, audited_work) = inventory
    if local_common_normalization_entry_count(computation) == 0 {
      CompletionFree({ owner: candidate, computation, audited_work, })
    } else {
      SourceCompleted({ owner: candidate, computation, audited_work, })
    }
  })
}

///|
/// Retains the checked File mutation order and the same original Source
/// selection inventory. The scalar profile requires a correlated DELETE.
struct LocalCommonFileMutationNormalizationInventory {
  owner : EffectProgramStaticCandidate
  computation : LocalCommonNormalizationInventory
  audited_work : Int32
  ordered : Bool
}

///|
pub fn effect_program_common_file_mutation_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
  ordered~ : Bool = false,
) -> Result[
  LocalCommonFileMutationNormalizationInventory,
  CompletionFreeInventoryIssue,
] {
  let profile = if ordered { OrderedFile } else { ScalarFile }
  audit_common_mapped_write_normalization_inventory(candidate, true, profile).map(fn(
      inventory,
    ) {
      let (computation, audited_work) = inventory
      { owner: candidate, computation, audited_work, ordered, }
    },
  )
}

///|
pub fn local_common_file_mutation_normalization_ordered(
  inventory : LocalCommonFileMutationNormalizationInventory,
) -> Bool {
  inventory.ordered
}

///|
pub fn local_common_file_mutation_normalization_computation(
  inventory : LocalCommonFileMutationNormalizationInventory,
) -> LocalCommonNormalizationInventory {
  inventory.computation
}

///|
pub fn local_common_file_mutation_normalization_inventory_matches(
  inventory : LocalCommonFileMutationNormalizationInventory,
  candidate : EffectProgramStaticCandidate,
) -> Bool {
  physical_equal(inventory.owner, candidate) &&
  inventory.audited_work >= 0 &&
  local_common_normalization_inventory_matches(
    inventory.computation,
    candidate.computation.checked,
  )
}

///|
fn audit_common_mapped_write_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
  allow_source_completion : Bool,
  profile : LocalMappedWriteProfile,
) -> Result[
  (LocalCommonNormalizationInventory, Int32),
  CompletionFreeInventoryIssue,
] {
  let (computation, work) = match
    audit_common_effect_source_inventory(candidate, allow_source_completion) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let audited_work = match
    audit_local_mapped_write(
      candidate.computation,
      candidate.effects,
      work,
      profile~,
    ) {
    Complete(value) => value
    CompletionObserved => return Err(CompletionObserved)
    ProfileNotInstalled => return Err(ProfileNotInstalled)
  }
  Ok((computation, audited_work))
}

///|
/// Each installed write profile uses the original computation inventory and
/// pays once for checking that only Source completions were observed.
fn audit_common_effect_source_inventory(
  candidate : EffectProgramStaticCandidate,
  allow_source_completion : Bool,
) -> Result[
  (LocalCommonNormalizationInventory, Int32),
  CompletionFreeInventoryIssue,
] {
  let computation = match
    audit_local_common_normalization_inventory(
      candidate.computation.checked,
      10000,
    ) {
    Ok(value) => value
    Err(CompletionObserved) => return Err(CompletionObserved)
    Err(_) => return Err(ProfileNotInstalled)
  }
  let count = local_common_normalization_entry_count(computation)
  if count != 0 && !allow_source_completion {
    return Err(CompletionObserved)
  }
  let work = local_common_normalization_inventory_work(computation)
  if count > 10000 - work {
    return Err(ProfileNotInstalled)
  }
  for entry in computation.entries {
    if !(entry.original is Source(_)) {
      return Err(CompletionObserved)
    }
  }
  Ok((computation, work + count))
}

///|
pub fn effect_program_common_mapped_create_normalization_inventory(
  candidate : EffectProgramStaticCandidate,
) -> Result[LocalCommonNormalizationInventory, CompletionFreeInventoryIssue] {
  audit_common_mapped_write_normalization_inventory(
    candidate,
    true,
    MappedCreateOnly,
  ).map(pair => pair.0)
}

///|
pub fn local_common_update_source_normalization_computation(
  inventory : LocalCommonUpdateSourceNormalizationInventory,
) -> LocalCommonNormalizationInventory {
  inventory.computation
}

///|
pub fn local_common_update_source_normalization_inventory_matches(
  inventory : LocalCommonUpdateSourceNormalizationInventory,
  candidate : EffectProgramStaticCandidate,
) -> Bool {
  physical_equal(inventory.owner, candidate) &&
  inventory.audited_work >= 0 &&
  local_common_normalization_inventory_matches(
    inventory.computation,
    candidate.computation.checked,
  )
}

///|
pub fn local_common_update_completion_free_inventory_matches(
  inventory : LocalCommonUpdateCompletionFreeInventory,
  candidate : EffectProgramStaticCandidate,
) -> Bool {
  physical_equal(inventory.owner, candidate) &&
  inventory.audited_work >= 0 &&
  local_common_normalization_inventory_matches(
    inventory.computation,
    candidate.computation.checked,
  )
}
