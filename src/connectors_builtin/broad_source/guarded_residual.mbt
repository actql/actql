///|
/// Keep the Local child and acquisition run together before and after capture.
/// This is composition of existing owners, not a second execution state machine.
struct ClientBroadResidual {
  run : @acquisition_host.BroadHostRun
  residual : @local.ClientQueryResidual
}

///|
pub(all) enum ClientBroadResidualPreparationIssue {
  Acquisition(@acquisition_host.BroadHostIssue)
  Local(@local.ClientQueryResidualIssue)
}

///|
pub fn prepare_client_broad_residual(
  run : @acquisition_host.BroadHostRun,
  max_name_bytes : Int32,
  workspace~ : @strategy.QueryResidualWorkspace,
) -> Result[ClientBroadResidual, ClientBroadResidualPreparationIssue] {
  let (query, receipt, live, guards, limits) = match
    @acquisition_host.prepare_broad_host_residual_input(run) {
    Ok(value) => value
    Err(issue) => return Err(Acquisition(issue))
  }
  @local.prepare_client_query_residual(
    query,
    receipt,
    live,
    limits.execution,
    {
      max_work: limits.guards.max_work,
      max_bytes: limits.guards.max_bytes,
      max_nodes: limits.guards.max_nodes,
      max_depth: limits.guards.max_depth,
    },
    guards.max_rows,
    guards.max_value_bytes,
    max_name_bytes~,
    workspace~,
  )
  .map(residual => { run, residual, })
  .map_err(issue => Local(issue))
}

///|
pub fn client_broad_residual_execution(
  owner : ClientBroadResidual,
) -> @local.ManagedProviderExecution {
  @local.client_query_residual_execution(owner.residual)
}

///|
pub(all) enum ClientBroadResidualAdvanceIssue {
  Local(@connector.FixedComputeIssue)
  Stopped
}

///|
pub fn advance_client_broad_residual(
  owner : ClientBroadResidual,
  quantum : Int32,
) -> Result[Bool, ClientBroadResidualAdvanceIssue] {
  let execution = client_broad_residual_execution(owner)
  match @local.advance_managed_provider(execution, quantum) {
    Ok(Continue(..)) => Ok(false)
    Ok(Complete(_, ..)) => Ok(true)
    Ok(Stopped(..)) => Err(Stopped)
    Ok(Failed(issue, ..)) | Err(issue) => Err(Local(issue))
    Ok(AwaitIo(..)) | Ok(Waiting(..)) | Ok(Settling(_, ..)) => {
      @local.cancel_managed_provider(execution) |> ignore
      Err(Local(ComputeUnsupported))
    }
    Ok(CarrierComplete(_, ..)) => Err(Local(ComputeUnsupported))
  }
}

///|
pub fn complete_client_broad_residual(
  owner : ClientBroadResidual,
) -> Result[
  @duckdb_query.DuckDBBroadObservation,
  @acquisition_host.BroadHostIssue,
] {
  @acquisition_host.complete_broad_host_bounded_residual(
    owner.run,
    @local.client_query_residual_receipt(owner.residual),
    fn(query, receipt, guards, limits) {
      verified_client_query_residual(
        owner.residual,
        query,
        receipt,
        guards,
        limits,
      )
    },
    fn() {
      @local.cleanup_managed_provider(client_broad_residual_execution(owner))
    },
  )
}

///|
pub fn ClientBroadResidual::release_completed_workspace(
  self : Self,
) -> Result[Bool, @connector.FixedComputeIssue] {
  self.residual.release_completed_workspace()
}

///|
pub fn cleanup_client_broad_residual(
  owner : ClientBroadResidual,
) -> Result[Bool, @connector.FixedComputeIssue] {
  let child = client_broad_residual_execution(owner)
  if !@local.managed_provider_stopped(child) {
    return Ok(false)
  }
  // Revoke the acquisition only after stop. Cleanup also covers a failed Local
  // child that never reached adoption by the capture owner.
  match @acquisition_host.cleanup_broad_host_residual(owner.run) {
    Ok(true) => @local.cleanup_managed_provider(child)
    other => other
  }
}

///|
/// The shared Host supplies the exact configured limits to both execution and
/// capture. No adapter can substitute an unchecked output for this owner.
pub fn complete_client_broad_query_residual(
  residual : @local.ClientQueryResidual,
  issuer : @duckdb_query.DuckDBQueryIssuer,
  attempt : @duckdb_query.DuckDBBroadAttempt,
  limits : @duckdb_query.DuckDBBroadCompletionLimits,
) -> Result[
  @duckdb_query.DuckDBBroadObservation,
  @duckdb_query.DuckDBEvidenceIssue,
] {
  @duckdb_query.complete_duckdb_broad_bounded_capture(
    issuer,
    attempt,
    @local.client_query_residual_receipt(residual),
    fn(query, receipt, guards, admitted) {
      verified_client_query_residual(residual, query, receipt, guards, admitted)
    },
    fn() {
      @local.cleanup_managed_provider(
        @local.client_query_residual_execution(residual),
      )
    },
    limits,
  )
}

///|
fn verified_client_query_residual(
  residual : @local.ClientQueryResidual,
  query : @query.QuerySequence,
  receipt : @query.QueryReceipt,
  guards : @planning.QueryLogicalGuards,
  admitted : @duckdb_query.DuckDBBroadCompletionLimits,
) -> @execution.CompletedOutput? {
  if !@local.client_query_residual_matches_limits(
      residual,
      admitted.execution,
      {
        max_work: admitted.guards.max_work,
        max_bytes: admitted.guards.max_bytes,
        max_nodes: admitted.guards.max_nodes,
        max_depth: admitted.guards.max_depth,
      },
    ) {
    return None
  }
  @local.client_query_residual_output(
    residual,
    query,
    receipt,
    guards.max_rows,
    guards.max_value_bytes,
  )
}
