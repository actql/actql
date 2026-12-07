///|
/// Borrow the submitted Effect's current AQLB Write. The same installed
/// Run owner seals the candidates, then the Journal reports the original
/// commit or verifies its complete successors on an uncertain reply.
#export_name("clientCommitNodeEffectFirstWrite")
pub fn client_commit_node_effect_first_write(
  journal : @node_journal.Journal,
  owner : @client_local_host.ClientInstalledManagedRun,
  materials : @publication_host.ClientEffectJournalMaterials,
  select_submission : (@node_journal.WriteRows) -> @publication_host.ClientLocalNodeValuesSubmission,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  retention : @publication.PublicationContract,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  started_at : Double,
  request_observed_at : String,
  max_records : Int32,
  fund_body : (Int64) -> Bool,
  fund_candidate : (Int64, Int64) -> Bool,
  fund_encoding : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> ClientNodePendingStart {
  let mut candidate = None
  let outcome = journal.commit_first_run(
    rows => {
      let submitted = select_submission(rows)
      let records = rows.record_reader()
      let (pending, plan) = match
        @client_local_host.prepare_installed_node_effect_first_write(
          owner,
          materials,
          submitted,
          policy,
          retention,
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
            node_effect_first_write_error(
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
      candidate = node_values_pending_start(pending)
      if candidate is None {
        @node_journal.abort_write(
          node_effect_first_write_error(
            "ClientEffectRunJournalOriginalUnavailable",
          ),
        )
      }
      plan
    },
    assert_current,
  )
  match (outcome, candidate) {
    (@publication_host.Committed(_), Some(accepted)) => accepted
    (
      @publication_host.Conflict(cause)
      | @publication_host.DefinitelyNotCommitted(cause)
      | @publication_host.Unavailable(cause)
      | @publication_host.OutcomeUnknown(_, Some(cause)),
      _,
    ) => {
      @node_journal.abort_write(cause)
      panic()
    }
    _ => {
      @node_journal.abort_write(
        node_effect_first_write_error("ClientEffectRunJournalCommitUnknown"),
      )
      panic()
    }
  }
}

///|
extern "js" fn node_effect_first_write_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), { code })"
