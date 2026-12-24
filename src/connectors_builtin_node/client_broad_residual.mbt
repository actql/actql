///|
/// Run the DuckDB acquisition residual through the installed Node bridge.
pub(all) suberror ClientBroadResidualNodeIssue {
  Preparation(@duckdb_host.ClientBroadResidualPreparationIssue)
  Local(@connector.FixedComputeIssue)
  Acquisition(@duckdb_host.BroadHostIssue)
  Stopped
}

///|
#export_name("clientBroadResidualPrepare")
pub fn client_broad_residual_prepare(
  run : @duckdb_host.BroadHostRun,
  max_name_bytes : Int32,
) -> @duckdb_host.ClientBroadResidual raise ClientBroadResidualNodeIssue {
  match @duckdb_host.prepare_client_broad_residual(run, max_name_bytes) {
    Ok(owner) => owner
    Err(issue) => raise Preparation(issue)
  }
}

///|
#export_name("clientBroadResidualAdvance")
pub fn client_broad_residual_advance(
  owner : @duckdb_host.ClientBroadResidual,
  quantum : Int32,
) -> Bool raise ClientBroadResidualNodeIssue {
  match @duckdb_host.advance_client_broad_residual(owner, quantum) {
    Ok(done) => done
    Err(Stopped) => raise Stopped
    Err(Local(issue)) => raise Local(issue)
  }
}

///|
#export_name("clientBroadResidualCancel")
pub fn client_broad_residual_cancel(
  owner : @duckdb_host.ClientBroadResidual,
) -> Bool {
  @local.cancel_managed_provider(
    @duckdb_host.client_broad_residual_execution(owner),
  )
}

///|
#export_name("clientBroadResidualStopped")
pub fn client_broad_residual_stopped(
  owner : @duckdb_host.ClientBroadResidual,
) -> Bool {
  @local.managed_provider_stopped(
    @duckdb_host.client_broad_residual_execution(owner),
  )
}

///|
#export_name("clientBroadResidualComplete")
pub fn client_broad_residual_complete(
  owner : @duckdb_host.ClientBroadResidual,
) -> @duckdb_query.DuckDBBroadObservation raise ClientBroadResidualNodeIssue {
  match @duckdb_host.complete_client_broad_residual(owner) {
    Ok(value) => value
    Err(issue) => raise Acquisition(issue)
  }
}

///|
#export_name("clientBroadResidualCleanup")
pub fn client_broad_residual_cleanup(
  owner : @duckdb_host.ClientBroadResidual,
) -> Bool raise ClientBroadResidualNodeIssue {
  match @duckdb_host.cleanup_client_broad_residual(owner) {
    Ok(done) => done
    Err(issue) => raise Local(issue)
  }
}
