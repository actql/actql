///|
/// Seal the exact committed Transfer in the Run's already selected Store.
/// The destination reader stays borrowed from its original Transfer owner.
fn persist_placed_transfer_payload(
  store : @publication_store.Store,
  run : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  output : @remote_site.DurableCoordinatorOutputRecord,
  transfer_journal : @transfer_journal.Journal,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  frame_bytes : Int32,
  active_writer : Ref[@publication_store.PayloadWriter?],
) -> Result[
  @publication_store.NativePublicationPayloadInfo,
  NativeLocalFileTransferIssue,
] {
  let transfer = @remote_site.durable_coordinator_output_transfer_request(
    output,
  )
  guard @transfer_client.destination_material_use_matches_transfer(
    material, transfer_journal, transfer,
  ) else {
    return Err(ForeignAcquisition)
  }
  if active_writer.val is Some(_) {
    return Err(placed_transfer_store_issue(@publication_store.CleanupPending))
  }
  let payload = @remote_site.durable_coordinator_output_payload_request(output)
  match store.reconcile_payload(payload) {
    Ok(Some(seal)) => return Ok(seal)
    Ok(None) => ()
    Err(issue) => return Err(placed_transfer_store_issue(issue))
  }
  match @transfer_client.validate_destination_material_use(material) {
    Ok(_) => ()
    Err(issue) => return Err(OutputTransfer(issue))
  }
  let writer = match store.begin_run_payload(payload, attempt, run) {
    Ok(writer) => writer
    Err(issue) => return Err(placed_transfer_store_issue(issue))
  }
  active_writer.val = Some(writer)
  match append_placed_transfer_payload(writer, material, frame_bytes) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  writer
  .seal()
  .map(seal => {
    active_writer.val = None
    seal
  })
  .map_err(placed_transfer_store_issue)
}

///|
fn placed_transfer_store_issue(
  issue : @publication_store.NativePublicationStoreIssue,
) -> NativeLocalFileTransferIssue {
  Delivery(Journal(PublicationObservation(issue)))
}

///|
fn append_placed_transfer_payload(
  writer : @publication_store.PayloadWriter,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  frame_bytes : Int32,
) -> Result[Unit, NativeLocalFileTransferIssue] {
  let streamed = writer.with_original_payload_append(append => {
    let mut refusal = None
    let copied = @transfer_client.stream_destination_material_use(
      material,
      frame_bytes,
      (_, bytes) => {
        append(bytes).map_err(issue => {
          refusal = Some(issue)
          "publication payload append"
        })
      },
    )
    match refusal {
      Some(issue) => Err(issue)
      None => Ok(copied)
    }
  })
  match streamed {
    Err(issue) => Err(placed_transfer_store_issue(issue))
    Ok(Err(issue)) => Err(OutputTransfer(issue))
    Ok(Ok(_)) => Ok(())
  }
}
