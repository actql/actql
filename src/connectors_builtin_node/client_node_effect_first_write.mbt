///|
/// Borrow the submitted Effect's current AQLB Write. The same installed
/// Run owner seals the candidates, then the Journal reports the original
/// commit or verifies its complete successors on an uncertain reply.
#export_name("clientCommitNodeEffectFirstWrite")
pub fn client_commit_node_effect_first_write(
  journal : @node_journal.Journal,
  owner : @client_local_host.ClientInstalledManagedRun,
  materials : @publication_host.ClientEffectJournalMaterials,
  intent : @publication_host.ClientSubmittedIntent,
  select_submission : (@node_journal.WriteRows) -> @publication_host.ClientLocalNodeValuesSubmission,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  started_at : Double,
  request_observed_at : String,
  max_records : Int32,
  fund_body : (Int64) -> Bool,
  fund_candidate : (Int64, Int64) -> Bool,
  fund_encoding : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> (ClientNodePendingStart, String) {
  let mut candidate = None
  let outcome = journal.commit_run_write(
    rows => {
      let submitted = select_submission(rows)
      let records = rows.record_reader()
      let (pending, admission_wire, plan) = match
        @client_local_host.prepare_installed_node_effect_first_write(
          owner,
          materials,
          intent,
          submitted,
          policy,
          publisher,
          started_at,
          request_observed_at,
          max_records,
          point => {
            let { key: { namespace_name, key, }, max_body_bytes, } = point
            records
            .read(namespace_name, key, max_body_bytes, fund_body)
            .map(value => {
              value.map(row => { key, revision: row.revision, body: row.body, })
            })
          },
          fund_candidate,
          (bytes, nodes, depth) => {
            if fund_encoding(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
          @node_sqlite.PointChanged,
        ) {
        Ok(selected) => selected
        Err(issue) => {
          @node_journal.abort_write(
            node_effect_journal_error(
              match issue {
                @publication_host.RequestCancelled => "ClientRequestCancelled"
                @publication_host.CapacityExceeded
                | @publication_host.Encoding(@publication_host.CapacityExceeded) =>
                  "ClientEffectRunJournalCapacityUnavailable"
                _ => "ClientEffectRunJournalOriginalUnavailable"
              },
            ),
          )
          panic()
        }
      }
      candidate = node_values_pending_start(pending).map(selected => {
        (selected, admission_wire)
      })
      if candidate is None {
        @node_journal.abort_write(
          node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
        )
      }
      plan
    },
    assert_current,
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectRunJournalCommitUnknown",
  )
  candidate.unwrap()
}

///|
/// Commit the original waiting Run and indexes from the acknowledged physical
/// claim. The common plan guards the exact Run, and this loan also guards its
/// execution receipt, without copying the original Run out of SQLite again.
#export_name("clientCommitNodeEffectWaiting")
pub fn client_commit_node_effect_waiting(
  journal : @node_journal.Journal,
  claim : ClientNodeValuesPhysicalClaim,
  checkpoint_body : String,
  resume_binding : @checkpoint.ResumeBinding,
  at : String,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_checkpoint : (Int32, Int32, Int32) -> Bool,
  fund_encoding : (Int32, Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
  effect_authorization : String,
) -> (String, String, String, String) {
  let (key, body) = @publication_host.client_local_node_values_execution_owner_row(
    claim.receipt,
  )
  let mut receipt = None
  let outcome = journal.commit_run_write(
    _ => {
      let (checkpoint, approval) = match
        @publication_host.admit_client_effect_checkpoint_gate(
          checkpoint_body, effect_authorization, fund_checkpoint,
        ) {
        Ok(gate) => gate
        Err(issue) => {
          let code = match issue {
            @publication_host.Encoding(@publication_host.CapacityExceeded) =>
              "ClientEffectRunJournalCapacityUnavailable"
            _ => "InvalidCheckpoint"
          }
          @node_journal.abort_write(node_effect_journal_error(code))
          panic()
        }
      }
      let step = match
        claim.step.prepare_effect_waiting(
          checkpoint,
          resume_binding,
          at,
          effect_authorization=Some(approval),
          before_decode=Some(stage => {
            client_fund_node_run_journal_decode(stage, fund_run)
          }),
          before_encode=Some((bytes, nodes, depth, held) => {
            if fund_encoding(bytes, nodes, depth, held) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          }),
        ) {
        Ok(step) => step
        Err(issue) => {
          @node_journal.abort_write(
            node_effect_journal_error(
              match issue {
                @publication_host.Encoding(@publication_host.CapacityExceeded) =>
                  "ClientEffectRunJournalCapacityUnavailable"
                _ => "ClientEffectRunJournalOriginalUnavailable"
              },
            ),
          )
          panic()
        }
      }
      let plan = step.write_plan()
      let execution : @publication_host.ClientJournalPhysicalExactRow = {
        namespace_name: key.namespace_name,
        row: { key: key.key, revision: 0L, body, },
      }
      let (checkpoint_cid, checkpoint_id, state) = step.receipt()
      receipt = Some((checkpoint_cid, checkpoint_id, state.run_id, state.wire))
      { ..plan, guards: [plan.guards[0], execution], }
    },
    assert_current,
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectCheckpointCommitUnknown",
  )
  receipt.unwrap()
}

///|
fn require_node_effect_journal_commit(
  outcome : @publication_host.ClientJournalCommitObservation[
    @publication_host.ClientJournalOriginalDataStamp,
    @node_journal.HostError,
    @node_journal.HostError,
    @node_journal.HostError,
  ],
  unknown : String,
) -> Unit {
  match outcome {
    @publication_host.Committed(_) => ()
    @publication_host.Conflict(cause)
    | @publication_host.DefinitelyNotCommitted(cause)
    | @publication_host.Unavailable(cause)
    | @publication_host.OutcomeUnknown(_, Some(cause)) =>
      @node_journal.abort_write(cause)
    @publication_host.OutcomeUnknown(_, None) =>
      @node_journal.abort_write(node_effect_journal_error(unknown))
  }
}

///|
extern "js" fn node_effect_journal_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), { code })"
