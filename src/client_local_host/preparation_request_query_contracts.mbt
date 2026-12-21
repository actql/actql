///|
/// The SAME Request funds its complete finite direct Query construction before
/// the Host builds declarations/capture vectors. Query issuer/shape and writer
/// inventories are the existing Model/Content-shared Query domain recipes;
/// this entry creates no Model, Source reader, Plan, Run or grant.
pub fn[I] admit_request_query_acquisition_contracts(
  owner : ClientRequestPreparation[I],
  input : I,
  query : String,
  evidence : String,
) -> (
  @planning.QueryEvidenceContracts,
  @publication_host.ClientDirectAcquisitionOccurrences,
) raise ClientRequestProgramPlanIssue {
  guard owner.phase == ProgramPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_capacity is Some(_) &&
    owner.compiled_program is Some(prepared) &&
    !owner.program_body_attempted else {
    raise Preparation(WrongPhase)
  }
  // The original Plan quote already funds the typed direct-occurrence selector.
  // There is no caller-supplied skip count or opaque occurrence reconstruction.
  let direct = match installed_direct_occurrences_owned(Pure(prepared)) {
    Err(issue) => raise Installed(issue)
    Ok(value) => value
  }
  admit_request_query_acquisition_contracts_for_original(
    owner, input, prepared, direct, query, evidence,
  )
}

///|
fn[I] admit_request_query_acquisition_contracts_for_original(
  owner : ClientRequestPreparation[I],
  input : I,
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  query : String,
  evidence : String,
) -> (
  @planning.QueryEvidenceContracts,
  @publication_host.ClientDirectAcquisitionOccurrences,
) raise ClientRequestProgramPlanIssue {
  // Both checked callers already selected this inventory under the SAME
  // working Request. Query still requires one exact occurrence for each
  // capture task; the Quote below checks this mapping before construction.
  guard request_query_acquisition_constructor_capacity(
      prepared, direct, query, evidence,
    )
    is Some(quote) else {
    raise Preparation(Policy)
  }
  owner.phase = Selecting
  let reserved = Ok(
    reserve_request_domain_graph_construction(
      owner,
      input,
      prepared,
      @execution.execution_capacity_execution_bytes(quote),
      retained_bytes=@execution.execution_capacity_retained_bytes(quote),
    ),
  ) catch {
    issue => Err(issue)
  }
  // A current callback may retire the original parent. Never revive it by
  // restoring a former phase after the checked grow refused that transition.
  if owner.phase == Selecting {
    owner.phase = ProgramPlanReserved
  }
  match reserved {
    Err(issue) => raise issue
    Ok(_) => ()
  }
  let contracts = match
    @row_source_host.admit_row_acquisition_contracts(query, evidence) {
    Err(issue) => raise ModelSource(issue)
    Ok(value) => value
  }
  owner.program_domain_quote = None
  (contracts, direct)
}

///|
// Existing Query/Row recipes plus the exact caller frontier, before entry.
// Retain the canonical protocols and bounded issuer outputs. Raw protocol
// parsing and Query writer traversal are simultaneous execution workspace.
fn request_query_acquisition_constructor_capacity(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  query : String,
  evidence : String,
) -> @execution.ExecutionCapacity? {
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  guard count > 0 &&
    count ==
    @strategy.graph_captured_prefix(
      @publication_host.prepared_client_graph(prepared),
    ) &&
    @row_source_host.row_acquisition_contracts_construction_capacity(
      query.length(),
      evidence.length(),
    )
    is Some(protocols) &&
    request_local_query_finished_writer_bytes() is Some(writer_workspace) &&
    @execution.preparation_array_representation(5L, 5L * count.to_int64(), true)
    is Some(arrays) &&
    @execution.preparation_representation_cost(arrays) is Some(array_bytes) &&
    @execution.preparation_representation_cost({
      // Fixed quote/grow/refusal/return products. Per Source: declared-source,
      // capability/candidate/choice, evidence context and limits, capacity and
      // Host locator products, including the selected row tuple H1/R2/W2.
      // Borrowed schema/Program/Provider are not copied.
      record_headers: 12L + 65L * count.to_int64(),
      reference_slots: 8L + 130L * count.to_int64(),
      scalar_words: 20L + 130L * count.to_int64(),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(array_bytes, controls, 1L)
    is Some(fixed) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(protocols),
      fixed,
      1L,
    )
    is Some(protocol_retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(protocols),
      fixed,
      1L,
    )
    is Some(protocol_execution) else {
    return None
  }
  let mut retained = protocol_retained
  let mut execution = protocol_execution
  for index in 0..<count {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      )
      is Some((stage, source, task)) &&
      task == index &&
      request_local_original_query_construction_bytes(prepared, stage, source)
      is Some(query_bytes) &&
      query_bytes >= writer_workspace &&
      @execution.checked_preparation_add_product(
        retained,
        query_bytes - writer_workspace,
        1L,
      )
      is Some(next_retained) &&
      @execution.checked_preparation_add_product(execution, query_bytes, 1L)
      is Some(next_execution) else {
      return None
    }
    retained = next_retained
    execution = next_execution
  }
  @execution.execution_capacity(retained, execution)
}
