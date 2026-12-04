///|
pub(all) enum ClientNodeValuesStoredPublicationIssue {
  OriginalChanged
  Storage(Int32)
  Stored(@publication.StoredPublicationReadIssue[Int32])
  Commit(@publication.PublicationCommitIssue)
}

///|
fn node_values_stored_publication_row(
  physical_read : ClientNodeSubmissionPhysicalRead,
  namespace_name : String,
  key : String,
  max_contract_bytes~ : Int32 = 262144,
) -> Result[Bytes?, Int32] {
  let plan = if namespace_name == @publication.PUBLICATION_STORE_INDEX_NAMESPACE {
    @publication_host.ReadPublicationIndex(key)
  } else {
    @publication_host.ReadPublicationContract(
      key,
      max_contract_bytes.to_int64(),
      Some(0L),
    )
  }
  @publication_host.read_client_publication_store_body(
    target => {
      client_node_submission_read_point(
        physical_read,
        target.key.namespace_name,
        target.key.key,
        target.max_body_bytes,
      )
    },
    plan,
    2,
  )
}

///|
/// Borrow the complete stored chain inside the authenticated original
/// Publication Read. The Host owns current Account and both physical scopes.
#export_name("clientWithNodeValuesStoredPublication")
pub fn client_with_node_values_stored_publication(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
  max_results : Int32,
  max_capture_bytes : Int32,
  reserve : (Int32) -> Bool,
  reserve_capture : (Int32) -> Bool,
  make_capture_read : ((Double, Double) -> Bool) -> ClientNodeSubmissionPhysicalRead,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Int32, ClientNodeValuesStoredPublicationIssue] {
  let (snapshot, _, _) = saved.originals()
  guard current() &&
    saved.publication_binding() is Some(binding) &&
    client_node_publication_observes_same_store(
      store, installation, namespace_id, binding, observed_authority_cid, coordinates,
    ) &&
    @publication_host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) else {
    return Err(OriginalChanged)
  }
  let scope = @publication_host.client_request_authority_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  let fence = match
    @publication_host.local_sdk_delivery_deletion_fence_for_saved(
      snapshot, namespace_id, scope, definition_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(OriginalChanged)
  }
  with_node_values_stored_publication_original(
    request,
    definition,
    binding,
    fence,
    installation,
    store,
    namespace_id,
    observed_authority_cid,
    coordinates,
    physical_read,
    current,
    Some(
      (
        max_results, max_capture_bytes, reserve, reserve_capture, make_capture_read,
      ),
    ),
    consume,
  )
}

///|
/// Observe terminal publication for the exact internally admitted Run,
/// including a Run whose outer Submission is still Preparing.
#export_name("clientObserveNodeValuesRequestCancellationPublication")
pub fn client_observe_node_values_request_cancellation_publication(
  run : @publication_host.ClientRequestCancellationRun,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[Bool, ClientNodeValuesStoredPublicationIssue] {
  let (request, definition, retained_binding) = @publication_host.client_request_cancellation_run_publication_originals(
    run,
  )
  guard current() &&
    retained_binding is Some(binding) &&
    client_node_publication_observes_same_store(
      store, installation, namespace_id, binding, observed_authority_cid, coordinates,
    ) &&
    @publication_host.local_sdk_delivery_deletion_fence_for_request_cancellation(
      run, namespace_id,
    )
    is Ok(fence) else {
    return Err(OriginalChanged)
  }
  with_node_values_stored_publication_original(
    request,
    definition,
    binding,
    fence,
    installation,
    store,
    namespace_id,
    observed_authority_cid,
    coordinates,
    physical_read,
    current,
    None,
    (_, _, _) => true,
  ).map(disposition => disposition != 0)
}

///|
fn with_node_values_stored_publication_original(
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  binding : String,
  fence : @publication_host.LocalSDKDeliveryDeletionFence,
  installation : ClientNodeLocalJournalInstallation,
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  namespace_id : String,
  observed_authority_cid : String,
  coordinates : FixedArray[Double],
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
  funding : (
    Int32,
    Int32,
    (Int32) -> Bool,
    (Int32) -> Bool,
    ((Double, Double) -> Bool) -> ClientNodeSubmissionPhysicalRead,
  )?,
  consume : (
    @publication.PublicationCommitPreparation,
    @publication.PublicationCommitReadView,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[Int32, ClientNodeValuesStoredPublicationIssue] {
  let scope = @publication_host.client_request_authority_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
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
    Ok(@publication_host.LocalSDKDeliveryDeletionObservation::Absent) => ()
    Ok(_) => return Ok(2)
    Err(@publication_host.LocalSDKDeliveryDeletionIssue::Store(cause)) =>
      return Err(Storage(cause))
    Err(_) => return Err(OriginalChanged)
  }
  let fund_inventory = funding.map(original_funding => {
    let (default_results, _, reserve, _, _) = original_funding
    let lend = fn(
      original : @publication.PublicationContract,
      extent : (Int64, Int64, Int64),
    ) -> Result[Bool, Int32] {
      guard current() &&
        client_node_local_publication_store_matches_run(
          store,
          installation,
          original,
          @publication.publication_contract_identity(original),
          binding,
          observed_authority_cid,
          coordinates,
        ) else {
        return Err(1)
      }
      guard @execution.preparation_representation_cost({
          record_headers: extent.0,
          reference_slots: extent.1,
          scalar_words: extent.2,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        })
        is Some(bytes) &&
        bytes > 0L &&
        bytes <= 2147483647L else {
        return Ok(false)
      }
      Ok(reserve(bytes.to_int()))
    }
    (default_results, lend)
  })
  let capture_read = match funding {
    None => physical_read
    Some((_, maximum, _, reserve_capture, make_read)) =>
      make_read((low, high) => {
        guard current() &&
          client_node_submission_nonnegative_word64(low, high) is Some(bytes) &&
          bytes <= maximum.to_int64() &&
          @execution.json_source_preflight_capacity(bytes.to_int())
          is Some(preflight) else {
          return false
        }
        let peak = @execution.execution_capacity_execution_bytes(preflight) +
          bytes
        peak > 0L && peak <= 2147483647L && reserve_capture(peak.to_int())
      })
  }
  let fund_capture = funding.map(original_funding => {
    let (_, maximum, _, reserve_capture, _) = original_funding
    let lend = (
      extent : @publication.EffectPreviewIdentityConstructionInventory,
    ) => {
      guard current() &&
        @execution.preparation_representation_cost({
          record_headers: extent.record_headers,
          reference_slots: extent.reference_slots,
          scalar_words: extent.scalar_words,
          owned_utf16_units: extent.owned_utf16_units,
          owned_wire_bytes: extent.owned_wire_bytes,
        })
        is Some(bytes) &&
        bytes > 0L &&
        bytes <= 2147483647L else {
        return false
      }
      reserve_capture(bytes.to_int())
    }
    (maximum, lend)
  })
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
    read_captured_run=Some((key, remaining) => {
      node_values_stored_publication_row(
        capture_read,
        @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
        key,
        max_contract_bytes=remaining,
      )
    }),
    fund_capture~,
    fund_inventory~,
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
  coordinates : FixedArray[Double],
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
  advance : (Int32) -> Result[
    (Bool, Int32),
    @publication.PublicationCommitIssue,
  ],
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

///|
/// Select metadata for the existing Manifest grant path inside the same
/// committed AQLP read. No payload is opened and no grant is issued here.
pub fn client_read_node_values_result_description_originals(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  max_results : Int32,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
    Array[@publication.PublicationContract],
    @publication.PublicationContract,
    String,
  ),
  ClientNodeValuesStoredPublicationIssue,
] {
  guard current() else { return Err(OriginalChanged) }
  guard owner.observed_result_read_materials(view, result_name, max_results)
    is Ok(original) &&
    @publication.project_public_index_read(original.index) is Ok(index) else {
    return Err(OriginalChanged)
  }
  let bindings = []
  for position in 0..<index.durable_result_binding_cids.length() {
    match owner.view_binding(view, position) {
      Err(issue) => return Err(Commit(issue))
      Ok(binding) => bindings.push(binding)
    }
  }
  let schema_cid = original.read.result_schema_cid
  let schema = match
    @publication_host.read_client_publication_store_wire(
      target => {
        client_node_submission_read_point(
          read,
          target.key.namespace_name,
          target.key.key,
          target.max_body_bytes,
        ).map_err(issue => Storage(issue))
      },
      @publication_host.ReadPublicationSchema(schema_cid, 65536L, Some(0L)),
      OriginalChanged,
    ) {
    Err(issue) => return Err(issue)
    Ok(Some(wire)) => wire
    Ok(None) => return Err(OriginalChanged)
  }
  guard current() else { return Err(OriginalChanged) }
  Ok(
    (
      original.index,
      original.manifest,
      original.retention,
      bindings,
      original.definition,
      schema,
    ),
  )
}

///|
/// Admit the protected installed SDK purpose against the actual current Account
/// and the same committed publication and Run. The Named request path still
/// evaluates its independent result-specific authority before this Read.
#export_name("clientAuthorizeNodeValuesInstalledResult")
pub fn client_authorize_node_values_installed_result(
  selected : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  account : AuthorizationAccount,
  result_name : String,
) -> Bool {
  guard account.state is @authorization.Admitted(current) else { return false }
  let (selection, policy, adoption) = @publication_host.client_local_node_values_installed_read_originals(
    selected,
  )
  guard @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      selection,
    ) &&
    @publication.local_sdk_result_read_selection_accepts_name(
      selection, result_name,
    ) else {
    return false
  }
  let (snapshot, finite, _) = saved.originals()
  let (principal, connection, _) = @publication_host.client_local_node_values_installed_control(
    selected,
  )
  guard @client_local_run.prepare_local_saved_sdk_read_source(
      snapshot,
      finite,
      (
        @publication.captured_effect_dependency_body_cid(policy),
        @publication.captured_effect_dependency_body_json(policy),
      ),
      current,
      principal,
      connection,
      adoption,
      owner,
      view,
      selection~,
    )
    is Ok(source) else {
    return false
  }
  @client_local_run.validate_local_sdk_read_source_current(
    source, current, result_name,
  )
  is Ok(_)
}

///|
#export_name("clientReadNodeValuesResultDescriptionOriginals")
pub fn client_read_node_values_result_description_originals__js(
  js_arg_0 : @publication.PublicationCommitPreparation,
  js_arg_1 : @publication.PublicationCommitReadView,
  js_arg_2 : String,
  js_arg_3 : Int32,
  js_arg_4 : ClientNodeSubmissionPhysicalRead,
  js_arg_5 : () -> Bool,
) -> Result[
  (
    @publication.PublicationContract,
    @publication.PublicationContract,
    @publication.PublicationContract,
    FixedArray[@publication.PublicationContract],
    @publication.PublicationContract,
    String,
  ),
  ClientNodeValuesStoredPublicationIssue,
] {
  let js_boundary_export_result = client_read_node_values_result_description_originals(
    js_arg_0, js_arg_1, js_arg_2, js_arg_3, js_arg_4, js_arg_5,
  )
  match js_boundary_export_result {
    Ok(js_boundary_success_0) =>
      Ok(
        {
          let (
            js_boundary_field_2,
            js_boundary_field_3,
            js_boundary_field_4,
            js_boundary_field_5,
            js_boundary_field_6,
            js_boundary_field_7,
          ) = js_boundary_success_0
          (
            js_boundary_field_2,
            js_boundary_field_3,
            js_boundary_field_4,
            FixedArray::from_array(js_boundary_field_5[:]),
            js_boundary_field_6,
            js_boundary_field_7,
          )
        },
      )
    Err(js_boundary_error_1) => Err(js_boundary_error_1)
  }
}
