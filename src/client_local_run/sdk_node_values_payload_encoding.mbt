///|
struct LocalNodeValuesSDKPayload {
  encoding : LocalSDKPayloadEncoding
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
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[LocalSDKObservedPayload, LocalSDKReadPayloadCodecIssue[E]] {
  observe_local_sdk_payload_original(
    material.material_generation_cid,
    @payload.publication_payload_record_transport_bytes,
    read,
    record => {
      select_local_sdk_payload_binding(owner, view, material).bind(source => {
        validate_local_sdk_payload_record_material(source, material, record)
      })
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
/// Build one encoder after the original physical acknowledgement. The Host
/// uses the returned material identity and extent to admit its file reader.
pub fn[E] prepare_local_node_values_sdk_payload_encoding(
  delivery : LocalNodeValuesSDKDelivery,
  max_row_bytes : Int32,
  input_chunk_bytes : Int32,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  reserve~ : ((Int64, Int64, String, Array[String]) -> Int32?)? = None,
  retain_serializer~ : ((@publication.ResultDeliverySerializer) -> Bool)? = None,
) -> Result[
  (LocalNodeValuesSDKPayload, @publication.CommittedResultRead),
  LocalSDKPayloadPreparationIssue[E],
] {
  let first = delivery.progress.first
  guard delivery.progress.can_begin_payload() else {
    return Err(FirstDeliveryUnconfirmed)
  }
  if max_row_bytes < 1 ||
    max_row_bytes.to_int64() > delivery.max_bytes ||
    input_chunk_bytes < 1 ||
    input_chunk_bytes.to_int64() > delivery.max_bytes {
    return Err(Codecs(InvalidLimits))
  }
  guard delivery.progress.begin_payload() else {
    return Err(FirstDeliveryUnconfirmed)
  }
  let codecs = match
    prepare_sdk_payload_codecs_with_current(
      first.materials.read,
      first.format,
      max_row_bytes,
      input_chunk_bytes,
      (namespace_name, key) => read(namespace_name, key, 65536),
      reserve~,
      retain_serializer~,
    ) {
    Err(issue) => return Err(Codecs(issue))
    Ok(codecs) => codecs
  }
  let observed = match
    observe_local_sdk_payload_original(
      first.materials.read.material_generation_cid,
      @payload.publication_payload_record_transport_bytes,
      read,
      record => {
        delivery.payload_binding.bind(source => {
          validate_local_sdk_payload_record_material(
            source,
            first.materials.read,
            record,
          )
        })
      },
    ) {
    Err(issue) => return Err(Codecs(node_values_payload_original_issue(issue)))
    Ok(value) => value
  }
  prepare_local_sdk_payload_encoding(
    first,
    first.materials,
    codecs,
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
      name: @payload.publication_payload_object_name(
        @payload.publication_payload_record_request(observed.record),
      ),
      generation: observed.generation,
    }
    Ok((payload, first.materials.read))
  })
}
