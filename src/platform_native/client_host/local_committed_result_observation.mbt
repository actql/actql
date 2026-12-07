///|
type NativeCommittedResultLookup = Result[
  @publication_store.NativeCommittedResult?,
  @publication_store.NativePublicationStoreIssue,
]

///|
// Pure committed publication DATA, selected only after the actual Store call
// and original return succeeded. It owns no reader, FD, grant or cleanup ACK.
// The existing command capture drops these references on failure and at end.
priv struct NativeLocalCommittedResultObservation {
  store : @publication_store.Store
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
  result_name : String
  result : @publication_store.NativeCommittedResult
}

///|
// The three closed policy/delivery callers already checked this capture's
// actual Read and independent permissions. Trusted Store correspondence does
// not create a second admission frame. Retain only positive immutable facts;
// absence must remain observable after a real publication in this command.
fn read_or_reuse_committed_result(
  store : @publication_store.Store,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  capture~ : NativeLocalJournalCapture? = None,
  observe : () -> NativeCommittedResultLookup,
) -> Result[
  @publication_store.NativeCommittedResult?,
  NativeClientRunJournalIssue,
] {
  let canonical = store.uses_combined_publication()
  if capture is Some(owner) {
    if owner.closing ||
      owner.read_operation_issue is Some(_) ||
      owner.read_operation.is_invalidated() {
      return Err(CustodyLost)
    }
    if owner.read_operation.is_entered() {
      guard owner.opening is JournalAcquired(host) &&
        owner.read_operation.may_reuse() &&
        host.journal.operation_active else {
        owner.read_operation_issue = Some(OriginalResourceScopePending)
        owner.clear_read_operation_facts()
        return Err(CustodyLost)
      }
      if !canonical {
        for observed in owner.read_committed_results {
          if physical_equal(observed.store, store) &&
            observed.namespace_id == namespace_id &&
            observed.authority_scope_cid == authority_scope_cid &&
            observed.run_definition_cid == run_definition_cid &&
            observed.result_name == result_name {
            // Association metadata is insufficient. A closed/retiring Store or
            // an unacknowledged original return cannot expose a retained value.
            match store.retained_data_current() {
              Err(issue) =>
                return owner.invalidate_committed_result_observation(issue)
              Ok(_) => return Ok(Some(observed.result))
            }
          }
        }
      }
    }
  }
  if !canonical {
    native_timing_count(43)
  }
  let result = observe()
  guard capture is Some(owner) && owner.read_operation.is_entered() else {
    return result.map_err(issue => PublicationObservation(issue))
  }
  match result {
    Err(issue) => owner.invalidate_committed_result_observation(issue)
    Ok(value) => {
      if !owner.read_operation.may_reuse() ||
        owner.read_operation_issue is Some(_) {
        return Err(CustodyLost)
      }
      if !canonical && value is Some(result) {
        owner.read_committed_results.push({
          store,
          namespace_id,
          authority_scope_cid,
          run_definition_cid,
          result_name,
          result,
        })
      }
      Ok(value)
    }
  }
}

///|
fn[T] NativeLocalJournalCapture::invalidate_committed_result_observation(
  self : Self,
  issue : @publication_store.NativePublicationStoreIssue,
) -> Result[T, NativeClientRunJournalIssue] {
  let primary : NativeClientRunJournalIssue = PublicationObservation(issue)
  if self.read_operation_issue is None {
    self.read_operation_issue = Some(Journal(primary))
  }
  self.clear_read_operation_facts()
  Err(primary)
}

///|
// A cache miss is resolved using the Read already opened by the caller.
fn observe_committed_result_in_read(
  read : @publication_store.NativePublicationRead,
  namespace_id : String,
  scope : String,
  definition : String,
  name : String,
) -> NativeCommittedResultLookup {
  read.resolve_committed_result(
    namespace_id, scope, definition, name, 65536, 8192, 64,
  )
}

///|
fn observe_installed_committed_result(
  store : @publication_store.Store,
  record : NativeClientRunRecord,
  request : @result_access.NativeResultAccessRequest,
  scope : String,
  capture : NativeLocalJournalCapture?,
  committed : @publication_store.NativeCommittedResult?,
  with_read : (
    (@publication_store.NativePublicationRead) -> NativeCommittedResultLookup,
  ) -> NativeCommittedResultLookup,
) -> Result[
  @publication_store.NativeCommittedResult,
  NativeClientRunJournalIssue,
] {
  guard request.run_definition_cid ==
    @publication.publication_contract_identity(record.definition) else {
    return Err(ForeignRun)
  }
  let binding = match
    run_observation_store_binding(store, request.namespace_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard record.publication_binding == Some(binding) else {
    return Err(ForeignRun)
  }
  if committed is Some(exact) {
    return Ok(exact)
  }
  read_or_reuse_committed_result(
    store,
    request.namespace_id,
    scope,
    request.run_definition_cid,
    request.result_name,
    capture~,
    () => {
      with_read(read => {
        observe_committed_result_in_read(
          read,
          request.namespace_id,
          scope,
          request.run_definition_cid,
          request.result_name,
        )
      })
    },
  ).bind(value => {
    match value {
      Some(exact) => Ok(exact)
      None =>
        Err(
          PublicationObservation(@publication_store.DeliveryAttemptUnresolved),
        )
    }
  })
}

///|
// Admission facts are observations. Match every reference to the committed
// projection before selecting its Policy CID.
fn committed_result_matches_facts(
  resolved : @publication_store.NativeCommittedResult,
  facts : @result_access.NativeResultReadFacts,
) -> Bool {
  facts.public_index_entry_cid ==
  @publication.publication_contract_identity(resolved.public_index_entry) &&
  facts.result_manifest_cid ==
  @publication.publication_contract_identity(resolved.result_manifest) &&
  facts.result_artifact_cid == resolved.read.result_artifact_cid &&
  facts.result_definition_cid == resolved.read.result_definition_cid &&
  facts.material_generation_cid == resolved.read.material_generation_cid
}
