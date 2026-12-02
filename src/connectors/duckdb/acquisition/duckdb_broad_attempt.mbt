///|
pub(all) enum DuckDBBroadAttemptIssue {
  InvalidState
  Metadata(@duckdb.SourceTableIssue)
  Receiving(@duckdb.BroadReceivingIssue)
  Residual(@query.QueryGuardIssue)
  Retention(@planning.QueryRetentionIssue)
}

///|
priv enum DuckDBBroadState {
  Metadata
  Table(@duckdb.BroadTable)
  Receiving(@duckdb.BroadReceiving)
  AwaitingCleanup(@execution.CapturedRows)
  Ready(@execution.CapturedRows)
  Completed(DuckDBBroadCompletion)
  Retained(DuckDBBroadRetention)
  EvidenceIssued(DuckDBBroadRecords)
  Captured(DuckDBBroadObservation)
  Failed
}

///|
priv struct DuckDBBroadCompletion {
  _scan : @execution.CapturedRows
  output : @execution.CompletedOutput
}

///|
/// Host-private one-shot acquisition realization. Completion here means the
/// guarded computation is retained, not that observation evidence was issued.
struct DuckDBBroadAttempt {
  preparation : DuckDBQueryPreparation
  authority : DuckDBBroadAuthority?
  mut state : DuckDBBroadState
  mut residual_cleanup : (() -> Result[Bool, @connector.FixedComputeIssue])?
}

///|
pub fn prepare_duckdb_broad_attempt(
  preparation : DuckDBQueryPreparation,
) -> DuckDBBroadAttempt {
  { preparation, authority: None, state: Metadata, residual_cleanup: None, }
}

///|
/// Reclaim an adopted bounded residual only after failure or issuer revocation.
/// Keep its owner reachable when cleanup fails; retries never execute Compute.
/// Once that cleanup succeeds, retire closed evidence even when no residual
/// child was adopted. Issuer close alone revokes authority, not this custody.
pub fn cleanup_duckdb_broad_residual(
  attempt : DuckDBBroadAttempt,
) -> Result[Bool, @connector.FixedComputeIssue] {
  if attempt.residual_cleanup is Some(cleanup) {
    if !(attempt.state is Failed) {
      guard attempt.authority is Some(authority) &&
        !@planning.query_evidence_registration_live(
          authority.issuer.registration,
        ) else {
        return Ok(false)
      }
    }
    match cleanup() {
      Ok(true) => attempt.residual_cleanup = None
      other => return other
    }
  }
  let records = match attempt.state {
    EvidenceIssued(records) => records
    Captured(observation) => observation.records
    _ => return Ok(true)
  }
  if @planning.query_evidence_registration_live(
      records.authority.issuer.registration,
    ) ||
    !@planning.retire_query_evidence_custody(records.issued) {
    return Ok(false)
  }
  attempt.state = Failed
  Ok(true)
}

///|
pub fn abort_duckdb_broad_attempt(attempt : DuckDBBroadAttempt) -> Unit {
  // Acquisition cancellation cannot retroactively discard successful capture.
  // Issuer/provenance revocation is separate from cancelling pending execution.
  if attempt.state is Captured(_) {
    return
  }
  if attempt.state is Receiving(receiver) {
    @duckdb.abort_broad_receiving(receiver)
  }
  if attempt.state is EvidenceIssued(records) &&
    !@planning.retire_query_evidence_custody(records.issued) {
    // Do not discard the original holder after a rejected retirement.
    return
  }
  attempt.state = Failed
}

///|
fn[T] fail_duckdb_broad_attempt(
  attempt : DuckDBBroadAttempt,
  issue : DuckDBBroadAttemptIssue,
) -> Result[T, DuckDBBroadAttemptIssue] {
  abort_duckdb_broad_attempt(attempt)
  Err(issue)
}

///|
pub fn admit_duckdb_broad_metadata(
  attempt : DuckDBBroadAttempt,
  rows : Int32,
  fields : Array[(String, @duckdb.PhysicalType)],
  columns : Array[@decode.Cursor],
) -> Result[Unit, DuckDBBroadAttemptIssue] {
  guard attempt.state is Metadata else {
    return fail_duckdb_broad_attempt(attempt, InvalidState)
  }
  match
    @duckdb.admit_broad_table(attempt.preparation.broad, rows, fields, columns) {
    Ok(table) => {
      attempt.state = Table(table)
      Ok(())
    }
    Err(issue) => fail_duckdb_broad_attempt(attempt, Metadata(issue))
  }
}

///|
pub fn begin_duckdb_broad_receipt(
  attempt : DuckDBBroadAttempt,
  fields : Array[(String, @duckdb.PhysicalType)],
  physical : @duckdb.PhysicalResultLimits,
  max_metadata_work : Int32,
  retention : @execution.ValueLimits,
) -> Result[Unit, DuckDBBroadAttemptIssue] {
  guard attempt.state is Table(table) else {
    return fail_duckdb_broad_attempt(attempt, InvalidState)
  }
  match
    @duckdb.prepare_broad_receiving(
      table, fields, physical, max_metadata_work, retention,
    ) {
    Ok(receiver) => {
      attempt.state = Receiving(receiver)
      Ok(())
    }
    Err(issue) => fail_duckdb_broad_attempt(attempt, Receiving(issue))
  }
}

///|
pub fn accept_duckdb_broad_chunk(
  attempt : DuckDBBroadAttempt,
  rows : Int32,
  columns : Array[@decode.Cursor],
) -> Result[Unit, DuckDBBroadAttemptIssue] {
  guard attempt.state is Receiving(receiver) else {
    return fail_duckdb_broad_attempt(attempt, InvalidState)
  }
  match @duckdb.accept_broad_chunk(receiver, rows, columns) {
    Ok(_) => Ok(())
    Err(issue) => fail_duckdb_broad_attempt(attempt, Receiving(issue))
  }
}

///|
pub fn finish_duckdb_broad_receipt(
  attempt : DuckDBBroadAttempt,
) -> Result[Unit, DuckDBBroadAttemptIssue] {
  guard attempt.state is Receiving(receiver) else {
    return fail_duckdb_broad_attempt(attempt, InvalidState)
  }
  match @duckdb.finish_broad_receiving(receiver) {
    Ok(input) => {
      attempt.state = AwaitingCleanup(input)
      Ok(())
    }
    Err(issue) => fail_duckdb_broad_attempt(attempt, Receiving(issue))
  }
}

///|
/// Trusted Host calls this only after the same read transaction and all native
/// commands have settled and resource cleanup has succeeded. It is not a
/// serializable transport attestation or permission to issue capture evidence.
pub fn settle_duckdb_broad_transport(
  attempt : DuckDBBroadAttempt,
) -> Result[Unit, DuckDBBroadAttemptIssue] {
  guard attempt.state is AwaitingCleanup(input) else {
    return fail_duckdb_broad_attempt(attempt, InvalidState)
  }
  attempt.state = Ready(input)
  Ok(())
}

///|
pub fn execute_duckdb_broad_attempt(
  attempt : DuckDBBroadAttempt,
  limits : @execution.SequenceExecutionLimits,
  measurement : @query.QueryGuardMeasureLimits,
) -> Result[Unit, DuckDBBroadAttemptIssue] {
  guard attempt.state is Ready(input) else {
    return fail_duckdb_broad_attempt(attempt, InvalidState)
  }
  match
    execute_duckdb_broad_residual(
      attempt.preparation,
      input,
      limits,
      measurement,
    ) {
    Ok((completed, _)) => {
      guard @execution.completed_output(
          completed,
          @sourcequery.query_acquisition_capture(
            @query.query_sequence_requirement(
              @planning.query_material_owner(
                @planning.query_requirement_material(
                  attempt.preparation.requirement,
                ),
              ),
            ),
          ),
        )
        is Some(output) else {
        return fail_duckdb_broad_attempt(attempt, Residual(MissingOutput))
      }
      attempt.state = Completed({ _scan: input, output, })
      Ok(())
    }
    Err(issue) => fail_duckdb_broad_attempt(attempt, Residual(issue))
  }
}

///|
/// Internal residual result only; never expose pre-capture execution authority.
fn duckdb_broad_attempt_output(
  attempt : DuckDBBroadAttempt,
) -> @execution.CompletedOutput? {
  let completed = match attempt.state {
    Completed(value) => value
    Retained(value) => value.completion
    EvidenceIssued(value) => value.retention.completion
    Captured(value) => value.records.retention.completion
    _ => return None
  }
  Some(completed.output)
}

///|
/// Diagnostic count only, not a consumer-admissible completion or observation.
pub fn duckdb_broad_attempt_row_count(attempt : DuckDBBroadAttempt) -> Int32? {
  duckdb_broad_attempt_output(attempt).map(@execution.completed_row_count)
}
