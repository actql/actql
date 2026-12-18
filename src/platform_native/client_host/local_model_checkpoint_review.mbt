///|
/// Lend the original Model Checkpoint and its matched Run/Submission to a
/// read-only consumer. The caller uses this Read for the fixed input too
/// and returns it before applying any answer or claim plan. Borrow the
/// existing Content key before entering the Store Read within this callback.
fn[T] NativeLocalJournalCapture::with_model_checkpoint_original_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  store : @publication_store.Store,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
  fund_task_read : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  consume : (
    @host.ClientCheckpointReviewOriginal,
    NativeLocalJournalReadQueries,
    () -> Bool,
    () -> Result[Bytes, NativeClientRunJournalIssue],
  ) -> Result[T, NativeClientRunJournalIssue],
  missing_review~ : T? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  guard selected.checkpoint_kind() == @checkpoint.ModelInvocation else {
    return Err(Journal(ForeignRun))
  }
  self.with_original_journal_queries((host, queries) => {
    let material = match
      self.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let request = selected.request()
    let scope = @host.client_request_authority_scope_cid(request)
    let scope_failure : Ref[NativeLocalAdoptionIssue?] = Ref(None)
    let current = () => {
      match
        self.original_run_operation_allowed(
          host, material, principal, connection, scope, "read",
        ) {
        Ok(value) => value
        Err(issue) => {
          if scope_failure.val is None {
            scope_failure.val = Some(issue)
          }
          false
        }
      }
    }
    let access = queries.access()
    let reads = Some(access)
    match host.journal.check_transaction_context(reads~) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    let outcome = queries.with_original_journal_snapshot(access, () => {
      let read_original = fn() -> Result[T, NativeClientRunJournalIssue] {
        if !current() {
          return Err(AuthorizationDenied)
        }
        let binding = match
          prepare_saved_model_store_binding(
            store,
            namespace_id,
            access,
            queries.original.read,
          ) {
          Ok((value, _)) => value
          Err(issue) => return Err(issue)
        }
        let read = (table, key) => {
          client_journal_read(host.database, table, key, reads~)
        }
        let key = @host.client_checkpoint_locator_key(
          scope,
          selected.checkpoint_id(),
        )
        let locator = match read("client_checkpoint_id_index", key) {
          Ok(Some(value)) => value
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        let result = @host.read_client_checkpoint_review_original(
          namespace_id,
          scope,
          binding,
          locator,
          read,
          row => read_native_model_checkpoint_run(host.database, row, reads),
          NativeClientRunJournalIssue::CustodyLost,
          fund,
          fund_task_read,
          before_submission=submitted_decode_construction(host.database, reads),
        ).bind(original => {
          guard original is Some(original) else {
            return match missing_review {
              Some(value) => Ok(value)
              None => Err(CustodyLost)
            }
          }
          let (actual_request, checkpoint) = match original {
            @host.ModelReview(waiting) => {
              guard waiting.submission.record.reference.wire ==
                selected.reference().wire else {
                return Err(CustodyLost)
              }
              match
                host.journal.verify_submission_locked(
                  host.epoch,
                  selected.reference(),
                  scope,
                  true,
                  reads~,
                ) {
                Ok(_) => ()
                Err(issue) => return Err(issue)
              }
              (waiting.run.request, waiting.checkpoint)
            }
            @host.ClosedModelReview(closed) => {
              match
                host.journal.run_reference_original_locked(
                  host.epoch,
                  selected.reference(),
                  scope,
                  reads~,
                ) {
                Ok(Some((_, admitted_request, definition))) => {
                  guard @host.client_request_identity_relation(
                      request, admitted_request,
                    ) ==
                    @host.SameRequest &&
                    @publication.publication_contract_identity(definition) ==
                    selected.run_definition_cid() else {
                    return Err(CustodyLost)
                  }
                }
                Ok(None) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
              (closed.request, closed.checkpoint)
            }
            _ => return Err(CustodyLost)
          }
          guard @host.client_request_identity_relation(request, actual_request) ==
            @host.SameRequest &&
            checkpoint.artifact.checkpoint_cid == selected.checkpoint_cid() &&
            checkpoint.artifact.checkpoint.run_definition_cid() ==
            Some(selected.run_definition_cid()) else {
            return Err(CustodyLost)
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          let read_key : () -> Result[Bytes, NativeClientRunJournalIssue] = () => {
            if !current() {
              return Err(AuthorizationDenied)
            }
            self.read_saved_model_evidence_key(host, access)
          }
          consume(original, queries, current, read_key)
        })
        if !current() {
          return Err(AuthorizationDenied)
        }
        result
      }
      read_original().map_err(issue => Journal(issue))
    })
    match scope_failure.val {
      Some(issue) => Err(issue)
      None => outcome
    }
  })
}

///|
fn read_native_model_checkpoint_run(
  database : @sqlite.Database,
  row : @host.ClientJournalPhysicalRow,
  reads : NativeClientJournalReadAccess?,
) -> Result[
  (@host.ClientRunJournalEncoding, String?, String?, Bool),
  NativeClientRunJournalIssue,
] {
  match
    @host.decode_native_client_run_journal_row_with_checkpoint_companion(
      row.body,
      None,
      before_construction=run_decode_construction(database, reads),
    ) {
    Ok((run, policy, observation, compact, None)) =>
      Ok((run, policy, observation, compact))
    _ => Err(CustodyLost)
  }
}
