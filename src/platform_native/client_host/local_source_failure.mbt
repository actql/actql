///|
/// Retain the original Run's unpublished failure after Source acquisition and
/// its managed loan have both stopped. The caller has returned the Business
/// scope to this Read and still holds the original publication Store.
fn NativeLocalJournalCapture::retain_original_source_failure_in_original_read(
  self : Self,
  start : NativeClientWorkFirstStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  observed_at : String,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  guard publisher.authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    @host.client_request_identity_relation(start.request, publisher.request)
    is @host.SameRequest &&
    @publication.publication_contract_identity(publisher.definition) ==
    start.definition_cid else {
    return Err(Journal(ForeignRun))
  }
  let max_wire = 65536
  let max_nodes = 8192
  let max_depth = 64
  self
  .prepare_unpublished_terminal_state_construction(
    max_wire, max_nodes, max_depth,
  )
  .bind(_ => {
    self.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => {
      let journal = host.journal
      guard physical_equal(journal, start.journal) else {
        return Err(Journal(ForeignRun))
      }
      let reads = Some(operations.reads)
      journal
      .transaction_with_reads(
        () => {
          journal.invalidate_operation_record()
          let current = () => {
            publisher.current_in_owned_transaction() &&
            self.operation_account(host, material, {
              principal: publisher.authority.principal,
              connection: publisher.authority.connection,
              resource: "run",
              operation: "submit",
            })
            is Ok(@authorization.Allow(_))
          }
          if !current() {
            return Err(AuthorizationDenied)
          }
          let (original, run) = match
            journal.saved_run_state_locked(reference, start.request, reads~) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard run.revision == start.observed_revision &&
            run.physical_start_claimed &&
            run.dispatch_reserved &&
            !run.cancellation_requested() &&
            run.checkpoint is None &&
            run.publication_binding == Some(publisher.store_binding) &&
            @publication.publication_contract_identity(run.definition) ==
            start.definition_cid &&
            original.run_state_original is None &&
            original.run_state_observation == Some((0L, None)) else {
            return Err(CustodyLost)
          }
          let publication = match
            install_native_client_cancellation_publication(
              publisher.store,
              publisher.namespace_id,
              max_wire,
              max_nodes,
              max_depth,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          guard publication.binding == run.publication_binding else {
            return Err(CustodyLost)
          }
          match (publication.observe)(run, operations) {
            Ok(false) => ()
            Ok(true) => return Err(CustodyLost)
            Err(issue) => return Err(issue)
          }
          guard @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
            @publication.issue_effect_free_unpublished_run_state_wire(
              run_id,
              observed_at,
              @host.client_compiled_run_result_names(compiled),
              run.dispatch_reserved,
              false,
              max_wire,
              max_nodes,
              max_depth,
              observed_terminal_outcome=Some(Failed),
            )
            is Ok(wire) else {
            return Err(CustodyLost)
          }
          journal
          .retain_run_state_locked(
            original,
            run,
            wire,
            None,
            current,
            operations~,
          )
          .bind(saved => {
            if current() {
              Ok(saved)
            } else {
              Err(AuthorizationDenied)
            }
          })
        },
        reads~,
      )
      .map_err(issue => Journal(issue))
    })
  })
}
