///|
/// The exact admitted syntax retained by this completed check. This reader
/// neither reparses the source nor supplies an execution or Effect permission.
pub fn checked_source_program(program : CheckedProgram) -> @syntax.Program {
  program.source
}

///|
/// Semantic source identity, separate from process-local ownership handles.
pub fn source_identity(
  program : CheckedProgram,
) -> @context.ProgramSourceIdentity {
  program.identity
}

///|
pub fn incoming_gates(
  program : CheckedProgram,
) -> @context.ProgramIncomingGates {
  program.gates
}

///|
/// Selection provenance; the per-Unit contract set is exposed separately.
pub fn contract_inventory(
  program : CheckedProgram,
) -> @context.CoreContractInventory {
  program.contracts
}

///|
/// Exact expression profiles admitted while checking this Program. These are
/// lowering inputs, not backend capabilities or an execution permit.
pub fn selected_expression_profiles(
  program : CheckedProgram,
) -> @context.ExpressionProfiles {
  program.expression_profiles
}

///|
pub fn unit_contract_count(program : CheckedProgram, unit : Int32) -> Int32? {
  program.units.get(unit).map(value => value.contracts.length())
}

///|
pub fn unit_contract_at(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
) -> (String, @context.CoreContractBody)? {
  match program.units.get(unit) {
    None => None
    Some(value) => value.contracts.get(index)
  }
}

///|
pub fn unit_result_import_count(
  program : CheckedProgram,
  unit : Int32,
) -> Int32? {
  program.units.get(unit).map(value => value.interfaces.length())
}

///|
/// The interface preserves the consumer input name and exact producer port.
pub fn unit_result_import_at(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
) -> BuiltResultInterface? {
  match program.units.get(unit) {
    None => None
    Some(value) => value.interfaces.get(index)
  }
}

///|
pub fn unit_contracts_cid(program : CheckedProgram, index : Int32) -> String? {
  program.units.get(index).map(unit => unit.contracts_cid)
}

///|
/// The checked local used-value identity, not the Program-wide invocation
/// value identity. A local Invocation must use the same Unit coordinate as
/// its Unit Definition and contract closure.
pub fn unit_used_values_cid(program : CheckedProgram, index : Int32) -> String? {
  @context.program_identity_stage_at(program.identity, index).map(stage => {
    @context.stage_identity_parameter_values_cid(stage)
  })
}

///|
/// The policy selected during this Program check. It is not a current grant
/// or proof that the checked computation has executed.
pub fn checked_local_policy_cid(program : CheckedProgram) -> String {
  let selected = checked_selected_policy(program)
  let reconciled = @context.policy_context(selected)
  let wired = @context.reconciled_wiring(reconciled)
  @policy.cid(@context.stage_policy(@context.wired_stage_contexts(wired)))
}

///|
pub fn unit_import_cid_count(program : CheckedProgram, unit : Int32) -> Int32? {
  program.units.get(unit).map(value => value.imports.length())
}

///|
pub fn unit_import_cid_at(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
) -> String? {
  program.units.get(unit).bind(value => value.imports.get(index))
}

///|
pub fn unit_gate_cid_count(program : CheckedProgram, unit : Int32) -> Int32? {
  program.units.get(unit).map(value => value.gates.length())
}

///|
pub fn unit_gate_cid_at(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
) -> String? {
  program.units.get(unit).bind(value => value.gates.get(index))
}

///|
pub fn unit_publication_count(
  program : CheckedProgram,
  index : Int32,
) -> Int32? {
  program.units.get(index).map(unit => unit.publications.length())
}

///|
/// Read an owned binding without copying its candidate or dependency arrays.
pub fn unit_publication_at(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
) -> PublicationExecution? {
  match program.units.get(unit) {
    None => None
    Some(unit) => unit.publications.get(index)
  }
}

///|
pub fn publication_selection(
  value : PublicationExecution,
) -> @context.PublicationRowLimit {
  value.selection
}

///|
/// Name of the exact checked Unit Result port selected for publication.
pub fn publication_result_name(value : PublicationExecution) -> String {
  let selected = @context.publication_row_limit_result(value.selection)
  @publication.name(@publication.port_result(selected.port))
}

///|
/// The exact checked Result row contract, after the Result port's projection.
/// This is type evidence only, not Result availability or Run authority.
pub fn publication_row_value_contract(
  value : PublicationExecution,
) -> @contract.Contract? {
  let selected = @context.publication_row_limit_result(value.selection)
  @schema.as_object(@publication.port_schema(selected.port))
}

///|
pub fn publication_rows(value : PublicationExecution) -> @wire.LimitClaim? {
  value.rows
}

///|
pub fn publication_bytes(value : PublicationExecution) -> @wire.LimitClaim {
  value.bytes
}

///|
pub fn publication_phase(value : PublicationExecution) -> PublicationPhase {
  value.phase
}

///|
pub fn publication_failure(value : PublicationExecution) -> PublicationFailure {
  value.failure
}

///|
/// Envelope requirements are Program-wide, not repeated per Unit. The bound
/// retains its expression site, demand and selected policy for execution.
pub fn expression_bound_count(program : CheckedProgram) -> Int32 {
  match program.units.get(0) {
    None => 0
    Some(unit) => unit.expression_execution.length()
  }
}

///|
/// Complete expression dispositions, including static profile and pattern
/// validation. Runtime bound reads alone are not this complete inventory.
pub fn expression_closure(
  program : CheckedProgram,
) -> @context.ProgramExpressionClosure? {
  program.units.get(0).map(unit => unit.expressions)
}

///|
pub fn expression_bound_at(
  program : CheckedProgram,
  index : Int32,
) -> @context.TextBoundResolution? {
  match program.units.get(0) {
    None => None
    Some(unit) => unit.expression_execution.get(index).map(value => value.bound)
  }
}

///|
/// Preserve the owning requirement alongside the runtime bound. Indices refer
/// to the returned closure only, not to a public persistent identity.
pub fn expression_execution_at(
  program : CheckedProgram,
  index : Int32,
) -> ExpressionExecution? {
  match program.units.get(0) {
    None => None
    Some(unit) => unit.expression_execution.get(index)
  }
}

///|
pub fn expression_execution_owner(
  value : ExpressionExecution,
) -> @context.ProgramExpressionClosure {
  value.owner
}

///|
pub fn expression_execution_requirement_index(
  value : ExpressionExecution,
) -> Int32 {
  value.requirement_index
}

///|
pub fn expression_execution_bound(
  value : ExpressionExecution,
) -> @context.TextBoundResolution {
  value.bound
}
