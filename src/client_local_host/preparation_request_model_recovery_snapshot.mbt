///|
/// Fund the inspected saved snapshot and its private cursor on the original
/// Request before decoding. The receiving Source allocation remains separate.
pub fn[I] reserve_request_model_recovery_snapshot(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, ClientRequestPreparationIssue] {
  reserve_request_model_recovery_construction(
    owner,
    input,
    request,
    definition,
    () => model_recovery_snapshot_capacity(bytes, nodes, depth),
  )
}

///|
/// The saved Source snapshot has the same parser layout before and after the
/// recovery Request transfers its construction custody to the managed Plan.
pub fn model_recovery_snapshot_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard program_artifact_parse_layout((bytes, nodes, depth)) is Some(geometry) &&
    @execution.preparation_representation_cost(geometry.value) is Some(retained) &&
    @execution.preparation_representation_cost(geometry.temporary)
    is Some(scratch) &&
    @execution.checked_preparation_add_product(retained, scratch, 1L)
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
/// Charge the retained and working construction on the same recovery Request.
/// The capacity describes constructor overlap, not a physical Source grant.
pub fn[I] reserve_request_model_recovery_construction(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  measure : () -> @execution.ExecutionCapacity?,
) -> Result[Unit, ClientRequestPreparationIssue] {
  match request_model_recovery_ledger(owner, input, request, definition) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard measure() is Some(extent) else { return Err(Policy) }
  owner.phase = Selecting
  defer {
    owner.phase = ModelRecovery
  }
  grow_selected_model_recovery_construction(owner, input, extent)
}

///|
// The enclosing material constructor already holds Selecting over the exact
// Request/Definition. Its owned compiler and environment can grow here.
fn[I] grow_selected_model_recovery_construction(
  owner : ClientRequestPreparation[I],
  input : I,
  extent : @execution.ExecutionCapacity,
) -> Result[Unit, ClientRequestPreparationIssue] {
  let (r, e) = match
    @resources.preparation_capacity_working_extents(owner.capacity, input) {
    Err(issue) => return Err(Capacity(issue))
    Ok(value) => value
  }
  guard @execution.checked_preparation_add_product(
      r,
      @execution.execution_capacity_retained_bytes(extent),
      1L,
    )
    is Some(next_r) &&
    @execution.checked_preparation_add_product(
      r,
      @execution.execution_capacity_execution_bytes(extent),
      1L,
    )
    is Some(next_e) else {
    return Err(Policy)
  }
  @resources.reserve_working_preparation_phase(
    owner.capacity,
    input,
    next_r,
    Int64::max(e, next_e),
  ).map_err(issue => Capacity(issue))
}
