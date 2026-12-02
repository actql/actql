///|
struct LocalNodeValuesSDKPayload {
  encoding : LocalSDKPayloadEncoding
  sealed_row : @host.ClientJournalPhysicalRow
  allocation : @host.ClientJournalPhysicalRow
  name : String
  generation : @payload.PublicationPayloadGeneration
}

///|
pub fn LocalNodeValuesSDKPayload::physical_original(
  self : LocalNodeValuesSDKPayload,
) -> (String, @payload.PublicationPayloadGeneration) {
  (self.name, self.generation)
}

///|
fn[E] read_node_values_sdk_payload_original(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  material : @publication.CommittedResultRead,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[LocalSDKObservedPayload, LocalSDKReadPayloadCodecIssue[E]] {
  observe_local_sdk_payload_original(
    material.material_generation_cid,
    @payload.publication_payload_record_transport_bytes,
    read,
    record => {
      validate_local_sdk_payload_record_material(owner, view, material, record)
    },
  ).map_err(node_values_payload_original_issue)
}

///|
fn[E] node_values_payload_original_issue(
  issue : LocalSDKPayloadOriginalIssue[E],
) -> LocalSDKReadPayloadCodecIssue[E] {
  match issue {
    PayloadObservation(issue) => Observation(issue)
    ChangedPayloadRow | InvalidPayloadAllocation => ChangedOriginal
    InvalidSealedRecord(issue) => Store(Preparation(issue))
  }
}

///|
fn[E] validate_node_values_sdk_delivery_binding(
  delivery : LocalNodeValuesSDKDelivery,
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  max_results : Int,
) -> Result[
  @publication.ObservedResultReadMaterials,
  LocalSDKReadPayloadCodecIssue[E],
] {
  let first = delivery.progress.first
  guard node_values_sdk_delivery_matches(first, account, attempt_id) else {
    return Err(ChangedOriginal)
  }
  let (request, materials) = match
    observe_node_values_sdk_read_materials(
      saved,
      owner,
      view,
      first.result_name,
      max_results,
    ) {
    Ok(actual) => actual
    Err(issue) => return Err(Store(Preparation(issue)))
  }
  if @host.client_request_scope_cid(request) != first.request_scope ||
    @publication.publication_contract_json(materials.index) !=
    @publication.publication_contract_json(first.materials.index) ||
    @publication.publication_contract_json(materials.manifest) !=
    @publication.publication_contract_json(first.materials.manifest) ||
    materials.read.durable_result_binding_cid !=
    first.materials.read.durable_result_binding_cid ||
    materials.read.material_generation_cid !=
    first.materials.read.material_generation_cid {
    return Err(ChangedOriginal)
  }
  Ok(materials)
}

///|
fn node_values_sdk_delivery_matches(
  first : LocalSDKReadDeliveryPreparation,
  account : @authorization.AdmittedAccountConfiguration,
  attempt_id : String,
) -> Bool {
  first.first_phase is CommittedFirstDelivery &&
  first.account_cid == account.configuration_cid() &&
  first.attempt_key == @publication.delivery_attempt_storage_key(attempt_id)
}

///|
/// The Host reopens the same authorized Run and Publication Store in each
/// physical read scope. Its logical view may be new; the committed originals
/// and the first delivery owner must remain the same.
fn[E] observe_node_values_sdk_payload_current(
  delivery : LocalNodeValuesSDKDelivery,
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  match current() {
    Err(issue) => return Err(Original(Observation(issue)))
    Ok(_) => ()
  }
  let materials = match
    validate_node_values_sdk_delivery_binding(
      delivery, saved, account, owner, view, attempt_id, max_results,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  observe_node_values_sdk_delivery_rows_current(
    delivery, materials, observed_at, read, current, custody_lost,
  )
}

///|
fn[E] observe_node_values_sdk_delivery_rows_current(
  delivery : LocalNodeValuesSDKDelivery,
  materials : @publication.ObservedResultReadMaterials,
  observed_at : String,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  let first = delivery.progress.first
  let (_, expires_at) = delivery.clock.selection()
  match
    sdk_read_original_available(
      materials,
      first.result_name,
      expires_at,
      observed_at,
    ) {
    Err(issue) => return Err(Store(Preparation(issue)))
    Ok(_) => ()
  }
  if !@publication.result_read_grant_valid_at(first.grant, observed_at) {
    return Err(Store(Preparation(Expired)))
  }
  let targets = sdk_read_delivery_phase_rows(first)
  match
    observe_sdk_delivery_rows(first, (namespace_name, key) => {
      for target in targets {
        if target.0 == namespace_name && target.1 == key {
          return read(namespace_name, key, target.2)
        }
      }
      Err(custody_lost)
    }) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  current().map_err(issue => Original(Store(Observation(issue))))
}

///|
/// Build one encoder after the original physical acknowledgement. The Host
/// uses the returned material identity and extent to admit its file reader.
pub fn[E] prepare_local_node_values_sdk_payload_encoding(
  delivery : LocalNodeValuesSDKDelivery,
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int,
  max_row_bytes : Int,
  input_chunk_bytes : Int,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
  reserve? : ((Int, Int, String, Array[String]) -> Int?)? = None,
  retain_serializer? : ((@publication.ResultDeliverySerializer) -> Bool)? = None,
) -> Result[
  (LocalNodeValuesSDKPayload, @publication.CommittedResultRead),
  LocalSDKPayloadPreparationIssue[E],
] {
  let first = delivery.progress.first
  guard delivery.progress.can_begin_payload() else {
    return Err(FirstDeliveryUnconfirmed)
  }
  if max_row_bytes < 1 ||
    max_row_bytes > delivery.max_bytes ||
    input_chunk_bytes < 1 ||
    input_chunk_bytes > delivery.max_bytes {
    return Err(Codecs(InvalidLimits))
  }
  guard delivery.progress.begin_payload() else {
    return Err(FirstDeliveryUnconfirmed)
  }
  match current() {
    Err(issue) => return Err(Codecs(Observation(issue)))
    Ok(_) => ()
  }
  let codecs = match
    prepare_sdk_payload_codecs_with_current(
      first.materials.read,
      first.format,
      max_row_bytes,
      input_chunk_bytes,
      (namespace_name, key) => read(namespace_name, key, 65536),
      () => {
        observe_node_values_sdk_payload_current(
          delivery, saved, account, owner, view, attempt_id, observed_at, max_results,
          read, current, custody_lost,
        )
      },
      reserve~,
      retain_serializer~,
    ) {
    Err(issue) => return Err(Codecs(issue))
    Ok(codecs) => codecs
  }
  let observed = match
    read_node_values_sdk_payload_original(
      owner,
      view,
      first.materials.read,
      read,
    ) {
    Err(issue) => return Err(Codecs(issue))
    Ok(value) => value
  }
  match current() {
    Err(issue) => return Err(Codecs(Observation(issue)))
    Ok(_) => ()
  }
  prepare_local_sdk_payload_encoding(
    owner,
    view,
    first,
    codecs,
    first.result_name,
    max_results,
    delivery.max_bytes,
  )
  .map_err(issue => LocalSDKPayloadPreparationIssue::Encoding(issue))
  .bind(encoding => {
    if !delivery.progress.retain_payload(encoding) {
      encoding.cancel_frames()
      return Err(Codecs(ChangedOriginal))
    }
    let payload = {
      encoding,
      sealed_row: observed.sealed_row,
      allocation: observed.allocation_row,
      name: @payload.publication_payload_object_name(
        @payload.publication_payload_record_request(observed.record),
      ),
      generation: observed.generation,
    }
    Ok((payload, first.materials.read))
  })
}

///|
/// After an external callback, reobserve the original delivery before
/// permitting the next source read or sink offer.
pub fn[E] validate_local_node_values_sdk_payload_current(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  saved : @host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  guard delivery.progress.payload_encoding() is Some(original) &&
    physical_equal(original, payload.encoding) else {
    return Err(ChangedOriginal)
  }
  match
    observe_node_values_sdk_payload_current(
      delivery, saved, account, owner, view, attempt_id, observed_at, max_results,
      read, current, custody_lost,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  observe_node_values_sdk_payload_rows(payload, read, current)
}

///|
/// The Host must first reopen both Stores and match the exact originals it
/// borrowed while preparing this payload. Mutable delivery and payload rows
/// are still observed against the current Account, clock and physical Read.
pub fn[E] validate_local_node_values_sdk_payload_original_current(
  delivery : LocalNodeValuesSDKDelivery,
  payload : LocalNodeValuesSDKPayload,
  account : @authorization.AdmittedAccountConfiguration,
  attempt_id : String,
  observed_at : String,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
  custody_lost : E,
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  guard delivery.progress.payload_encoding() is Some(encoding) &&
    physical_equal(encoding, payload.encoding) else {
    return Err(ChangedOriginal)
  }
  match current() {
    Err(issue) => return Err(Original(Observation(issue)))
    Ok(_) => ()
  }
  let first = delivery.progress.first
  guard node_values_sdk_delivery_matches(first, account, attempt_id) else {
    return Err(ChangedOriginal)
  }
  observe_node_values_sdk_delivery_rows_current(
    delivery,
    first.materials,
    observed_at,
    read,
    current,
    custody_lost,
  ).bind(_ => observe_node_values_sdk_payload_rows(payload, read, current))
}

///|
fn[E] observe_node_values_sdk_payload_rows(
  payload : LocalNodeValuesSDKPayload,
  read : (String, String, Int) -> Result[@host.ClientJournalPhysicalRow?, E],
  current : () -> Result[Unit, E],
) -> Result[Unit, LocalSDKReadPayloadCodecIssue[E]] {
  match
    match_local_sdk_payload_row(
      payload.sealed_row,
      @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      read,
    ) {
    Err(issue) => return Err(node_values_payload_original_issue(issue))
    Ok(_) => ()
  }
  match
    match_local_sdk_payload_row(
      payload.allocation,
      @payload.publication_payload_allocation_namespace(),
      read,
    ) {
    Err(issue) => return Err(node_values_payload_original_issue(issue))
    Ok(_) => ()
  }
  current().map_err(issue => Observation(issue))
}
