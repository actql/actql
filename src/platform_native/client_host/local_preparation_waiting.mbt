///|
/// WireHeld promises durable recovery. Refuse before opening the Store or
/// entering the Write that seals the original Preparing attempt.
fn[E] with_durable_preparation_hold(
  durability : @host.ClientJournalDurability?,
  refuse : () -> E,
  save : () -> Result[Unit, E],
) -> Result[Unit, E] {
  guard durability is Some(Durable) else { return Err(refuse()) }
  save()
}

///|
/// Seal a pre-Run gate only over the saved Preparing attempt. Compilation
/// has supplied the PreparedInvocation, but it has issued no Run definition.
fn NativeLocalJournalCapture::hold_run_preparation(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalCompiledRunSelection,
  compiled : @host.ClientCompiledRun,
  retention : @publication.PublicationContract,
  authoring : @publication.RunEvidenceValue,
  issued_at : String,
  reviewer : @checkpoint.ReviewerAuthority,
  store : @publication_store.Store,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let original = selection.original
  let (principal, connection) = policy.subjects()
  let scope = @host.client_request_authority_scope_cid(selection.request)
  guard policy.https_write is None &&
    policy.current_local_account_in_original_read(
      self,
      Some(selection.request),
      true,
    )
    is Some(account) &&
    self.preflight_reviewer(principal, connection, RunPreparationReviewer) ==
    Some(reviewer) else {
    return Err(Journal(AuthorizationDenied))
  }
  let fund = (bytes, nodes, depth) => {
    self.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
    )
    is Ok(_)
  }
  let physical = bytes => self.fund_model_captured_input_store(bytes)
  self.with_original_journal_entries(
    (_, _) => Err(OriginalResourceScopePending),
    (host, queries, borrowed) => {
      let authority = match
        self.current_original_adoption_material(host, queries) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let current = () => {
        physical_equal(host, policy.host) &&
        authority.account.configuration_cid() == account.configuration_cid() &&
        self.original_submit_allowed(
          host, authority, principal, connection, scope,
        )
        is Ok(true) &&
        self.operation_account(host, authority, {
          principal,
          connection,
          resource: "source-free-values",
          operation: "write",
        })
        is Ok(@authorization.Delegate(matched)) &&
        policy.delegated_run_decision(
          matched,
          selection.namespace_id,
          selection.request,
        )
        is ReviewRun
      }
      let reads = queries.access()
      let journal = host.journal
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      if journal.check_transaction_context(reads=Some(reads)) is Err(issue) {
        return Err(Journal(issue))
      }
      if store.recover_model_evidence_before_journal_write(
          borrowed.rows,
          physical,
        )
        is Err(issue) {
        return Err(Journal(PublicationObservation(issue)))
      }
      journal
      .transaction_with_reads(
        () => {
          let read = (namespace_name, key, max_body_bytes) => {
            journal.read_bounded_journal_point(
              { key: { namespace_name, key, }, max_body_bytes, },
              Some(reads),
            )
          }
          let selected = match
            journal.retained_submission(original.reference, reads=Some(reads)) {
            Ok(Some(value)) if value.revision == original.revision &&
              value.restart_cid == original.restart_cid &&
              value.run_admission is None &&
              value.preparation_checkpoint_cid is None &&
              value.preparation_problem is None &&
              !value.cancelled_before_admission &&
              @host.client_submitted_intent_wire(value.intent) ==
              @host.client_submitted_intent_wire(original.intent) => value
            Err(issue) => return Err(issue)
            _ => return Err(CustodyLost)
          }
          match
            client_journal_read(
              host.database,
              "client_runs",
              @host.client_request_scope_cid(selection.request),
              reads=Some(reads),
            ) {
            Ok(None) => ()
            Err(issue) => return Err(issue)
            _ => return Err(CustodyLost)
          }
          let attempt_id = match
            @host.read_client_submission_preparing_attempt(
              selection.namespace_id,
              selected.reference.original,
              selected.intent,
              read,
              NativeClientRunJournalIssue::CustodyLost,
            ) {
            Ok(Some(id)) => id
            Err(issue) => return Err(issue)
            _ => return Err(CustodyLost)
          }
          let context : @host.ClientPreparationContext = {
            namespace_id: selection.namespace_id,
            request: selection.request,
            reference: selected.reference.original,
            intent: selected.intent,
            attempt_id,
            principal,
            connection,
            account,
            reviewer,
          }
          guard context.prepare(
              compiled,
              retention,
              authoring,
              issued_at,
              @publication.EvidenceLeaf.limit(),
              fund,
            )
            is Some(material) &&
            context.waiting(material, selected.revision) is Some(checkpoint) &&
            checkpoint.mutation(fund) is Some(locator) &&
            checkpoint.pending_entry() is Ok(pending) &&
            checkpoint.held_submission(
              context.reference,
              context.intent,
              selected.restart_cid,
              submitted_encode_construction(
                host.database,
                queries.operation_access(),
              ),
            )
            is Ok(submission) else {
            return Err(CapacityExceeded)
          }
          let key = match self.read_saved_model_evidence_key(host, reads) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          if store.stage_invocation_waiting_holdings_in_journal_write(
              borrowed.rows,
              checkpoint.artifact,
              material.review,
              material.continuation,
              self.crypto,
              key,
              physical,
              previous=None,
            )
            is Err(issue) {
            return Err(PublicationObservation(issue))
          }
          if queries.stage_journal_write_plan({
              guards: [],
              mutations: [submission, locator, pending],
              exact_replacement: None,
            })
            is Err(issue) {
            return Err(native_model_waiting_stage_issue(issue))
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          Ok(())
        },
        reads=Some(reads),
      )
      .map_err(issue => Journal(issue))
    },
  )
}
