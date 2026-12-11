///|
/// Reuse the already-backed canonical value for the closed Compiled Plan.
/// This is the same full shape, identity and canonical emission admission as
/// the wire reader; it never creates a checked compilation or Run authority.
pub fn admit_saved_compiled_plan_value(
  wire : String,
  value : @json.CanonicalValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[PublicationContract, PublicationContractIssue] {
  if max_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(InvalidLimits)
  }
  let admitted = admit_publication_contract_material(
    contract_spec("compiled_plan").unwrap(),
    value,
    wire,
    max_bytes,
    max_nodes,
    max_depth,
  )
  match admitted {
    Ok(value) if value.wire == Some(wire) => Ok(value)
    Ok(_) => Err(InvalidWire)
    Err(issue) => Err(issue)
  }
}

///|
/// Compare fields borrowed from the admitted immutable owners, not reparsed
/// wire copies. This checks correspondence only, never access or execution.
pub fn saved_compiled_plan_matches_definition(
  plan : PublicationContract,
  definition : PublicationContract,
  program_cid : String?,
) -> Bool {
  if plan.name != "compiled_plan" ||
    definition.name != "run_definition" ||
    contract_string(definition, "compiled_plan_cid") != Some(plan.identity) {
    return false
  }
  guard contract_string(plan, "program_definition_cid") is Some(actual) else {
    return false
  }
  match program_cid {
    Some(expected) => actual == expected
    None => true
  }
}

///|
pub(all) enum SavedRunPlanMapIssue {
  InvalidSavedLogicalMap
  ForeignSavedLogicalMap
}

///|
/// Check the saved Plan's owner before opening its logical map. False denotes
/// foreign Run, Plan View or Program data. Map admission and binding stay distinct.
pub fn check_saved_run_plan_binding(
  plan : PublicationContract,
  definition : PublicationContract,
  view_plan_cid : String,
  program_cid : String,
  read_map : () -> @json.CanonicalValue?,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Bool, SavedRunPlanMapIssue] {
  if plan.identity != view_plan_cid ||
    !saved_compiled_plan_matches_definition(plan, definition, Some(program_cid)) {
    return Ok(false)
  }
  guard read_map() is Some(value) else { return Err(InvalidSavedLogicalMap) }
  guard admit_interactive_run_evidence_value(
      "logical_map", value, max_bytes, max_nodes, max_depth,
    )
    is Ok(map) else {
    return Err(InvalidSavedLogicalMap)
  }
  check_interactive_logical_map_binding(
    map, plan, max_bytes, max_nodes, max_depth,
  )
  .map(_ => true)
  .map_err(_ => ForeignSavedLogicalMap)
}

///|
/// Borrow the checked environment from the Template committed by this Run.
/// The caller must admit the original Template wire before this comparison.
/// This does not admit a Run or confer authority to read its explanation.
pub fn saved_run_template_environment(
  template : RunEvidenceValue,
  definition : PublicationContract,
  program_cid : String,
  parameters_cid : String,
) -> String? {
  if template.name != "bound_invocation_template" ||
    definition.name != "run_definition" ||
    contract_string(definition, "invocation_template_cid") !=
    Some(template.identity) ||
    contract_string_from_value(template.value, "program_definition_cid") !=
    Some(program_cid) ||
    contract_string_from_value(template.value, "parameter_values_cid") !=
    Some(parameters_cid) {
    return None
  }
  contract_string_from_value(template.value, "check_environment_cid")
}

///|
/// Closed compiled_plan field-rule/identity-preimage constructor DATA. The
/// codec owns parser, canonical tree, hash, text writer and their controls.
/// Malformed object widths are bounded by the measured node count before
/// shape rejection; valid identity preimages contain at most nine fields.
pub fn saved_compiled_plan_validation_construction(
  nodes : Int32,
) -> @shape.CollectionConstructionExtent? {
  if nodes < 1 {
    return None
  }
  let n = nodes.to_int64()
  @shape.collection_construction_extent({
    // Eight field/rule records, ContractSpec/Some, detached field tuples,
    // allowed-key Array, identity-preimage tuples and root/FrozenArray.
    records: 8L + 8L + 2L + n + 9L + 2L + 8L,
    record_references: 3L * 8L + 8L + 5L + 2L * n + 2L * 9L + 2L + 8L,
    record_words: 8L,
    // Include the bounded-contract canonical-wire name selector and the
    // empty default nested-artifact inventory from the same admission call.
    reference_arrays: 4L + 1L + 1L,
    reference_items: 8L + n + 10L + 9L + 13L,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  })
}

///|
/// Closed Run Definition counterpart of the saved Compiled Plan reader.
/// Nine declared field/rule entries, eleven complete keys and ten preimage
/// keys come from the SAME run_definition contract, not a second validator.
pub fn saved_run_definition_validation_construction(
  nodes : Int32,
) -> @shape.CollectionConstructionExtent? {
  if nodes < 1 {
    return None
  }
  let n = nodes.to_int64()
  @shape.collection_construction_extent({
    records: 9L + 9L + 2L + n + 10L + 2L + 8L,
    record_references: 3L * 9L + 9L + 5L + 2L * n + 2L * 10L + 2L + 8L,
    record_words: 9L,
    reference_arrays: 4L + 1L + 1L,
    reference_items: 9L + n + 11L + 10L + 13L,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  })
}
