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
  stamp : @publication_store.NativeCommittedResultFact?
}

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
) -> Result[
  @publication_store.NativeCommittedResult?,
  NativeClientRunJournalIssue,
] {
  let stamped = store.uses_stamped_publication_reads()
  let mut prior = None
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
      for observed in owner.read_committed_results {
        if physical_equal(observed.store, store) &&
          observed.namespace_id == namespace_id &&
          observed.authority_scope_cid == authority_scope_cid &&
          observed.run_definition_cid == run_definition_cid &&
          observed.result_name == result_name {
          if stamped {
            prior = observed.stamp
            break
          }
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
  let result = if stamped {
    store.resolve_stamped_committed_result(
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      result_name,
      65536,
      8192,
      64,
      prior~,
    )
  } else {
    // Count an actual Store resolution, never a retained observation hit.
    native_timing_count(43)
    store
    .resolve_committed_result(
      namespace_id, authority_scope_cid, run_definition_cid, result_name, 65536,
      8192, 64,
    )
    .map(value => (value, None))
  }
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
    Ok((None, _)) if !stamped => Ok(None)
    Ok((value, stamp)) => {
      if capture is Some(owner) && owner.read_operation.is_entered() {
        if !owner.read_operation.may_reuse() ||
          owner.read_operation_issue is Some(_) {
          return Err(CustodyLost)
        }
        if stamped {
          // The Store mark may retire all facts for this physical connection.
          // Release each stale alias without allocating a replacement array.
          let facts = owner.read_committed_results
          for index = facts.length() - 1; index >= 0; index = index - 1 {
            let observed = facts[index]
            if physical_equal(observed.store, store) &&
              !(observed.stamp is Some(fact) &&
              fact.retained_generation_current()) {
              facts.remove(index) |> ignore
            }
          }
          if stamp is None ||
            (
              stamp is Some(current) &&
              prior is Some(held) &&
              physical_equal(current, held)
            ) {
            return Ok(value)
          }
        }
        if value is Some(result) {
          owner.read_committed_results.push({
            store,
            namespace_id,
            authority_scope_cid,
            run_definition_cid,
            result_name,
            result,
            stamp,
          })
        }
      }
      Ok(value)
    }
  }
}
