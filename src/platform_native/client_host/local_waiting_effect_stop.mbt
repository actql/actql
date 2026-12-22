///|
/// The request and its transient Work have returned. Save the producer's
/// stop against the same committed checkpoint without advancing its locator.
fn NativeLocalJournalCapture::retain_waiting_effect_stop_after_return(
  self : Self,
  reference : NativeClientSubmissionReference,
  start : NativeClientWorkFirstStart,
  waiting : NativeClientRunRecord,
  policy : NativeLocalRunPolicyBinding,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self
  .with_original_read(_ => {
    self
    .prepare_unpublished_terminal_state_construction(65536, 8192, 64)
    .bind(_ => {
      self.with_current_adoption_material_in_original_read((
        host,
        material,
        operations,
      ) => {
        let (principal, connection) = policy.subjects()
        let authority = match policy.configured_https_write() {
          Some((_, write)) => {
            let authority = write.authority
            // The previous Account memo ended with its Read. Keep the original
            // authenticated principal and reobserve its Account in current_for.
            guard authority.capture is Some(owner) &&
              physical_equal(owner, self) &&
              physical_equal(authority.host, host) &&
              authority.principal == principal &&
              authority.connection == connection else {
              return Err(Journal(AuthorizationDenied))
            }
            authority
          }
          None =>
            match
              self.original_publication_submit_authority(
                host,
                principal,
                connection,
                start.request,
                None,
              ) {
              Ok(value) => { ..value, material: Some(material), }
              Err(issue) => return Err(Journal(issue))
            }
        }
        host.journal
        .retain_waiting_effect_stop(
          reference,
          start,
          waiting,
          () => authority.current_for(host.journal, start.request),
          operations,
        )
        .map_err(issue => Journal(issue))
      })
    })
  })
  .bind(value => value)
}

///|
fn NativeClientRunJournal::retain_waiting_effect_stop(
  self : Self,
  reference : NativeClientSubmissionReference,
  start : NativeClientWorkFirstStart,
  waiting : NativeClientRunRecord,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard physical_equal(self, start.journal) &&
    waiting.checkpoint is Some(expected) &&
    expected.artifact.checkpoint.kind == @checkpoint.EffectSet &&
    expected.state.status == @publication.WaitingCheckpoint &&
    expected.resolution_cid is None &&
    waiting.publication_binding is Some(binding) else {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      self.invalidate_operation_record()
      let (submitted, run) = match
        self.saved_run_state_locked(reference, start.request, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.publication_contract_identity(run.definition) ==
        start.definition_cid &&
        run.publication_binding == Some(binding) &&
        run.dispatch_reserved &&
        run.physical_start_claimed &&
        run.revision >= waiting.revision else {
        return Err(CustodyLost)
      }
      if run.revision > waiting.revision {
        // An intervening Write supersedes this exact waiting observation.
        return Ok(())
      }
      guard !run.cancellation_requested() &&
        run.checkpoint is Some(checkpoint) &&
        checkpoint.artifact.checkpoint_cid == expected.artifact.checkpoint_cid &&
        checkpoint.state.wire == expected.state.wire &&
        checkpoint.resolution_cid is None &&
        checkpoint.resume_intent is None &&
        run.work_control(true) is Some(control) else {
        return Err(CustodyLost)
      }
      if submitted.restored_state_original
        is Some({ control: Some((revision, true)), .. }) &&
        revision == run.revision {
        return Ok(())
      }
      guard submitted.run_state_original is None &&
        @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64())
        is Some(at) &&
        @publication.issue_effect_free_unpublished_run_state_wire(
          checkpoint.state.run_id,
          at,
          checkpoint.declared_results,
          true,
          false,
          65536,
          8192,
          64,
        )
        is Ok(wire) else {
        return Err(CustodyLost)
      }
      self
      .retain_run_state_locked(
        submitted,
        run,
        wire,
        None,
        current,
        operations~,
        control=Some(control),
        advance_stop_revision=false,
      )
      .map(_ => ())
    },
    reads~,
  )
}
