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
type LocalCommittedResultResolver = (
  @publication_store.Store,
  String,
  String,
  String,
  String,
  Int32,
  Int32,
  Int32,
) -> Result[
  @publication_store.NativeCommittedResult?,
  @publication_store.NativePublicationStoreIssue,
]

///|
// The three closed policy/delivery callers already checked this capture's
// actual Read and independent permissions. Trusted Store correspondence does
// not create a second admission frame. Retain only positive immutable facts;
// absence must remain observable after a real publication in this command.
fn local_committed_result_observation(
  store : @publication_store.Store,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  capture~ : NativeLocalJournalCapture? = None,
  resolve : LocalCommittedResultResolver,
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
              Err(issue) => {
                let primary : NativeClientRunJournalIssue = PublicationObservation(
                  issue,
                )
                if owner.read_operation_issue is None {
                  owner.read_operation_issue = Some(Journal(primary))
                }
                owner.clear_read_operation_facts()
                return Err(primary)
              }
              Ok(_) => return Ok(Some(observed.result))
            }
          }
        }
      }
    }
  }
  // Count an actual Store resolution, never a retained observation hit.
  if !canonical {
    native_timing_count(43)
  }
  let result = resolve(
    store, namespace_id, authority_scope_cid, run_definition_cid, result_name, 65536,
    8192, 64,
  )
  match result {
    Err(issue) => {
      let primary : NativeClientRunJournalIssue = PublicationObservation(issue)
      if capture is Some(owner) && owner.read_operation.is_entered() {
        if owner.read_operation_issue is None {
          owner.read_operation_issue = Some(Journal(primary))
        }
        owner.clear_read_operation_facts()
      }
      Err(primary)
    }
    Ok(value) => {
      if capture is Some(owner) && owner.read_operation.is_entered() {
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
      }
      Ok(value)
    }
  }
}

///|
fn borrowed_local_committed_result_resolver(
  read : @sqlite.NativeStoreRead,
) -> LocalCommittedResultResolver {
  (
    store,
    namespace_id,
    authority_scope_cid,
    definition_cid,
    name,
    bytes,
    nodes,
    depth,
  ) => {
    store.resolve_committed_result_with_read(
      namespace_id, authority_scope_cid, definition_cid, name, bytes, nodes, depth,
      read,
    )
  }
}
