///|
fn[E] read_node_values_sdk_payload_original(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  material : @publication.CommittedResultRead,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  LocalSDKObservedPayload[@publication.PublicationContract],
  LocalSDKReadPayloadCodecIssue[E],
] {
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
