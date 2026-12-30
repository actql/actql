///|
pub(all) enum NativeLocalCancellationPublicationIssue {
  Installation(NativeClientRunJournalIssue)
  Binding(NativeLocalAdoptionIssue)
}

///|
/// Select cancellation for the original Run on its already opened Store.
pub fn NativeLocalJournalCapture::bind_original_cancellation_publication(
  self : Self,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  store : @publication_store.Store,
  namespace_id : String,
  max_wire_bytes : Int32,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeLocalCancellationPublicationIssue] {
  install_native_client_cancellation_publication(
    store, namespace_id, max_wire_bytes, 8192, 64,
  )
  .map_err(issue => NativeLocalCancellationPublicationIssue::Installation(issue))
  .bind(publication => {
    self
    .bind_installed_publication_in_original_read(
      principal,
      connection,
      request,
      publication,
      https_write~,
    )
    .map_err(issue => NativeLocalCancellationPublicationIssue::Binding(issue))
  })
}

///|
/// Bind only the original admitted Run under the same captured Submit Account
/// and actual Journal transaction, before first start. No Store/read grant is
/// issued and a different retained binding is not replaced.
pub fn NativeLocalJournalCapture::bind_installed_publication_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  publication : NativeClientCancellationPublication,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    let authority = match
      self.original_publication_submit_authority(
        host, principal, connection, request, https_write,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    host.journal
    .bind_installed_publication_with_operations(
      request,
      publication,
      () => authority.current_for(host.journal, request),
      operations,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// Retain an actual Store observation from this same original publisher. The
/// existing independent RunRead Account, reference/request join, CAS and
/// terminal current checks remain with their existing Owners.
pub fn NativeLocalJournalCapture::retain_observed_run_state_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  observed : NativeLocalObservedRunState,
  now : Double,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  self.retain_run_state_on_capture(
    principal,
    connection,
    reference,
    request,
    observed,
    now,
    None,
  )
}

///|
fn NativeLocalJournalCapture::retain_run_state_on_capture(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  observed : NativeLocalObservedRunState,
  now : Double,
  settlement : NativeLocalEffectObservationSettlement?,
) -> Result[NativeClientSavedRunState, NativeLocalAdoptionIssue] {
  guard observed.publisher.authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    observed.publisher.operation is Some(operation) &&
    physical_equal(operation.receiver.capture, self) else {
    return Err(Journal(ForeignRun))
  }
  self.with_current_adoption_material_in_original_read((
    host,
    _material,
    operations,
  ) => {
    host
    .retain_submitted_run_state_with_operations(
      self.crypto,
      principal,
      connection,
      reference,
      request,
      observed,
      now,
      operations~,
      capture=Some(self),
      settlement~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
priv struct NativePublishedModelStop {
  reference : NativeClientSubmissionReference
  observed : NativeLocalObservedRunState
  after_store_return : Bool
  source_checkpoint : String?
}

///|
/// Record the physical stop after Work returns. Content has already retired
/// its ordinary Store route, so its Journal loan follows Store return.
fn NativeLocalStoreOperation::finish_model_values_stop_after_return(
  self : Self,
  observe : ((NativeStoppedRun) -> Unit)?,
  after_store_return~ : Bool,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.receiver.model_values_stop is Some(stop) &&
    stop.after_store_return == after_store_return else {
    return Ok(())
  }
  let capture = self.receiver.capture
  let retain = () => {
    capture
    .retain_published_run_stop_in_original_read(stop.reference, stop.observed, [])
    .bind(stopped => {
      self.receiver.model_values_stop = None
      if observe is Some(present) {
        present(stopped)
      }
      guard !after_store_return && stop.source_checkpoint is Some(checkpoint) else {
        return Ok(())
      }
      // A refused reclamation keeps the saved stop and the original durable
      // holdings available to the existing maintenance Read.
      capture
      .with_original_read(_ => {
        capture.retire_published_model_sources_in_original_read(
          stop.reference,
          stop.observed,
          checkpoint,
        )
      })
      .bind(result => result)
    })
  }
  let retained = if after_store_return {
    self.return_business_journal_route().bind(_ => retain())
  } else {
    self.with_returned_business_stop_read(retain)
  }
  match retained {
    Err(Journal(AuthorizationDenied)) => {
      self.receiver.model_values_stop = None
      Ok(())
    }
    Ok(_) | Err(_) => retained
  }
}

///|
/// Return the idle route of the acknowledged business Store. The already open Journal
/// remains with its Host and admits a fresh Read without reviving the Store.
fn NativeLocalStoreOperation::return_business_journal_route(
  self : Self,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let receiver = self.receiver
  let capture = receiver.capture
  guard receiver.closing &&
    receiver.return_acknowledged &&
    !capture.read_operation.is_entered() &&
    capture.opening is JournalAcquired(host) &&
    receiver.original is Some(original) &&
    capture.original_resources is Some(current) &&
    physical_equal(original, current) &&
    !original.interrupted &&
    original.active_phase is None &&
    original.store_operation is None &&
    receiver.domain is StoreBusinessDomain(execution) &&
    original.host.confirm_domain_retained_execution_returned(execution) is Ok(_) &&
    self.bridge is Some(bridge) else {
    return Err(OriginalResourceScopePending)
  }
  match original.combined_store_operation {
    None if !host.database.matches_original_store_operation(bridge) => Ok(())
    Some(bound) if physical_equal(bound, self) &&
      host.database.matches_original_store_operation(bridge) => {
      match self.pending_scope() {
        Ok(false) => ()
        Ok(true) => return Err(OriginalResourceScopePending)
        Err(issue) => return Err(journal_store_operation_issue(issue))
      }
      host.database
      .return_borrowed_store_operation(bridge)
      .map_err(issue => NativeLocalAdoptionIssue::Physical(issue))
      .map(_ => {
        original.combined_store_operation = None
        capture.notify_original_read_return()
      })
    }
    _ => Err(OriginalResourceScopePending)
  }
}

///|
/// Both publications have returned their Work. Lend the original Journal to
/// save the stop without replacing the already committed Result.
fn NativeLocalJournalCapture::retain_published_run_stop_in_original_read(
  self : Self,
  reference : NativeClientSubmissionReference,
  observed : NativeLocalObservedRunState,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeStoppedRun, NativeLocalAdoptionIssue] {
  self
  .with_original_read(_ => {
    self.with_current_adoption_material_in_original_read((
      host,
      material,
      operations,
    ) => {
      guard physical_equal(host, observed.host) else {
        return Err(Journal(ForeignRun))
      }
      let journal = host.journal
      let current = () => {
        observed.publication_current_after_return(host, material)
      }
      journal
      .retain_published_run_stop(
        reference, observed, current, operations, returned_source_credentials,
      )
      .map_err(issue => Journal(issue))
    })
  })
  .bind(value => value)
}

///|
fn NativeLocalObservedRunState::publication_current_after_return(
  self : Self,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
) -> Bool {
  let publisher = { ..self.publisher.authority, material: Some(material), }
  let read = { ..self.read_authority, material: Some(material), }
  publisher.current_for(host.journal, self.request) &&
  (
    read.purpose is WriteConfiguredHttps(_, _, _) ||
    read.current_for(host.journal, self.request)
  )
}
