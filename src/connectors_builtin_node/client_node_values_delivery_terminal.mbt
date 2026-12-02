///|
fn stage_node_values_terminal_rows(
  stage : ClientNodeDeliveryStageRows,
  rows : Array[@publication_host.ClientJournalPhysicalMutation],
) -> Result[Unit, @client_local_run.LocalSDKDeliveryTerminalIssue[Int]] {
  let observed = match client_node_delivery_stage_rows(stage, rows) {
    Ok(value) => value
    Err(issue) =>
      return Err(@client_local_run.LocalSDKDeliveryTerminalIssue::Query(issue))
  }
  for i in 0..<rows.length() {
    let expected = rows[i].expected_revision
      .map(revision => revision + 1L)
      .unwrap_or(0L)
    if observed[i] != expected {
      return Err(
        @client_local_run.LocalSDKDeliveryTerminalIssue::ChangedOriginal,
      )
    }
  }
  Ok(())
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
  max_results : Int,
  read : ClientNodeSubmissionPhysicalRead,
  stage : ClientNodeDeliveryStageRows,
  current : () -> Bool,
) -> Result[
  (@client_local_run.LocalSDKDeliveryTerminal, String, String),
  @client_local_run.LocalSDKDeliveryTerminalIssue[Int],
] {
  stage_node_values_sdk_success(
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
        client_node_submission_read_point(
          read,
          namespace_name,
          key,
          extent.to_int64(),
        )
      },
      () => if current() { Ok(()) } else { Err(1) },
      2,
    ),
    stage,
  )
}

///|
#export_name("clientStageNodeValuesSdkSuccessFromOriginal")
pub fn client_stage_node_values_sdk_success_from_original(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload,
  account : @authorization.AdmittedAccountConfiguration,
  attempt_id : String,
  observed_at : String,
  read : ClientNodeSubmissionPhysicalRead,
  stage : ClientNodeDeliveryStageRows,
  current : () -> Bool,
  hold : (Int) -> Unit,
) -> Result[
  (@client_local_run.LocalSDKDeliveryTerminal, String, String),
  @client_local_run.LocalSDKDeliveryTerminalIssue[Int],
] {
  stage_node_values_sdk_success(
    @client_local_run.prepare_local_node_values_sdk_success_from_original(
      delivery,
      payload,
      account,
      attempt_id,
      observed_at,
      (namespace_name, key, extent) => {
        client_node_submission_read_point(
          read,
          namespace_name,
          key,
          extent.to_int64(),
        )
      },
      () => if current() { Ok(()) } else { Err(1) },
      2,
    ),
    stage,
    hold=Some(hold),
  )
}

///|
fn stage_node_values_sdk_success(
  prepared : Result[
    (
      @client_local_run.LocalSDKDeliveryTerminal,
      Array[@publication_host.ClientJournalPhysicalMutation],
    ),
    @client_local_run.LocalSDKDeliveryTerminalIssue[Int],
  ],
  stage : ClientNodeDeliveryStageRows,
  hold? : ((Int) -> Unit)? = None,
) -> Result[
  (@client_local_run.LocalSDKDeliveryTerminal, String, String),
  @client_local_run.LocalSDKDeliveryTerminalIssue[Int],
] {
  let (terminal, rows) = match prepared {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @client_local_run.local_node_values_sdk_success_receipt(terminal)
    is Some(receipt) else {
    return Err(@client_local_run.LocalSDKDeliveryTerminalIssue::ChangedOriginal)
  }
  if hold is Some(hold) {
    // These bodies already belong to the terminal proposal. Fund their
    // retention before lending them to the physical SQLite Write.
    let mut extent = 0L
    for row in rows {
      extent += row.body.length().to_int64()
    }
    guard extent <= 536870911L else {
      return Err(
        @client_local_run.LocalSDKDeliveryTerminalIssue::ChangedOriginal,
      )
    }
    hold(extent.to_int())
  }
  match stage_node_values_terminal_rows(stage, rows) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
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
  max_results : Int,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[Unit, @client_local_run.LocalSDKDeliveryTerminalIssue[Int]] {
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
      client_node_submission_read_point(
        read,
        namespace_name,
        key,
        extent.to_int64(),
      )
    },
    () => if current() { Ok(()) } else { Err(1) },
    2,
  )
}

///|
#export_name("clientStageNodeValuesSdkFailure")
pub fn client_stage_node_values_sdk_failure(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  payload : @client_local_run.LocalNodeValuesSDKPayload?,
  cancelled : Bool,
  disposition : Int,
  confirmed : Int,
  possible_tail : Int?,
  observed_at : String,
  read : ClientNodeSubmissionPhysicalRead,
  stage : ClientNodeDeliveryStageRows,
  current : () -> Bool,
) -> Result[
  @client_local_run.LocalSDKDeliveryTerminal,
  @client_local_run.LocalSDKDeliveryTerminalIssue[Int],
] {
  let observation : @publication.DeliverySinkFailureObservation = match
    disposition {
    0 if confirmed == 0 && possible_tail is None => NoOffer
    1 if confirmed == 0 && possible_tail is None => OfferNotInvoked
    2 => InvokedOfferFailed(confirmed, possible_tail)
    _ => return Err(ChangedOriginal)
  }
  let (terminal, rows) = match
    @client_local_run.prepare_local_node_values_sdk_failure(
      delivery,
      payload,
      cancelled,
      observation,
      observed_at,
      (namespace_name, key, extent) => {
        client_node_submission_read_point(
          read,
          namespace_name,
          key,
          extent.to_int64(),
        )
      },
      () => if current() { Ok(()) } else { Err(1) },
      2,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  stage_node_values_terminal_rows(stage, rows).map(_ => terminal)
}

///|
#export_name("clientObserveNodeValuesSdkFailure")
pub fn client_observe_node_values_sdk_failure(
  delivery : @client_local_run.LocalNodeValuesSDKDelivery,
  terminal : @client_local_run.LocalSDKDeliveryTerminal,
  read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
) -> Result[Unit, @client_local_run.LocalSDKDeliveryTerminalIssue[Int]] {
  @client_local_run.observe_local_node_values_sdk_failure(
    delivery,
    terminal,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(
        read,
        namespace_name,
        key,
        extent.to_int64(),
      )
    },
    () => if current() { Ok(()) } else { Err(1) },
    2,
  )
}
