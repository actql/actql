///|
/// Borrow one original checked pair for the installed collection issuer.
/// This read does not issue a target Reference or authorize acquisition/apply.
#export_name("clientProgramEffectPublishedStoreBinding")
pub fn client_program_effect_published_store_binding(
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  max_work : Int32,
) -> Result[
  @check_environment.StoreCommandBinding?,
  @strategy.CapturedEffectProposalIssue,
] {
  @strategy.captured_effect_published_store_binding(
    inputs, member_index, max_work,
  )
}

///|
fn client_store_command_resource_identity(
  pair : @check_environment.StoreCommandBinding,
) -> String? {
  let mapping = @check_environment.mapping_shape_member(
    @check_environment.store_command_mapping(pair),
  )
  guard @decode.open_object(@check_environment.member_body(mapping)) is Ok(body) &&
    @decode.lookup(body, "resource_identity_cid") is Some(identity) &&
    @decode.text(identity) is Ok(identity) else {
    return None
  }
  Some(identity)
}

///|
/// Bounded DATA selection from the already checked original pair. This is not
/// an installation, Reference issuer, permission or replacement pair.
pub fn client_program_effect_store_command_selection(
  pair : @check_environment.StoreCommandBinding,
) -> Result[Array[String], @admitted.ReferenceIssue] {
  let mapping = @check_environment.store_command_mapping(pair)
  let command = @check_environment.store_command_target(pair)
  let catalog = @check_environment.catalog_member(
    @check_environment.command_target_catalog(command),
  )
  guard client_store_command_resource_identity(pair) is Some(identity) else {
    return Err(InvalidIdentity)
  }
  Ok([
    @check_environment.mapping_shape_target(mapping),
    @check_environment.mapping_shape_reference(mapping),
    @check_environment.mapping_shape_cid(mapping),
    @check_environment.command_target_id(command),
    @check_environment.command_target_cid(command),
    @check_environment.member_cid(catalog),
    @check_environment.command_target_resource_kind(command),
    identity,
  ])
}

///|
fn client_store_reference_cursor(
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @decode.Cursor? {
  if wire.length() > max_bytes {
    return None
  }
  guard @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(tree) &&
    @decode.admit(tree, {
      max_nodes,
      max_depth,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) else {
    return None
  }
  Some(cursor)
}

///|
/// The actual installed collection supplies its original issuer. Match the
/// admitted Mapping identity before borrowing the existing value Owner; the
/// captured-input binder still requires this exact nominal pair afterwards.
#export_name("clientProgramIssueStoreCollectionReference")
pub fn client_program_issue_store_collection_reference(
  pair : @check_environment.StoreCommandBinding,
  issuer : @admitted.ReferenceIssuer,
  resource_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@admitted.CheckedValue, @admitted.ReferenceIssue] {
  if max_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(InvalidLimits)
  }
  if @check_environment.command_target_resource_kind(
      @check_environment.store_command_target(pair),
    ) !=
    "file_collection" {
    return Err(ContractMismatch)
  }
  guard client_store_command_resource_identity(pair) is Some(identity) &&
    client_store_reference_cursor(
      resource_wire, max_bytes, max_nodes, max_depth,
    )
    is Some(resource) &&
    @decode.open_object(resource) is Ok(body) &&
    @decode.lookup(body, "identity_cid") is Some(actual) &&
    @decode.text(actual) is Ok(actual_identity) &&
    actual_identity == identity else {
    return Err(InvalidIdentity)
  }
  let contract_wire = "{\"nullable\":false,\"resource_kind\":\"file_collection\",\"type\":\"resource_ref\"}"
  guard client_store_reference_cursor(
      contract_wire, max_bytes, max_nodes, max_depth,
    )
    is Some(cursor) &&
    @parameter_contract.read_checked(cursor, {
      max_nodes,
      max_depth,
      max_text_bytes: max_bytes,
    })
    is Ok(contract) else {
    return Err(InvalidLimits)
  }
  @admitted.issue_reference(issuer, contract, resource_wire, {
    max_bytes,
    max_nodes,
    max_depth,
    max_text_units: max_bytes,
  })
}

///|
#export_name("clientProgramBindEffectCommandTarget")
pub fn client_program_bind_effect_command_target(
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  pair : @check_environment.StoreCommandBinding,
  reference : @admitted.CheckedValue,
  max_work : Int32,
) -> Result[
  @strategy.CapturedEffectCommandTarget,
  @strategy.CapturedEffectProposalIssue,
] {
  @strategy.bind_captured_effect_command_target(
    inputs, member_index, pair, reference, max_work,
  )
}

///|
/// The ordinary row-only entry remains unchanged. Only this typed original
/// can supply a published target without adding it to the query schema.
#export_name("clientProgramEffectProposalBeginWithTarget")
pub fn client_program_effect_proposal_begin_with_target(
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  max_fields : Int32,
  max_work : Int32,
  target : @strategy.CapturedEffectCommandTarget,
) -> Result[
  @strategy.CapturedEffectProposalPlan,
  @strategy.CapturedEffectProposalIssue,
] {
  @strategy.prepare_captured_effect_proposal_plan(
    inputs,
    member_index,
    max_fields,
    max_work,
    published_target=Some(target),
  )
}

///|
#export_name("clientProgramEffectProposalBeginWithTargetAndKey")
pub fn client_program_effect_proposal_begin_with_target_and_key(
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  max_fields : Int32,
  max_work : Int32,
  target : @strategy.CapturedEffectCommandTarget,
  input_key : @strategy.CapturedEffectCommandKeyValidation,
) -> Result[
  @strategy.CapturedEffectProposalPlan,
  @strategy.CapturedEffectProposalIssue,
] {
  @strategy.prepare_captured_effect_proposal_plan(
    inputs,
    member_index,
    max_fields,
    max_work,
    published_target=Some(target),
    input_key=Some(input_key),
  )
}

///|
#export_name("clientProgramEffectStoreCommandSelection")
pub fn client_program_effect_store_command_selection__js(
  js_arg_0 : @check_environment.StoreCommandBinding,
) -> Result[FixedArray[String], @admitted.ReferenceIssue] {
  let js_boundary_export_result = client_program_effect_store_command_selection(
    js_arg_0,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(FixedArray::from_array(js_boundary_success_0[:]))
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
