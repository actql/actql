///|
fn stage_node_values_terminal_rows(
  write : @node_sqlite.SqliteRecordWriteLoan,
  rows : Array[@publication_host.ClientJournalPhysicalMutation],
) -> Result[Unit, ClientNodePublicationWriteIssue] {
  for row in rows {
    let { namespace_name, key, } = row.target
    if client_node_delivery_stage_row(
        write,
        namespace_name,
        key,
        row.expected_revision,
        row.body,
      )
      is Err(_) {
      return Err(RecordWriteRefused)
    }
  }
  Ok(())
}

///|
#external
type NodeSavedDeliveryReceipt

///|
#external
type NodeSavedDeliveryReply

///|
extern "js" fn node_delivery_receipt(
  receipt : NodeSavedDeliveryReceipt,
) -> NodeSavedDeliveryReply = "(receipt) => ({receipt})"

///|
extern "js" fn node_delivery_refused(
  cause : @node_journal.HostError,
) -> NodeSavedDeliveryReply = "(cause) => ({cause})"

///|
#export_name("clientConfirmNodeSavedDelivery")
pub fn client_confirm_node_saved_delivery(
  write : (
    (NodeSavedDeliveryReceipt) -> Unit,
    (@node_journal.HostError) -> Unit,
  ) -> Unit,
  observe : (
    (NodeSavedDeliveryReceipt) -> Unit,
    (@node_journal.HostError) -> Unit,
  ) -> @js_async.Promise[Unit],
) -> @js_async.Promise[NodeSavedDeliveryReply] {
  @js_async.Promise::from_async(() => {
    let outcome = Ref(None)
    let written = match
      @node_journal.attempt(() => {
        write(receipt => outcome.val = Some(@publication.Committed(receipt)), cause => {
          outcome.val = Some(@publication.Unknown(cause))
        })
      }) {
      Err(cause) => @publication.Refused(cause)
      Ok(_) =>
        match outcome.val {
          Some(value) => value
          None => @publication.Refused(node_payload_unavailable())
        }
    }
    match
      @publication.confirm_publication_store_commit_async(written, () => {
        @node_journal.await_host(
          observe,
          cause => cause,
          node_payload_unavailable(),
        )
      }) {
      Ok(receipt) => node_delivery_receipt(receipt)
      Err(cause) => node_delivery_refused(cause)
    }
  })
}

///|
#export_name("clientStageNodeValuesSdkSuccess")
pub fn client_stage_node_values_sdk_success(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  observed_at : String,
  max_results : Int32,
  read : ClientNodePublicationRead,
  write : @node_sqlite.SqliteRecordWriteLoan,
  hold : (Double) -> Unit,
  current : () -> Bool,
) -> Result[
  (@client_local_run.LocalSDKDeliveryTerminal, String, String),
  ClientNodePublicationWriteIssue,
] {
  let (terminal, rows) = match
    @client_local_run.prepare_local_node_values_sdk_success(
      delivery,
      payload,
      saved,
      account,
      owner,
      view,
      attempt_id,
      observed_at,
      max_results,
      (namespace_name, key, extent) => {
        read.point(namespace_name, key, extent.to_int64())
      },
      () => if current() { Ok(()) } else { Err(PublisherChanged) },
      PublisherChanged,
    ) {
    Ok(value) => value
    Err(issue) => return Err(DeliveryTerminalFailure(issue))
  }
  guard @client_local_run.local_node_values_sdk_success_receipt(terminal)
    is Some(receipt) else {
    return Err(DeliveryTerminalFailure(ChangedOriginal))
  }
  match stage_node_values_terminal_rows(write, rows) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  hold(
    rows.fold(init=0.0, (total, row) => total + row.body.length().to_double()),
  )
  Ok(
    (
      terminal,
      @publication.publication_contract_identity(receipt),
      @publication.publication_contract_json(receipt),
    ),
  )
}

///|
#export_name("clientObserveNodeValuesSdkTerminal")
pub fn client_observe_node_values_sdk_terminal(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  terminal : @client_local_run.LocalSDKDeliveryTerminal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  attempt_id : String,
  max_results : Int32,
  read : ClientNodePublicationRead,
  current : () -> Bool,
) -> Result[
  Unit,
  @client_local_run.LocalSDKDeliveryTerminalIssue[ClientNodePublicationIssue],
] {
  @client_local_run.observe_local_node_values_sdk_terminal(
    delivery,
    payload,
    terminal,
    saved,
    account,
    owner,
    view,
    attempt_id,
    max_results,
    (namespace_name, key, extent) => {
      read.point(namespace_name, key, extent.to_int64())
    },
    () => if current() { Ok(()) } else { Err(PublisherChanged) },
    PublisherChanged,
  )
}

///|
#export_name("clientStageNodeValuesSdkFailure")
pub fn client_stage_node_values_sdk_failure(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload?,
  cancelled : Bool,
  disposition : Int32,
  confirmed : Int32,
  possible_tail : Int32?,
  observed_at : String,
  read : ClientNodePublicationRead,
  write : @node_sqlite.SqliteRecordWriteLoan,
  current : () -> Bool,
) -> Result[
  @client_local_run.LocalSDKDeliveryTerminal,
  ClientNodePublicationWriteIssue,
] {
  let observation : @publication.DeliverySinkFailureObservation = match
    disposition {
    0 if confirmed == 0 && possible_tail is None => NoOffer
    1 if confirmed == 0 && possible_tail is None => OfferNotInvoked
    2 => InvokedOfferFailed(confirmed, possible_tail)
    _ => return Err(DeliveryTerminalFailure(ChangedOriginal))
  }
  let (terminal, rows) = match
    @client_local_run.prepare_local_node_values_sdk_failure(
      delivery,
      payload,
      cancelled,
      observation,
      observed_at,
      (namespace_name, key, extent) => {
        read.point(namespace_name, key, extent.to_int64())
      },
      () => if current() { Ok(()) } else { Err(PublisherChanged) },
      PublisherChanged,
    ) {
    Ok(value) => value
    Err(issue) => return Err(DeliveryTerminalFailure(issue))
  }
  stage_node_values_terminal_rows(write, rows).map(_ => terminal)
}

///|
#export_name("clientObserveNodeValuesSdkFailure")
pub fn client_observe_node_values_sdk_failure(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  terminal : @client_local_run.LocalSDKDeliveryTerminal,
  read : ClientNodePublicationRead,
  current : () -> Bool,
) -> Result[
  Unit,
  @client_local_run.LocalSDKDeliveryTerminalIssue[ClientNodePublicationIssue],
] {
  @client_local_run.observe_local_node_values_sdk_failure(
    delivery,
    terminal,
    (namespace_name, key, extent) => {
      read.point(namespace_name, key, extent.to_int64())
    },
    () => if current() { Ok(()) } else { Err(PublisherChanged) },
    PublisherChanged,
  )
}
