///|
/// The installed Direct Transfer client and the original producer Site Journal
/// are borrowed from the holder. This sender never opens a destination Root.
pub struct ResidentRetainedDirectDelivery {
  producer_journal : @journal.Journal
  client : @http.Client
  origin : String
  mut failed_send : @transfer_client.NativeRemoteTransferSendFailure?
}

///|
pub fn borrow_resident_retained_direct_delivery(
  producer_journal : @journal.Journal,
  client : @http.Client,
  origin : String,
) -> ResidentRetainedDirectDelivery {
  { producer_journal, client, origin, failed_send: None, }
}

///|
fn ResidentRetainedDirectDelivery::finish_failed_send(
  self : ResidentRetainedDirectDelivery,
) -> Result[Unit, ResidentRetainedTransferIssue] {
  if self.failed_send is Some(failure) {
    if @transfer_client.transfer_send_failure_cleanup_pending(failure) &&
      !@transfer_client.retry_transfer_send_failure_cleanup(failure) {
      return Err(CleanupPending)
    }
    self.failed_send = None
  }
  Ok(())
}

///|
fn ResidentRetainedTransfer::read_direct_delivery_receipt(
  self : ResidentRetainedTransfer,
  delivery : ResidentRetainedDirectDelivery,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt,
  ResidentRetainedTransferIssue,
] {
  @transfer_client.read_direct_destination_receipt(
    delivery.client,
    delivery.origin,
    self.request,
  ).map_err(issue => Destination(issue))
}

///|
fn ResidentRetainedTransfer::advance_direct_delivery(
  self : ResidentRetainedTransfer,
  delivery : ResidentRetainedDirectDelivery,
) -> Result[Bool, ResidentRetainedTransferIssue] {
  match delivery.finish_failed_send() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.journal.require(self.request) {
    Ok(record) => {
      let progress = @transfer.direct_transfer_progress(record)
      if progress == @transfer.DirectTransferSourceSettled ||
        progress == @transfer.DirectTransferCommitted {
        match
          @transfer_client.reconcile_settled_direct_destination_receipt(
            self.journal,
            delivery.client,
            delivery.origin,
            record,
          ) {
          Ok((record, receipt)) =>
            return self.complete_direct_delivery(record, receipt)
          // The stopped sender may have persisted before the first commit
          // request. Resume the same uploaded occurrence without copying.
          Err(@transfer_client.Rejected(404)) if progress ==
            @transfer.DirectTransferSourceSettled => ()
          Err(issue) => return Err(Destination(issue))
        }
      }
    }
    Err(@transfer_journal.Physical(@sqlite.NotFound)) => ()
    Err(issue) => return Err(Journal(issue))
  }
  let completion = match self.runtime.observed_completion(self.dispatch) {
    Ok(value) => value
    Err(issue) => return Err(Output(issue))
  }
  let record = match
    @output.send_native_remote_observed_output_direct(
      self.runtime,
      delivery.producer_journal,
      delivery.client,
      self.journal,
      delivery.origin,
      self.dispatch,
      completion,
      self.request,
      self.max_chunk_bytes,
      require_current=() => self.require_current() is Ok(_),
    ) {
    Ok(value) => value
    Err(@output.TransferSend(failure)) => {
      delivery.failed_send = Some(failure)
      return Err(
        Destination(@transfer_client.transfer_send_failure_issue(failure)),
      )
    }
    Err(issue) => return Err(Sender(issue))
  }
  let receipt = match self.read_direct_delivery_receipt(delivery) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.complete_direct_delivery(record, receipt)
}

///|
fn ResidentRetainedTransfer::complete_direct_delivery(
  self : ResidentRetainedTransfer,
  record : @transfer.RemoteTransferRecord,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Result[Bool, ResidentRetainedTransferIssue] {
  match self.require_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.source_finished = true
  self.remember_destination_receipt(record, receipt).map(_ => true)
}

///|
fn ResidentRetainedTransfer::close_direct_delivery(
  self : ResidentRetainedTransfer,
  delivery : ResidentRetainedDirectDelivery,
) -> Result[Unit, ResidentRetainedTransferIssue] {
  match delivery.finish_failed_send() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match self.journal.require(self.request) {
    Ok(record) =>
      if @transfer.record_is_destination_committed(record) ||
        @transfer.direct_transfer_cleanup_confirmed(record) {
        // Only the receiver's material owner can reclaim a committed copy.
        Ok(())
      } else {
        if @transfer.direct_transfer_progress(record) ==
          @transfer.DirectTransferSourceSettled {
          match
            @transfer_client.reconcile_settled_direct_destination_receipt(
              self.journal,
              delivery.client,
              delivery.origin,
              record,
            ) {
            Ok(_) => return Ok(())
            Err(@transfer_client.Rejected(404)) => ()
            Err(issue) => return Err(Destination(issue))
          }
        }
        @transfer_client.cancel_durable_direct_transfer(
          self.journal,
          delivery.client,
          delivery.origin,
          self.request,
        )
        .map(_ => ())
        .map_err(issue => Destination(issue))
      }
    Err(@transfer_journal.Physical(@sqlite.NotFound)) => Ok(())
    Err(issue) => Err(Journal(issue))
  }
}
