///|
/// Borrow one authenticated observation. Scope mismatch, transport failure or
/// a missing current producer preserves the unstarted consumer.
pub fn read_resident_retained_consumer_current(
  client : @http.Client,
  observations_url : String,
  route : @host.ClientRetainedTaskRoute,
  challenge : String,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[
  @host.ClientRetainedConsumerCurrent,
  @output.NativeRemoteRetainedTaskInputIssue,
] {
  let consumer = @host.client_retained_task_route_consumer_dispatch(route)
  let suffix = "/outbound/observations"
  guard observations_url.has_prefix("https://") &&
    observations_url.has_suffix(suffix) else {
    return Err(AuthorizationUnavailable)
  }
  let base = observations_url.unsafe_substring(
    start=0,
    end=observations_url.length() - suffix.length(),
  )
  let response = match
    client.request(
      @http.Post,
      base + "/outbound/retained-consumer-current",
      [
        { name: "content-type", value: "application/json", },
        { name: "content-length", value: "2", },
        {
          name: "actql-dispatch-cid",
          value: @remote.dispatch_request_identity(consumer),
        },
        { name: "actql-retained-current-query", value: challenge, },
      ],
      b"{}",
    ) {
    Ok(value) if value.status == 200 => value.body
    _ => return Err(ProducerUnavailable)
  }
  let text = @utf8.decode(response) catch { _ => return Err(Encoding) }
  let payload = @json.parse(text) catch { _ => return Err(Encoding) }
  guard payload is Object(fields) &&
    fields.length() == 2 &&
    fields.get("query") is Some(String(query)) &&
    fields.get("reply") is Some(String(reply)) else {
    return Err(InvalidBinding)
  }
  @host.admit_client_retained_consumer_current_reply(
    route,
    query,
    reply,
    challenge,
    limits.max_chunks,
    limits.max_manifest_bytes,
    limits.max_referenced_bytes,
  ).map_err(_ => @output.ForeignTransfer)
}

///|
/// The placed receiver lends the same dispatch/Transfer pair to the existing
/// retained execution owner. Holding this value creates no reader or claim.
pub struct ResidentPlacedRetainedInput {
  input : @output.NativeRemoteRetainedTaskInput
  current : @output.NativeRemoteRetainedInputCurrent
  route : @host.ClientRetainedTaskRoute
}

///|
/// Restore the exact ordinary consumer from its accepted envelope, the local
/// destination Journal and the original Coordinator's live read. Start and
/// physical borrowing remain separate obligations of the existing executor.
pub fn restore_resident_placed_retained_input(
  dispatch : @remote.RemotePollDispatch,
  admission : ResidentRunAdmission,
  site : @site.ExecutionSite,
  journal : @journal.Journal,
  destination : @transfer_journal.Journal,
  client : @http.Client,
  observations_url : String,
  now : () -> String,
  now_unix_ms : () -> Int64,
  next_challenge : () -> String?,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[ResidentPlacedRetainedInput, ResidentRetainedExecutionFailure] {
  let consumer = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(retained_execution_failed(Host(EnvelopeMissing)))
  }
  let (materials, route) = match
    admit_resident_chain_materials(admission, consumer, body, binding, now()) {
    Ok((materials, Some(route))) => (materials, route)
    Ok(_) => return Err(retained_execution_failed(Input(InvalidBinding)))
    Err(issue) => return Err(retained_execution_failed(Host(Refused(issue))))
  }
  let selected = @remote.dispatch_request_execution_scope(consumer)
  let source = @host.client_retained_task_route_producer_dispatch(route)
  let producer_scope = @remote.dispatch_request_execution_scope(source)
  let generation = @site.site_generation(site)
  guard selected[0] != producer_scope[0] &&
    selected[0] == @site.site_key(site) &&
    selected[1] == generation.to_string() else {
    return Err(retained_execution_failed(Input(StaleSiteGeneration)))
  }
  let producer = @host.prepare_client_placed_retained_input_producer(route, () => {
    guard next_challenge() is Some(challenge) else { return None }
    match
      read_resident_retained_consumer_current(
        client, observations_url, route, challenge, limits,
      ) {
      Ok(current) => Some(current)
      Err(_) => None
    }
  })
  let current = @host.install_client_retained_input_owner_current(
    (key, generation_text, bundle) => {
      if key == selected[0] {
        generation_text == selected[1] &&
        bundle == selected[2] &&
        @site.site_binding_current(site, generation, bundle)
      } else {
        // Producer availability is independently admitted through the live
        // read port above. Its checked scope cannot change for this route.
        (key, generation_text, bundle) ==
        (producer_scope[0], producer_scope[1], producer_scope[2])
      }
    },
    () => @remote.dispatch_request_journal_key(consumer)[0],
    now_unix_ms,
    (_, _) => {
      @resident.check_resident_materials_current(materials, now()) is Ok(_) &&
      journal.cancellation_requested(consumer) is Ok(false)
    },
    destination=Some({
      site_key: selected[0],
      site_generation: generation,
      runtime_bundle_cid: selected[2],
    }),
  )
  let current = @output.install_native_remote_retained_input_owner_current(
    current,
  )
  let transfer = @host.client_retained_task_route_transfer(route)
  let receipt_cid = @transfer.destination_receipt_cid(
    @host.client_retained_task_route_receipt(route),
  )
  let input = match
    @output.restore_native_retained_input_from_destination(
      binding, producer, destination, transfer, receipt_cid, current, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(retained_execution_failed(Input(issue)))
  }
  if @output.native_remote_retained_task_input_destination_use_id(input) !=
    "direct-destination" ||
    !@output.native_remote_retained_task_dispatch_matches(input, consumer) {
    return Err(retained_execution_failed(Input(InvalidBinding)))
  }
  Ok({ input, current, route, })
}
