///|
/// The storage owner carries only admitted published occurrences across the Read.
/// No user Result read, delivery grant, or physical payload is opened here.
struct NodeExpiredPublishedResults {
  journal : @node_journal.Journal
  sampled_at : String
  originals : Array[@publication_host.ClientCommittedResultRead]
}

///|
#export_name("clientSelectNodeExpiredPublishedResults")
pub fn client_select_node_expired_published_results(
  journal : @node_journal.Journal,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy?,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  observe_authority : () -> String,
  physical : FixedArray[Double],
  at : String,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_task : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  current : () -> Unit,
) -> Result[NodeExpiredPublishedResults, @node_journal.HostError] {
  guard policy is Some(policy) else {
    return Err(
      node_publication_coded_error(
        "ClientNodeValuesStoredPublicationUnavailable",
      ),
    )
  }
  let observed_authority = observe_authority()
  let pending = node_publication_coded_error("PublicationStoreCleanupPending")
  guard policy.matches_configured_run_scope(authority_scope_cid) else {
    return Err(pending)
  }
  let limits = node_committed_result_limits()
  let head_namespace = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  guard @publication.publication_index_scope_storage_key(
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    is Ok(head_key) else {
    return Err(pending)
  }
  fn candidates(
    originals : Array[@publication_host.ClientCommittedResultRead],
  ) -> NodeExpiredPublishedResults {
    { journal, sampled_at: at, originals, }
  }
  journal
  .read_snapshot(rows => {
    current()
    let read = client_bind_node_publication_read(
      rows.record_reader(),
      fund_body,
      None,
    )
    let original = match
      read.point(head_namespace, head_key, limits.wire_bytes.to_int64()) {
      Ok(None) => return Ok(candidates([]))
      Ok(Some(value)) if value.revision == 0L => value
      Ok(Some(_)) => return Err(pending)
      Err(cause) => return Err(node_selected_publication_error(Storage(cause)))
    }
    guard @publication.decode_committed_publication_head(
        original.body,
        limits,
        effect_audit=true,
      )
      is Ok(head) &&
      head.maintenance_run_definition(
        head_key, namespace_id, authority_scope_cid, limits,
      ) ==
      Some(run_definition_cid) else {
      return Err(pending)
    }
    if !head.has_results() {
      return Ok(candidates([]))
    }
    let mut task_peak = 0L
    let saved = match
      client_read_journal_saved_run_original(
        namespace_id,
        authority_scope_cid,
        run_definition_cid,
        policy,
        read,
        fund_submission,
        fund_run,
        peak => {
          if peak <= task_peak {
            return true
          }
          if !fund_task(peak - task_peak) {
            return false
          }
          task_peak = peak
          true
        },
        fund_nested,
        () => {
          current()
          true
        },
        None,
      ) {
      Ok(value) => value.0
      Err(cause) => return Err(node_selected_publication_error(SavedRun(cause)))
    }
    guard saved.publication_binding() is Some(binding) &&
      client_node_publication_observes_same_store(
        store, installation, namespace_id, binding, observed_authority, physical,
      ) else {
      return Err(pending)
    }
    let names = match
      @publication.read_committed_publication_result_names(
        head,
        (ns, key) => {
          read
          .point(ns, key, limits.wire_bytes.to_int64())
          .map(row => row.map(row => row.body))
        },
        limits,
      ) {
      Ok(names) => names
      Err(_) => return Err(pending)
    }
    let originals = []
    for name in names {
      let selected = match
        select_node_committed_result_in_original(
          store,
          saved,
          namespace_id,
          name,
          read,
          limits,
          () => false,
          LookupResultAttempt(() => at),
          (_, _) => {
            current()
            Ok(())
          },
        ) {
        Ok(value) => value
        Err(MetadataDeleted) => return Ok(candidates([]))
        Err(cause) => return Err(node_selected_publication_error(cause))
      }
      let material = selected.selected.selected()
      if material.payload_deletion_due(at) is Ok(true) {
        let clock = match material.retention_clock_contract_cid() {
          Ok(value) => value
          Err(_) => return Err(pending)
        }
        match read.point("trusted_clock", clock, 64L) {
          Ok(previous) if store
            .publication_clocks()
            .permits_observation(clock, previous.map(row => row.body), at) =>
            originals.push(selected)
          Ok(_) => return Err(pending)
          Err(cause) =>
            return Err(node_selected_publication_error(Storage(cause)))
        }
      }
    }
    current()
    Ok(candidates(originals))
  })
  .bind(result => result)
}

///|
pub(all) struct NodePublishedResultRetirementReader {
  with_reclamation : (
    (NodeEffectRetirementFiles, NodeEffectRetirementDirectory) -> Unit,
  ) -> Unit
  close : () -> @js_async.Promise[Bool]
}

///|
/// Physical work begins only after the selection Read has returned.
#export_name("clientReclaimNodeExpiredPublishedResults")
pub fn client_reclaim_node_expired_published_results(
  selected : NodeExpiredPublishedResults,
  fund_body : (Int64) -> Bool,
  idle : (String) -> Bool,
  current : () -> Unit,
  prepare : () -> NodePublishedResultRetirementReader,
  retain : (@js_async.Promise[Unit]) -> Unit,
  report : (@node_journal.HostError) -> Unit,
) -> Int32 {
  guard !selected.originals.is_empty() else { return 0 }
  let reader = prepare()
  defer retain(
    @js_async.Promise::from_async(() => {
      let pending = node_publication_coded_error(
        "PublicationStoreCleanupPending",
      )
      match @node_journal.await_value(reader.close, cause => cause, pending) {
        Ok(true) => ()
        Ok(false) => report(pending)
        Err(cause) => report(cause)
      }
    }),
  )
  let mut reclaimed = 0
  (reader.with_reclamation)((files, root) => {
    for original in selected.originals {
      match
        reclaim_node_expired_result_payload(
          selected.journal,
          original,
          selected.sampled_at,
          fund_body,
          idle,
          current,
          files,
          root,
        ) {
        Ok(true) => reclaimed += 1
        Ok(false) => ()
        Err(cause) => report(cause)
      }
    }
  })
  reclaimed
}
