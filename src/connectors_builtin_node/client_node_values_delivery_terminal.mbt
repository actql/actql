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
#export_name("clientDriveNodeSavedDelivery")
pub fn client_drive_node_saved_delivery(
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  transport : NodeSavedPayloadIO,
  finish : () -> @js_async.Promise[Unit],
  observed_at : () -> String,
  reader_returned : () -> Bool,
  fail : (@node_journal.HostError) -> Unit,
  write : (
    String,
    (NodeSavedDeliveryReceipt) -> Unit,
    (@node_journal.HostError) -> Unit,
  ) -> Unit,
  observe : () -> NodeSavedDeliveryReceipt,
) -> @js_async.Promise[NodeSavedDeliveryReply] {
  @js_async.Promise::from_async(() => {
    let result = @publication.complete_result_delivery_transfer(
      () => drive_node_saved_payload(payload, transport),
      _ => {
        @node_journal.await_action(
          finish,
          cause => cause,
          node_payload_unavailable(),
        )
      },
      _ => @node_journal.attempt(observed_at),
      cause => {
        match
          @node_journal.attempt(() => if reader_returned() { fail(cause) }) {
          Ok(_) => cause
          Err(failure) => failure
        }
      },
      (at, _) => {
        let outcome = Ref(None)
        let written = match
          @node_journal.attempt(() => {
            write(
              at,
              receipt => outcome.val = Some(@publication.Committed(receipt)),
              cause => outcome.val = Some(@publication.Unknown(cause)),
            )
          }) {
          Err(cause) => @publication.Refused(cause)
          Ok(_) =>
            outcome.val.unwrap_or(
              @publication.Refused(node_payload_unavailable()),
            )
        }
        @publication.confirm_publication_store_commit_async(written, () => {
          @node_journal.attempt(observe)
        })
      },
    )
    match result {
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
  observed_at : String,
  write : @node_sqlite.SqliteRecordWriteLoan,
  hold : (Double) -> Unit,
) -> Result[
  (@client_local_run.LocalSDKDeliveryTerminal, String, String),
  ClientNodePublicationWriteIssue,
] {
  let (terminal, rows) = match
    @client_local_run.prepare_local_node_values_sdk_success(
      delivery, payload, observed_at,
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
  read : ClientNodePublicationRead,
) -> Result[
  Unit,
  @client_local_run.LocalSDKDeliveryTerminalIssue[ClientNodePublicationIssue],
] {
  @client_local_run.observe_local_node_values_sdk_terminal(
    delivery,
    payload,
    terminal,
    (namespace_name, key, extent) => {
      read.point(namespace_name, key, extent.to_int64())
    },
  )
}

///|
priv enum NodeDeliveryFailureRecord {
  FailureRecordWrite
  FailureRecordObservation(ClientNodePublicationWriteIssue)
  FailureRecordComplete
}

///|
#export_name("clientRecordNodeValuesSdkFailure")
pub fn client_record_node_values_sdk_failure(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload?,
  cancelled : Bool,
  disposition : Int32,
  confirmed : Int32,
  possible_tail : Int32?,
  observed_at : String,
  write : ((@node_sqlite.SqliteRecordWriteLoan) -> Unit) -> @node_sqlite.NodeSqliteWriteOutcome,
  read : ((ClientNodePublicationRead) -> Unit) -> Unit,
  retain_cleanup : (() -> Bool, () -> Bool) -> Unit,
) -> Result[Unit, ClientNodePublicationWriteIssue] {
  let observation : @publication.DeliverySinkFailureObservation = match
    disposition {
    0 if confirmed == 0 && possible_tail is None => NoOffer
    1 if confirmed == 0 && possible_tail is None => OfferNotInvoked
    2 => InvokedOfferFailed(confirmed, possible_tail)
    _ => return Err(DeliveryTerminalFailure(ChangedOriginal))
  }
  let (terminal, rows) = match
    @client_local_run.prepare_local_node_values_sdk_failure(
      delivery, payload, cancelled, observation, observed_at,
    ) {
    Ok(value) => value
    Err(issue) => return Err(DeliveryTerminalFailure(issue))
  }
  let phase = Ref(FailureRecordWrite)
  let stage = loan => {
    if stage_node_values_terminal_rows(loan, rows) is Err(issue) {
      @node_journal.abort_write(client_node_publication_write_error(issue))
    }
  }
  let confirm = () => {
    @node_journal.attempt(() => {
      read(loan => {
        if @client_local_run.observe_local_node_values_sdk_failure(
            delivery,
            terminal,
            (scope, key, extent) => loan.point(scope, key, extent.to_int64()),
          )
          is Err(issue) {
          @node_journal.abort_write(
            client_node_publication_write_error(DeliveryTerminalFailure(issue)),
          )
        }
      })
    }).map_err(cause => HostFailure(cause))
  }
  let reconcile = primary => {
    @publication.confirm_publication_store_commit(
      @publication.Unknown(primary),
      confirm_attempt=Some(confirm),
    )
  }
  let record = () => {
    let result = match phase.val {
      FailureRecordComplete => Ok(())
      FailureRecordObservation(primary) => reconcile(primary)
      FailureRecordWrite =>
        @node_journal.attempt(() => write(stage))
        .map_err(cause => HostFailure(cause))
        .bind(written => {
          match written {
            @node_sqlite.ScopeCommitted => Ok(())
            @node_sqlite.ScopeWriteRefused(cause) => Err(SqliteFailure(cause))
            @node_sqlite.ScopeCommitUnknown(cause) => {
              let primary = SqliteFailure(cause)
              phase.val = FailureRecordObservation(primary)
              reconcile(primary)
            }
          }
        })
    }
    if result is Ok(_) {
      phase.val = FailureRecordComplete
    }
    result
  }
  let result = record()
  if result is Err(_) {
    let pending = () => !(phase.val is FailureRecordComplete)
    retain_cleanup(pending, () => {
      ignore(record())
      pending()
    })
  }
  result
}
