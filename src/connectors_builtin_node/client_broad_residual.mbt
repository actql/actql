///|
/// Run the DuckDB acquisition residual through the installed Node bridge.
pub(all) suberror ClientBroadResidualNodeIssue {
  Preparation(@broad_source.ClientBroadResidualPreparationIssue)
  Local(@connector.FixedComputeIssue)
  Acquisition(@duckdb_host.BroadHostIssue)
  Stopped
}

///|
#export_name("clientBroadResidualPrepare")
pub fn client_broad_residual_prepare(
  run : @duckdb_host.BroadHostRun,
  max_name_bytes : Int32,
) -> @broad_source.ClientBroadResidual raise ClientBroadResidualNodeIssue {
  match @broad_source.prepare_client_broad_residual(run, max_name_bytes) {
    Ok(owner) => owner
    Err(issue) => raise Preparation(issue)
  }
}

///|
#export_name("clientBroadResidualAdvance")
pub fn client_broad_residual_advance(
  owner : @broad_source.ClientBroadResidual,
  quantum : Int32,
) -> Bool raise ClientBroadResidualNodeIssue {
  match @broad_source.advance_client_broad_residual(owner, quantum) {
    Ok(done) => done
    Err(Stopped) => raise Stopped
    Err(Local(issue)) => raise Local(issue)
  }
}

///|
#export_name("clientBroadResidualCancel")
pub fn client_broad_residual_cancel(
  owner : @broad_source.ClientBroadResidual,
) -> Bool {
  @local.cancel_managed_provider(
    @broad_source.client_broad_residual_execution(owner),
  )
}

///|
#export_name("clientBroadResidualStopped")
pub fn client_broad_residual_stopped(
  owner : @broad_source.ClientBroadResidual,
) -> Bool {
  @local.managed_provider_stopped(
    @broad_source.client_broad_residual_execution(owner),
  )
}

///|
#export_name("clientBroadResidualComplete")
pub fn client_broad_residual_complete(
  owner : @broad_source.ClientBroadResidual,
) -> @duckdb_query.DuckDBBroadObservation raise ClientBroadResidualNodeIssue {
  match @broad_source.complete_client_broad_residual(owner) {
    Ok(value) => value
    Err(issue) => raise Acquisition(issue)
  }
}

///|
#export_name("clientBroadResidualCleanup")
pub fn client_broad_residual_cleanup(
  owner : @broad_source.ClientBroadResidual,
) -> Bool raise ClientBroadResidualNodeIssue {
  match @broad_source.cleanup_client_broad_residual(owner) {
    Ok(done) => done
    Err(issue) => raise Local(issue)
  }
}
