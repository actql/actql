///|
pub struct ResidentBorrowedQueryCapture {
  source : () -> Result[@query.CapturedInputSource, String]
  matches : (@query.CapturedSourceRelationIdentity) -> Bool
  document : String
  retain_task : (@strategy.CapturedDAG, Int32) -> Bool
  issue : (
    @duckdb_host.NativeSourceEvidenceContext,
    @query.CapturedSourceRelationIdentity,
    @publication.RunEvidenceValue,
    String,
    String,
    String,
  ) -> Result[@publication.RunEvidenceValue, String]
  issue_wire : (
    @duckdb_host.NativeSourceEvidenceContext,
    @query.CapturedSourceRelationIdentity,
    @publication.RunEvidenceValue,
    String,
    String,
    String,
  ) -> Result[String, String]
  close : () -> Bool
}

///|
/// Borrow the checked acquisition and retain its receipt until the existing
/// captured slot takes over the allocation or the caller returns the capture.
pub async fn ResidentSourceAcquisitionTask::capture_borrowed_query(
  work : Self,
) -> Result[
  ResidentBorrowedQueryCapture,
  (ResidentSourceComputeIssue, () -> Bool),
] noraise {
  let ledger = work.ledger
  match work.acquire_cooperative() {
    Err(issue) => Err(issue)
    Ok(opened) => {
      let dag : Ref[(@strategy.CapturedDAG, Int32)?] = Ref(None)
      let closing = Ref(false)
      let closed = Ref(false)
      let close = () => {
        if closed.val {
          return true
        }
        closing.val = true
        let returned = match dag.val {
          None => opened.release_borrowed_capture(ledger)
          Some((owner, task)) => {
            guard opened.close_acquisition() else { return false }
            closed.val = true
            @strategy.close_captured_task_output(owner, task)
            @strategy.refresh_captured_retention(owner)
            true
          }
        }
        closed.val = returned
        returned
      }
      let current_source = () => {
        guard !closing.val &&
          opened.original_capture(ledger) is Ok((_, captured, _)) else {
          return Err("ClosedSourceCapture")
        }
        Ok(captured)
      }
      let retain_task = (owner, slot) => {
        if closing.val || dag.val is Some(_) {
          return false
        }
        guard opened.retain_in_captured_slot(owner, slot, () => closed.val)
          is Ok(_) else {
          return false
        }
        dag.val = Some((owner, slot))
        true
      }
      let issue = (context, identity, logical, scope, policy, time) => {
        guard !closing.val else { return Err("ClosedSourceCapture") }
        opened
        .query_publication_evidence(
          identity,
          logical,
          scope,
          policy,
          time,
          context~,
        )
        .map_err(_ => "SourceEvidenceUnavailable")
      }
      let capture : ResidentBorrowedQueryCapture = {
        source: current_source,
        matches: identity => {
          current_source().map(captured => {
            @query.captured_source_relation_identity_matches_source(
              identity, captured,
            )
          })
          is Ok(true)
        },
        document: opened.receipt_document(),
        retain_task,
        issue,
        issue_wire: (context, identity, logical, scope, policy, time) => {
          issue(context, identity, logical, scope, policy, time).map(
            @publication.run_evidence_value_json,
          )
        },
        close,
      }
      Ok(capture)
    }
  }
}
