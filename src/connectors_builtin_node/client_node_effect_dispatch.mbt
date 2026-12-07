///|
pub(all) enum ClientNodeEffectDispatch {
  DispatchAcknowledged(@effect.EffectLedgerEntry)
  DispatchRetained(@effect.EffectLedgerEntry)
}

///|
/// Claim an Effect row in the installed Run's Journal. A recovered COMMIT
/// proves the durable original but supplies no fresh send authority.
#export_name("clientCommitNodeEffectDispatch")
pub fn client_commit_node_effect_dispatch(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[ClientNodeEffectDispatch, ClientNodeEffectResolutionIssue] {
  let mut proposal = None
  let outcome = journal.commit_run_write(
    rows => {
      let loan = rows.record_reader()
      let result = read_node_effect_resume_original(loan, input, access).bind(original => {
        original
        .admit_resume(
          input.intent_id,
          input.claim,
          input.resume_binding,
          clock(),
        )
        .map_err(issue => ResumeAdmission(issue))
        .bind(_ => {
          let records = client_bind_node_publication_read(
            loan,
            access.fund_body,
            None,
          )
          original
          .prepare_dispatch_write(
            locator,
            key,
            basis,
            (namespace_name, key, bound) => {
              records.point(namespace_name, key, bound)
            },
            (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          )
          .map_err(issue => Dispatch(issue))
        })
      })
      proposal = Some(result)
      match result {
        Ok(@publication_host.AppendEffectDispatch(plan, _)) => Some(plan)
        Ok(@publication_host.RetainEffectDispatch(_)) => None
        Err(_) => {
          @node_journal.abort_write(
            node_effect_journal_error("EffectDispatchOriginalUnavailable"),
          )
          None
        }
      }
    },
    () => access.assert_current(),
  )
  if proposal is Some(Err(issue)) {
    return Err(issue)
  }
  let unknown = "EffectDispatchCommitUnknown"
  if outcome is @publication_host.Committed(None) {
    return Err(Commit(node_effect_journal_error(unknown)))
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, unknown)
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(_ => {
    match proposal {
      Some(Ok(@publication_host.AppendEffectDispatch(_, entry))) =>
        Ok(DispatchAcknowledged(entry))
      Some(Ok(@publication_host.RetainEffectDispatch(entry))) =>
        Ok(DispatchRetained(entry))
      _ => Err(Changed)
    }
  })
}
