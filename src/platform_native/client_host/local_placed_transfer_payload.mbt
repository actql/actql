///|
/// A Direct Transfer acknowledges the commit after the Run Store has sealed
/// its payload. Receipt observation is read-only even after a partial commit.
fn finish_placed_direct_destination(
  operation : @transfer_client.NativeDirectDestinationOperation,
  reply : @transfer_client.NativeDirectDestinationReply,
  store : @publication_store.Store,
  payload : @payload.PublicationPayloadRequest,
  seal : () -> Result[
    @publication_store.NativePublicationPayloadInfo,
    NativeLocalFileTransferIssue,
  ],
) -> Result[
  @transfer_client.NativeDirectDestinationReply,
  NativeLocalFileTransferIssue,
] {
  match operation {
    @transfer_client.CommitDirectDestination => seal().map(_ => reply)
    @transfer_client.ObserveDirectDestinationReceipt(_) =>
      match store.reconcile_payload(payload) {
        Ok(Some(_)) => Ok(reply)
        Ok(None) =>
          Err(
            DirectOutputIngress(
              @transfer_client.DirectDestinationOperation(
                @transfer_client.ReconciliationRequired,
              ),
            ),
          )
        Err(issue) => Err(placed_transfer_store_issue(issue))
      }
    _ => Ok(reply)
  }
}

///|
/// Seal the exact committed Transfer in the Run's already selected Store.
/// The destination reader stays borrowed from its original Transfer owner.
fn persist_placed_transfer_payload(
  store : @publication_store.Store,
  run : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  payload : @payload.PublicationPayloadRequest,
  borrow : () -> Result[
    @transfer_client.NativeRemoteDestinationMaterialUse,
    NativeLocalFileTransferIssue,
  ],
  frame_bytes : Int32,
  active_writer : Ref[@publication_store.PayloadWriter?],
) -> Result[
  @publication_store.NativePublicationPayloadInfo,
  NativeLocalFileTransferIssue,
] {
  if active_writer.val is Some(_) {
    return Err(placed_transfer_store_issue(@publication_store.CleanupPending))
  }
  match store.reconcile_payload(payload) {
    Ok(Some(seal)) => return Ok(seal)
    Ok(None) => ()
    Err(issue) => return Err(placed_transfer_store_issue(issue))
  }
  let material = match borrow() {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
/// Keep the exact Direct reader before its first possible Journal write.
/// A retry cannot select another receipt, reader occurrence or storage Root.
fn borrow_placed_direct_payload_reader(
  held : Ref[@transfer_client.NativeRemoteDestinationMaterialUse?],
  journal : @transfer_journal.Journal,
  root : @filesystem.Root,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  @transfer_client.NativeRemoteDestinationMaterialUse,
  NativeLocalFileTransferIssue,
] {
  let reader = match held.val {
    Some(value) => value
    None =>
      match
        @transfer_client.prepare_committed_direct_destination_reader(
          journal, root, request, "output-publication",
        ) {
        Ok(value) => {
          held.val = Some(value)
          value
        }
        Err(issue) => return Err(OutputTransfer(issue))
      }
  }
  reader.pin_reader().map_err(issue => OutputTransfer(issue)).map(_ => reader)
}

///|
fn return_placed_direct_payload_reader(
  held : Ref[@transfer_client.NativeRemoteDestinationMaterialUse?],
) -> Result[Unit, NativeLocalFileTransferIssue] {
  guard held.val is Some(reader) else { return Ok(()) }
  @transfer_client.release_destination_material_use(reader)
  .map_err(issue => OutputTransfer(issue))
  .map(_ => held.val = None)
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

///|
/// Lend the already sealed Store generation as its original manifest frames.
/// The decoder consumes provisional bytes until the Store verifies EOF and
/// digest. An unreturned reader stays with this Work's cleanup.
fn stream_placed_store_output(
  store : @publication_store.Store,
  seal : @publication_store.NativePublicationPayloadInfo,
  transfer : @transfer.RemoteTransferRequest,
  frame_bytes : Int32,
  held : Ref[@publication_store.PayloadReader?],
  emit : (Int32, Bytes) -> Result[Unit, String],
) -> Result[Unit, String] {
  if frame_bytes <= 0 || held.val is Some(_) {
    return Err("placed-output-reader-unavailable")
  }
  let reader = match
    store.open_payload_reader(seal.material_generation_cid, expected_seal=seal) {
    Ok(value) => value
    Err(_) => return Err("placed-output-reader-open")
  }
  held.val = Some(reader)
  for index, length in @transfer.request_chunk_byte_lengths(transfer) {
    let mut remaining = length
    while remaining > 0L {
      let block = Int64::min(remaining, frame_bytes.to_int64()).to_int()
      guard reader.next(block) is Ok({ bytes, eof: false, }) else {
        return Err("placed-output-read-frame")
      }
      match emit(index, bytes) {
        Ok(_) => remaining -= bytes.length().to_int64()
        Err(issue) => return Err(issue)
      }
    }
  }
  guard reader.next(1) is Ok({ eof: true, .. }) else {
    return Err("placed-output-read-extent")
  }
  match reader.finish() {
    Ok(_) => {
      held.val = None
      Ok(())
    }
    Err(_) => Err("placed-output-reader-finish")
  }
}

///|
fn return_placed_store_output_reader(
  held : Ref[@publication_store.PayloadReader?],
) -> Result[Unit, NativeLocalFileTransferIssue] {
  guard held.val is Some(reader) else { return Ok(()) }
  reader.close().map_err(placed_transfer_store_issue).map(_ => held.val = None)
}

///|
/// After the peer has stopped, the same Direct receiver returns any committed
/// or partial destination. No other transfer or Reader is selected.
fn retire_placed_direct_destination(
  journal : @transfer_journal.Journal,
  root : @filesystem.Root,
  transfer : @transfer.RemoteTransferRequest,
) -> Result[Unit, NativeLocalFileTransferIssue] {
  let record = match journal.require(transfer) {
    Ok(value) => value
    Err(@transfer_journal.Physical(@sqlite.NotFound)) => return Ok(())
    Err(issue) => return Err(OutputTransfer(@transfer_client.Durable(issue)))
  }
  if !@transfer.record_is_destination_committed(record) {
    let stopped = match
      @transfer_client.cancel_durable_direct_destination(
        journal, root, transfer,
      ) {
      Ok(value) => value
      Err(issue) => return Err(OutputTransfer(issue))
    }
    if !@transfer.record_is_destination_committed(stopped) {
      return Ok(())
    }
  }
  let receipt = match journal.inspect_destination_receipt(transfer) {
    Ok(Some(value)) => value
    Ok(None) =>
      return Err(OutputTransfer(@transfer_client.ReconciliationRequired))
    Err(issue) => return Err(OutputTransfer(@transfer_client.Durable(issue)))
  }
  match journal.inspect_destination_material(transfer, receipt) {
    Ok(@transfer_journal.DestinationMaterialReleased) => return Ok(())
    Ok(_) => ()
    Err(issue) => return Err(OutputTransfer(@transfer_client.Durable(issue)))
  }
  @transfer_client.recover_durable_direct_destination_cleanup(
    journal,
    root,
    transfer,
    @transfer.destination_receipt_cid(receipt),
  )
  .bind(material => {
    @transfer_client.reclaim_durable_destination_material(material)
  })
  .map(_ => ())
  .map_err(issue => OutputTransfer(issue))
}

///|
/// The Output Plan owns the original returning Transfer and its private
/// Store copy. Neither can be replaced by the committed public Result.
fn retire_placed_output_plan(
  held : Ref[@remote_site.DurableCoordinatorOutputRecord?],
  journal : @transfer_journal.Journal,
  root : @filesystem.Root,
  store : @publication_store.Store,
) -> Result[Unit, NativeLocalFileTransferIssue] {
  guard held.val is Some(original) else { return Ok(()) }
  let transfer = @remote_site.durable_coordinator_output_transfer_request(
    original,
  )
  if @transfer.request_route(transfer) is @transfer.DirectStream {
    match retire_placed_direct_destination(journal, root, transfer) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  store
  .reclaim_private_payload_request(
    @remote_site.durable_coordinator_output_payload_request(original),
  )
  .map_err(placed_transfer_store_issue)
  .map(_ => held.val = None)
}
