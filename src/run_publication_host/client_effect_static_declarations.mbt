///|
/// Checked declaration facts only. This metadata never denotes a resolved
/// physical target, captured Preview, credential, grant or approval.
#derive(Eq, Debug)
pub(all) enum ClientEffectStaticContractDeclaration {
  MappingDeclaration(String, String, String)
  CommandDeclaration(String, String, String)
}

///|
#derive(Eq, Debug)
pub(all) enum ClientEffectStaticInputDeclaration {
  ResultDeclaration(String)
  TableInputDeclaration(String)
  NoRowInputDeclaration
}

///|
#derive(Eq, Debug)
pub(all) struct ClientEffectStaticMemberDeclaration {
  member_ordinal : Int32
  stage_ordinal : Int32
  effect_id : String
  effect_kind : String
  contract : ClientEffectStaticContractDeclaration
  input : ClientEffectStaticInputDeclaration
  failure_policy : String
}

///|
/// A readonly snapshot, not opaque execution custody. A later wire issuer
/// must read the original Owners again, never trust a caller's copied snapshot.
#derive(Eq, Debug)
pub(all) struct ClientEffectStaticDeclarationSet {
  program : ClientProgramIdentity
  compiled_plan_cid : String
  check_environment_cid : String
  unit_id : String
  members : Array[ClientEffectStaticMemberDeclaration]
}

///|
#derive(Debug)
pub(all) enum ClientEffectStaticDeclarationIssue {
  ForeignCompilation
  InvalidLimits
  WorkLimit
  IncompleteInventory
  Member(ClientEffectMemberDescriptorIssue)
}

///|
/// Project the original checked Effect set with one shared finite work bound.
/// The member descriptor keeps Mapping and Command resolution with its Owner.
/// Neither a Checkpoint nor current approval can be inferred from these facts.
pub fn client_effect_static_declarations(
  prepared : PreparedClientEffectComputation,
  compiled : ClientEffectCompilation,
  max_members : Int32,
  max_work : Int32,
) -> Result[
  ClientEffectStaticDeclarationSet,
  ClientEffectStaticDeclarationIssue,
] {
  if !physical_equal(compiled.owner, prepared) {
    return Err(ClientEffectStaticDeclarationIssue::ForeignCompilation)
  }
  // Reuse the finite original Effect-checkpoint member projection profile.
  if max_members < 1 || max_members > 64 || max_work < 1 || max_work > 10000 {
    return Err(InvalidLimits)
  }
  let headers = @checked.effect_program_static_headers(prepared.candidate)
  let count = @syntax.effect_header_count(headers)
  if count < 1 || count > max_members {
    return Err(IncompleteInventory)
  }
  let effects = @checked.effect_program_static_effects(prepared.candidate)
  let shapes = @stage_results.effect_mapping_rules_shapes(
    @stage_results.effect_static_candidate_mapping_rules(effects),
  )
  let commands = @stage_results.effect_static_candidate_command_inputs(effects)
  let mapping_count = @stage_results.effect_mapping_shape_count(shapes)
  let command_count = @stage_results.effect_command_input_count(commands)
  // Charge an upper bound for each complete descriptor scan before allocating
  // its snapshot. Do not reset the caller's total work for every member.
  if count > max_work ||
    mapping_count > max_work - count ||
    command_count > max_work - count - mapping_count {
    return Err(WorkLimit)
  }
  let descriptor_work = count + mapping_count + command_count
  // Each member also has one outer read and three admitted contract fields.
  if max_work - descriptor_work < 4 {
    return Err(WorkLimit)
  }
  let per_member_work = descriptor_work + 4
  if count > max_work / per_member_work {
    return Err(WorkLimit)
  }
  let members : Array[ClientEffectStaticMemberDeclaration] = []
  for index in 0..<count {
    guard @syntax.effect_header_at(headers, index) is Some(header) else {
      return Err(IncompleteInventory)
    }
    let stage = @syntax.effect_header_stage(header)
    let id = @syntax.effect_header_id(header)
    let (
      ordinal,
      selected_id,
      kind,
      target,
      reference,
      cid,
      result,
      failure,
      table,
    ) = match
      client_effect_member_descriptor(prepared, stage, id, descriptor_work) {
      Ok(value) => value
      Err(issue) => return Err(Member(issue))
    }
    if ordinal != index || selected_id != id {
      return Err(IncompleteInventory)
    }
    let input = match (result, table) {
      (Some(result), None) => ResultDeclaration(result)
      (None, Some(table)) => TableInputDeclaration(table)
      (None, None) => NoRowInputDeclaration
      (Some(_), Some(_)) => return Err(IncompleteInventory)
    }
    let contract = if kind == "command" {
      CommandDeclaration(reference, cid, target)
    } else {
      MappingDeclaration(reference, cid, target)
    }
    members.push({
      member_ordinal: index,
      stage_ordinal: stage,
      effect_id: id,
      effect_kind: kind,
      contract,
      input,
      failure_policy: failure,
    })
  }
  Ok({
    program: prepared_client_effect_identity(prepared),
    compiled_plan_cid: @publication.publication_contract_identity(
      compiled.compiled.compiled_plan,
    ),
    check_environment_cid: prepared_client_effect_computation_environment_cid(
      prepared,
    ),
    unit_id: client_effect_compilation_unit_id(compiled),
    members,
  })
}
