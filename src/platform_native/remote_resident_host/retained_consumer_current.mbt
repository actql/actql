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
  dispatch : @remote.RemotePollDispatch
  materials : @host.ClientRunMaterials
  input : @output.NativeRemoteRetainedTaskInput
  current : @output.NativeRemoteRetainedInputCurrent
  observe_current : () -> @host.ClientRetainedConsumerCurrent?
  borrowed_current : Ref[@host.ClientRetainedConsumerCurrent?]
  route : @host.ClientRetainedTaskRoute
  journal : @transfer_journal.Journal
  root : @filesystem.Root
  mut cleanup : @transfer_client.NativeRemoteDestinationMaterialUse?
}

///|
fn resident_placed_retained_route(
  admission : ResidentRunAdmission,
  consumer : @remote.DispatchRequest,
  materials_body : String,
  binding : @remote.RemoteInputBinding,
  now : String,
) -> Result[
  (@host.ClientRunMaterials, @host.ClientRetainedTaskRoute)?,
  @resident.ResidentDispatchRefusal,
] {
  match
    admit_resident_chain_materials(
      admission, consumer, materials_body, binding, now,
    ) {
    Ok((materials, Some(route))) => {
      let producer = @host.client_retained_task_route_producer_dispatch(route)
      if @remote.dispatch_request_execution_scope(producer)[0] !=
        @remote.dispatch_request_execution_scope(consumer)[0] {
        Ok(Some((materials, route)))
      } else {
        Ok(None)
      }
    }
    Ok(_) => Ok(None)
    Err(issue) => Err(issue)
  }
}

///|
/// The exact accepted envelope selects the same ordinary holder. Rebuild its
/// current input before the borrow or any attempt to claim a start.
pub fn prepare_resident_placed_consumer_from_attempt(
  attempt : String,
  admission : ResidentRunAdmission,
  site : @site.ExecutionSite,
  journal : @journal.Journal,
  destination : @transfer_journal.Journal,
  root : @filesystem.Root,
  client : @http.Client,
  observations_url : String,
  now : () -> String,
  now_unix_ms : () -> Int64,
  next_challenge : () -> String?,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[ResidentRetainedConsumer?, ResidentRetainedExecutionFailure] {
  let envelope = match journal.dispatch_envelope(attempt) {
    Ok(Some(value)) => value
    Ok(None) => return Err(retained_execution_failed(Host(EnvelopeMissing)))
    Err(issue) => return Err(retained_execution_failed(Host(Journal(issue))))
  }
  guard @remote.admit_remote_poll_dispatch_json(envelope) is Ok(dispatch) &&
    @remote.remote_poll_dispatch_run_materials(dispatch) is Some(body) else {
    return Err(retained_execution_failed(Host(EnvelopeMissing)))
  }
  let consumer = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  let (materials, route) = match
    resident_placed_retained_route(admission, consumer, body, binding, now()) {
    Ok(Some(value)) => value
    // Other dispatch families still use their existing owner. Its admission
    // decides the resulting refusal; a placed input never becomes a Source.
    Ok(None) | Err(_) => return Ok(None)
  }
  let placed = match
    restore_resident_placed_retained_input(
      dispatch, materials, route, site, journal, destination, root, client, observations_url,
      now, now_unix_ms, next_challenge, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_resident_placed_retained_consumer(placed, limits).map(value => {
    Some(value)
  })
}

///|
/// Restore the exact ordinary consumer from its accepted envelope, the local
/// destination Journal and the original Coordinator's live read. Start and
/// physical borrowing remain separate obligations of the existing executor.
fn restore_resident_placed_retained_input(
  dispatch : @remote.RemotePollDispatch,
  materials : @host.ClientRunMaterials,
  route : @host.ClientRetainedTaskRoute,
  site : @site.ExecutionSite,
  journal : @journal.Journal,
  destination : @transfer_journal.Journal,
  root : @filesystem.Root,
  client : @http.Client,
  observations_url : String,
  now : () -> String,
  now_unix_ms : () -> Int64,
  next_challenge : () -> String?,
  limits : @output.NativeRemoteStandardTransferBindingLimits,
) -> Result[ResidentPlacedRetainedInput, ResidentRetainedExecutionFailure] {
  let consumer = @remote.remote_poll_dispatch_request(dispatch)
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  let selected = @remote.dispatch_request_execution_scope(consumer)
  let source = @host.client_retained_task_route_producer_dispatch(route)
  let producer_scope = @remote.dispatch_request_execution_scope(source)
  let generation = @site.site_generation(site)
  guard selected[0] != producer_scope[0] &&
    selected[0] == @site.site_key(site) &&
    selected[1] == generation.to_string() else {
    return Err(retained_execution_failed(Input(StaleSiteGeneration)))
  }
  let observe_current = () => {
    guard next_challenge() is Some(challenge) else { return None }
    match
      read_resident_retained_consumer_current(
        client, observations_url, route, challenge, limits,
      ) {
      Ok(current) => Some(current)
      Err(_) => None
    }
  }
  let borrowed_current = Ref(None)
  let producer = @host.prepare_client_placed_retained_input_producer(route, () => {
    match borrowed_current.val {
      Some(observed) => Some(observed)
      None => observe_current()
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
  Ok({
    dispatch,
    materials,
    input,
    current,
    observe_current,
    borrowed_current,
    route,
    journal: destination,
    root,
    cleanup: None,
  })
}

///|
/// Borrow the current observation for this synchronous task. Its existing
/// checks still validate the local reader and cancellation. Refresh after
/// the physical input read so a change during acquisition stops Compute.
fn ResidentPlacedRetainedInput::open_current_compute(
  self : ResidentPlacedRetainedInput,
  open : () -> Result[
    ResidentSourceCompute,
    (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
  ],
) -> Result[
  ResidentSourceCompute,
  (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
] {
  let refused = (cleanup : () -> Bool) => {
    let failure = @output.prepare_native_remote_standard_input_failure(
      "placed-input-current-unavailable", cleanup,
    ).unwrap()
    Err(
      (
        ResidentSourceComputeIssue::RetainedInput(Input(ProducerUnavailable)),
        failure,
      ),
    )
  }
  guard self.borrowed_current.val is None &&
    (self.observe_current)() is Some(current) else {
    return refused(() => true)
  }
  self.borrowed_current.val = Some(current)
  match open() {
    Ok(owner) =>
      match (self.observe_current)() {
        Some(fresh) => {
          self.borrowed_current.val = Some(fresh)
          Ok(owner)
        }
        None => {
          self.borrowed_current.val = None
          refused(() => owner.close())
        }
      }
    Err(issue) => {
      self.borrowed_current.val = None
      Err(issue)
    }
  }
}

///|
/// The producer or placement can change during Compute and export. End the
/// borrow and take a fresh observation before handing output to settlement.
fn ResidentPlacedRetainedInput::confirm_current_output(
  self : ResidentPlacedRetainedInput,
) -> Bool {
  self.borrowed_current.val = None
  (self.observe_current)() is Some(_)
}

///|
/// Hold the destination's original receipt through execution and return its
/// direct allocation only after the existing consumer has returned its reader.
fn ResidentPlacedRetainedInput::retire(
  self : ResidentPlacedRetainedInput,
) -> Bool {
  if self.cleanup is None {
    self.cleanup = match
      @transfer_client.recover_durable_direct_destination_cleanup(
        self.journal,
        self.root,
        @host.client_retained_task_route_transfer(self.route),
        @transfer.destination_receipt_cid(
          @host.client_retained_task_route_receipt(self.route),
        ),
      ) {
      Ok(owner) => Some(owner)
      Err(_) => return false
    }
  }
  @transfer_client.reclaim_durable_destination_material(self.cleanup.unwrap())
  is Ok(_)
}
