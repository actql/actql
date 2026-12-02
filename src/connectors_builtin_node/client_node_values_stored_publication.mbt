///|
pub(all) enum ClientNodeValuesStoredPublicationIssue {
  OriginalChanged
  Storage(Int)
  Stored(@publication.StoredPublicationReadIssue[Int])
  Commit(@publication.PublicationCommitIssue)
}

///|
fn node_values_stored_publication_row(
  physical_read : ClientNodeSubmissionPhysicalRead,
  namespace_name : String,
  key : String,
) -> Result[Bytes?, Int] {
  let limit = if namespace_name ==
    @publication.PUBLICATION_STORE_INDEX_NAMESPACE {
    @publication.PUBLICATION_STORE_CONTRACT_POINTER_BYTES
  } else {
    262144
  }
  client_node_submission_read_point(
    physical_read,
    namespace_name,
    key,
    limit.to_int64(),
  ).bind(row => {
    match row {
      Some(original) if original.key == key &&
        original.revision == 0L &&
        original.body.length() <= limit => Ok(Some(original.body))
      None => Ok(None)
      _ => Err(2)
    }
  })
}

///|
/// Borrow the complete stored chain inside the authenticated original
/// Publication Read. The Host owns current Account and both physical scopes.
#export_name("clientWithNodeValuesStoredPublication")
pub fn client_with_node_values_stored_publication(
  saved : @publication_host.ClientLocalNodeValuesSaved,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : Array[Double],
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Int, ClientNodeValuesStoredPublicationIssue] {
  let (snapshot, _, _) = @publication_host.client_local_node_values_saved_originals(
    saved,
  )
  guard current() &&
    @publication_host.client_local_node_values_saved_publication_binding(saved)
    is Some(binding) &&
    binding == @publication_host.client_local_publication_store_binding(store) &&
    @publication_host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) else {
    return Err(OriginalChanged)
  }
  let scope = @publication_host.client_request_authority_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  let fence = match
    @client_local_run.local_sdk_delivery_deletion_fence_for_saved(
      snapshot, namespace_id, scope, definition_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(OriginalChanged)
  }
  let check = () => if current() { Ok(()) } else { Err(1) }
  match
    fence.observe(
      (key, limit) => {
        client_node_submission_read_point(
          physical_read,
          key.namespace_name,
          key.key,
          limit.to_int64(),
        )
      },
      check,
    ) {
    Ok(@client_local_run.Absent) => ()
    Ok(_) => return Ok(2)
    Err(@client_local_run.Store(cause)) => return Err(Storage(cause))
    Err(_) => return Err(OriginalChanged)
  }
  let selected = @publication.read_stored_effect_free_publication(
    namespace_id,
    scope,
    definition_cid,
    (namespace_name, key) => {
      node_values_stored_publication_row(physical_read, namespace_name, key)
    },
    check,
    256,
    8388608,
    262144,
    65536,
    64,
    131072,
  )
  let owner = match selected {
    Ok(Some(owner)) => owner
    Ok(None) => return Ok(0)
    Err(issue) => return Err(Stored(issue))
  }
  let result = consume_node_values_stored_publication(
    owner, definition, installation, store, binding, observed_authority_cid, coordinates,
    current, consume,
  )
  owner.cancel()
  result.map(_ => 1)
}

///|
fn consume_node_values_stored_publication(
  owner : @publication.PublicationCommitPreparation,
  definition : @publication.PublicationContract,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  binding : String,
  observed_authority_cid : String,
  coordinates : Array[Double],
  current : () -> Bool,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Bool, ClientNodeValuesStoredPublicationIssue] {
  match finish_node_values_stored_work(steps => owner.advance(steps), current) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let view = match owner.finish_view() {
    Ok(view) => view
    Err(issue) => return Err(Commit(issue))
  }
  let result = match
    (
      owner.view_contract(view, 0),
      owner.view_contract(view, 5),
      owner.view_contract(view, 6),
      owner.view_contract(view, 7),
    ) {
    (Ok(stored_definition), Ok(request), Ok(attempt), Ok(index)) if @publication.publication_contract_json(
        stored_definition,
      ) ==
      @publication.publication_contract_json(definition) &&
      @publication.project_public_index_read(index) is Ok(projected) &&
      client_node_local_publication_store_matches_run(
        store,
        installation,
        request,
        projected.publication_request_cid,
        binding,
        observed_authority_cid,
        coordinates,
      ) &&
      current() =>
      observe_node_values_stored_publication(
        owner, view, request, attempt, index, current, consume,
      )
    _ => Err(OriginalChanged)
  }
  let release = owner.release_view(view)
  match result {
    Err(issue) => Err(issue)
    Ok(found) => release.map(_ => found).map_err(issue => Commit(issue))
  }
}

///|
fn finish_node_values_stored_work(
  advance : (Int) -> Result[(Bool, Int), @publication.PublicationCommitIssue],
  current : () -> Bool,
) -> Result[Unit, ClientNodeValuesStoredPublicationIssue] {
  for _ in 0..<250000 {
    if !current() {
      return Err(OriginalChanged)
    }
    match advance(256) {
      Ok((true, _)) => return Ok(())
      Ok((false, _)) => continue
      Err(issue) => return Err(Commit(issue))
    }
  }
  Err(OriginalChanged)
}

///|
fn observe_node_values_stored_publication(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  current : () -> Bool,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Bool, ClientNodeValuesStoredPublicationIssue] {
  match owner.begin_observed_commit(view, request, attempt, index) {
    Err(issue) => return Err(Commit(issue))
    Ok(_) => ()
  }
  let result = finish_node_values_stored_work(
    steps => owner.advance_observed_commit(view, steps),
    current,
  ).bind(_ => {
    match owner.finish_observed_commit(view) {
      Err(issue) => Err(Commit(issue))
      Ok(original) if current() && consume(owner, view, original) && current() =>
        Ok(true)
      Ok(_) => Err(OriginalChanged)
    }
  })
  let release = owner.release_observed_commit(view)
  match result {
    Err(issue) => Err(issue)
    Ok(found) => release.map(_ => found).map_err(issue => Commit(issue))
  }
}
