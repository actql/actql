///|
/// The adopted File producer owns one common Remote runtime on the original
/// Host Journal. The runtime lends the retained output to Transfer.
pub struct NativeLocalFileProducerRuntime {
  priv installation : NativeLocalFileSiteInstallation
  priv producer : NativeLocalFileProducer
  priv live_site : @site.ExecutionSite
  priv journal : @journal.Journal
  priv runtime : @remote_runtime.NativeRemoteRuntime
}

///|
/// The Host takes its Store location and trust only from the producer's adopted
/// originals. The same adopted Site binding and Resident limits create the
/// execution owner. The backend supplies only its physical Store opener.
pub fn NativeLocalFileSiteInstallation::open_adopted_producer_site(
  self : Self,
  ports : @runtime_bundle.NativeRuntimeBundleOpenPorts,
) -> Result[
  (@site.ExecutionSite, @runtime_bundle.NativeRuntimeBundleStore, Int64),
  @runtime_bundle.NativeRuntimeBundleStoreOpenError,
] {
  guard self.site.file_producer
    is Some({ runtime_store: Some(store), .. } as producer) else {
    return Err(RefusedBeforeAcquisition(@runtime_bundle.InvalidConfiguration))
  }
  let binding = producer.binding
  guard @site.create_site(
      binding.site_key,
      binding.site_generation,
      binding.runtime_revision,
      store.max_operations,
      store.max_transfers,
      store.max_bytes,
      store.max_bytes,
    )
    is Some(producer_site) else {
    return Err(RefusedBeforeAcquisition(@runtime_bundle.InvalidConfiguration))
  }
  let target = @bundle.bundle_manifest_projection_fixed(producer.manifest)[4]
  @runtime_bundle.open_runtime_bundle_store_with_trust_and_ports(
    ports,
    self.journal.crypto,
    store.root,
    producer.trust,
    target,
    store.max_bytes,
    @runtime_bundle.RESIDENT_MAX_RUNTIME_BUNDLES,
    @runtime_bundle.RESIDENT_MAX_RUNTIME_BUNDLE_OWNERS,
    store.max_record_bytes,
    existing_catalog_only=true,
  ).map(opened => (producer_site, opened, store.max_record_bytes))
}

///|
pub struct NativeLocalFileProducerOpenFailure {
  issue : @remote_runtime.NativeRemoteRuntimeIssue
  cleanup : (() -> Bool)?
}

///|
/// Acquire the component named by the adopted, signed producer manifest.
/// The Common Host uses one claimant for the existing process holding and
/// dispatch start, so another opening of this Store cannot share either.
pub fn NativeLocalFileSiteInstallation::open_producer_runtime(
  self : Self,
  live_site : @site.ExecutionSite,
  bundles : @runtime_bundle.NativeRuntimeBundleStore,
  observed_process_component_cid : String,
  max_record_bytes : Int64,
  process_component~ : @runtime_bundle.NativeRuntimeProcessComponent,
) -> Result[NativeLocalFileProducerRuntime, NativeLocalFileProducerOpenFailure] {
  guard self.site.file_producer is Some(producer) else {
    return Err({ issue: @remote_runtime.RuntimeUnsupported, cleanup: None, })
  }
  let control = match
    @remote_site.create_site_dispatch_journal(
      live_site, "actql-remote-site/0.1",
    )
    .map_err(issue => @remote_runtime.Protocol(issue))
    .bind(control => {
      producer
      .check_site_control(control)
      .map_err(issue => @remote_runtime.Journal(issue))
      .map(_ => control)
    }) {
    Ok(value) => value
    Err(issue) => return Err({ issue, cleanup: None, })
  }
  let target = @bundle.bundle_manifest_projection_fixed(producer.manifest)[4]
  let process_hold_id = match self.journal.crypto.random_bytes(32) {
    Ok(bytes) => "runtime-process:file-producer:" + @sha.hex_bytes(bytes)
    Err(_) =>
      return Err({
        issue: @remote_runtime.Physical(
          "file-producer-process-hold-unavailable",
        ),
        cleanup: None,
      })
  }
  let release = () => bundles.release(process_hold_id) is Ok(_)
  let active = match
    bundles.acquire_active_component_with_custody(
      observed_process_component_cid,
      target,
      process_hold_id,
      expected_runtime_bundle_cid=producer.binding.runtime_revision,
      process_component~,
    ) {
    Ok(value) => value
    Err(RefusedBeforeHolding(ComponentMismatch)) =>
      return Err({ issue: @remote_runtime.RuntimeUnsupported, cleanup: None, })
    Err(RefusedBeforeHolding(issue)) =>
      return Err({ issue: @remote_runtime.Bundle(issue), cleanup: None, })
    Err(HoldingUnconfirmed(issue)) =>
      return Err({
        issue: @remote_runtime.Bundle(issue),
        cleanup: Some(release),
      })
  }
  let scope = producer.movement.dispatch
  let registration = match
    @remote_runtime.install_native_remote_runtime_borrowed_task_registration(
      live_site,
      active,
      scope.grant_cid,
      scope.evidence_issuer_capability_cid,
    ) {
    Ok(value) => value
    Err(issue) => return Err({ issue, cleanup: Some(release), })
  }
  let journal = match
    @journal.borrow_pinned_site_journal(
      self.host.database,
      max_record_bytes,
      control,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err({
        issue: @remote_runtime.Journal(issue),
        cleanup: Some(release),
      })
  }
  let runtime = match
    @remote_runtime.open_native_remote_runtime(
      journal,
      bundles,
      [registration],
      [producer.budget],
    ) {
    Ok(value) => value
    Err(issue) => {
      ignore(journal.close())
      return Err({ issue, cleanup: Some(release), })
    }
  }
  let owner = { installation: self, producer, live_site, journal, runtime, }
  runtime
  .claim_starts_as(process_hold_id)
  .map(_ => owner)
  .map_err(issue => { issue, cleanup: Some(() => owner.close()), })
}

///|
/// The runtime owns the Site passed to its verified registration at open.
/// Closing the runtime or revoking that Site ends new producer use.
fn NativeLocalFileProducerRuntime::site_current(
  self : Self,
  binding : @remote_site.RemoteRetainedInputDestination,
) -> Bool {
  self.runtime.admission_open() &&
  @site.site_binding_current(
    self.live_site,
    binding.site_generation,
    binding.runtime_bundle_cid,
    key=Some(binding.site_key),
  )
}

///|
fn NativeLocalFileProducerRuntime::observe(
  self : Self,
  request : @remote_site.DispatchRequest,
  receive : NativePlacedFileReceive,
) -> NativePlacedFileObservation? {
  guard self.producer.admits_dispatch(request) &&
    self.journal.observation(request) is Ok(saved) else {
    return None
  }
  let binding = self.producer.binding
  guard @remote_site.prepare_remote_dispatch_status(
      @journal.recovered_site_dispatch_record(saved),
      @journal.recovered_site_dispatch_evidence(saved),
      @journal.recovered_site_dispatch_subject(saved),
      @journal.recovered_site_dispatch_measurement(saved),
      source_observation=@journal.recovered_site_dispatch_source_observation(
        saved,
      ),
    )
    is Ok(status) else {
    return None
  }
  receive(binding.site_key, binding.site_generation, status).to_option()
}

///|
fn NativeLocalFileProducerRuntime::publish(
  self : Self,
  request : @remote_site.DispatchRequest,
  input : @remote_site.RemoteInputBinding,
  prepare : NativePlacedFileProducerOutput,
  receive : NativePlacedFileReceive,
) -> NativePlacedFileObservation? {
  if !self.producer.admits_dispatch(request) {
    return None
  }
  let (definition, task) = @remote_site.dispatch_request_task_scope(request)
  guard @remote_runtime.install_native_remote_task_executor(definition, task, (
      _,
      _,
      _,
    ) => {
      match prepare() {
        Ok(execution) => execution
        Err(_) =>
          @remote_runtime.prepare_native_remote_failure(
            "file-producer-output-unavailable",
            false,
            false,
            true,
            () => true,
          ).unwrap()
      }
    })
    is Ok(executor) else {
    return None
  }
  match self.runtime.start_borrowed_task(request, input, executor, _ => true) {
    Ok(_) => {
      let binding = self.producer.binding
      match self.runtime.current_output_status(request) {
        Ok(status) =>
          receive(binding.site_key, binding.site_generation, status).to_option()
        Err(_) => None
      }
    }
    Err(_) => self.observe(request, receive)
  }
}

///|
fn NativeLocalFileProducerRuntime::plan_transfer(
  self : Self,
  producer : @host.ClientRetainedInputProducer,
  intent : @remote_site.RemoteRetainedInputIntent,
  current : @host.ClientRetainedInputCurrent,
  authority : @host.ClientRetainedTransferAuthority,
) -> Result[@remote_site.RemoteRetainedInputPlan, NativeLocalFileTransferIssue] {
  @resident.plan_resident_retained_input_transfer(
    self.runtime,
    producer,
    intent,
    current,
    self.live_site,
    live_destination_limits=Some({
      max_chunks: authority.max_chunks,
      max_manifest_bytes: authority.max_manifest_bytes,
      max_referenced_bytes: authority.max_referenced_bytes,
    }),
  ).map_err(issue => {
    match issue {
      @resident.Input(cause) => RetainedInput(cause)
      @resident.ForeignProducer => RetainedInput(@host.ForeignTransfer)
      @resident.Output(_) => RetainedInput(@host.ProducerUnavailable)
      _ => TransferUnavailable
    }
  })
}

///|
pub fn NativeLocalFileProducerRuntime::close(self : Self) -> Bool {
  self.runtime.close() is Ok(_) && self.journal.close_checked() is Ok(_)
}

///|
/// The File producer sends through the same Direct protocol as a Resident.
/// Its source and its durable sender row belong to the original Host.
priv struct NativePlacedFileForwardTransfer {
  journal : @transfer_journal.Journal
  origin : String
  exchange : @transfer_client.NativeDirectTransferHttpExchange
  request : @transfer.RemoteTransferRequest
  current : () -> Bool
  returned : Ref[Bool]
  file : NativeLocalFileRun
  mut stopping : Bool
}

///|
fn NativePlacedFileForwardTransfer::require_current(self : Self) -> Bool {
  !self.stopping && (self.current)()
}

///|
async fn NativePlacedFileForwardTransfer::stop(self : Self) -> Bool noraise {
  match self.journal.require(self.request) {
    Err(@transfer_journal.Physical(@sqlite.NotFound)) => return true
    Err(_) => return false
    Ok(record) => {
      if @transfer.record_is_destination_committed(record) ||
        @transfer.direct_transfer_cleanup_confirmed(record) {
        return true
      }
      if @transfer.direct_transfer_progress(record)
        is @transfer.DirectTransferSourceSettled {
        match
          @transfer_client.reconcile_settled_direct_destination_receipt_cooperative(
            self.journal,
            self.exchange,
            self.origin,
            record,
            () => true,
          ) {
          Ok(_) => return true
          Err(@transfer_client.Rejected(404)) => ()
          Err(_) => return false
        }
      }
    }
  }
  @transfer_client.cancel_durable_direct_transfer_cooperative(
    self.journal,
    self.exchange,
    self.origin,
    self.request,
  )
  is Ok(_)
}

///|
fn NativePlacedFileForwardTransfer::retain_stop(
  self : Self,
  return_source : async () -> Bool noraise,
) -> Bool {
  self.file.retain_placed_transfer_cleanup(async fn() noraise {
    self.stopping = true
    if self.returned.val {
      return true
    }
    if !return_source() {
      return false
    }
    self.returned.val = self.stop()
    self.returned.val
  })
}

///|
fn[T] NativePlacedFileForwardTransfer::observe(
  self : Self,
  receive : (@transfer.RemoteTransferDestinationReceipt) -> Result[
    T,
    NativeLocalFileTransferIssue,
  ],
) -> NativePlacedFileTransferProgress[T] {
  TransferWaiting(async fn() noraise {
    if !self.require_current() {
      return Err(Placement(@local.TaskNotCurrent))
    }
    let record = match self.journal.require(self.request) {
      Ok(value) => value
      Err(issue) => return Err(OutputTransfer(@transfer_client.Durable(issue)))
    }
    let confirmed = @transfer_client.reconcile_settled_direct_destination_receipt_cooperative(
      self.journal,
      self.exchange,
      self.origin,
      record,
      () => self.require_current(),
      require_live=true,
    )
    match confirmed {
      Ok((_, receipt)) => {
        self.returned.val = true
        self.file.confirm_placed_transfer_return()
        receive(receipt).map(value => Some(value))
      }
      Err(@transfer_client.Physical(_) | @transfer_client.Rejected(404)) =>
        Ok(None)
      Err(issue) => Err(OutputTransfer(issue))
    }
  })
}

///|
async fn[T] NativePlacedFileForwardTransfer::advance(
  self : Self,
  producer : NativeLocalFileProducerRuntime,
  dispatch : @remote_site.DispatchRequest,
  charge : (Int64) -> Result[Unit, @resources.LedgerIssue],
  receive : (@transfer.RemoteTransferDestinationReceipt) -> Result[
    T,
    NativeLocalFileTransferIssue,
  ],
) -> Result[NativePlacedFileTransferProgress[T], NativeLocalFileTransferIssue] noraise {
  match self.journal.require(self.request) {
    Ok(record) =>
      match @transfer.direct_transfer_progress(record) {
        @transfer.DirectTransferSourceSettled
        | @transfer.DirectTransferCommitted => return Ok(self.observe(receive))
        _ => return Err(OutputTransfer(@transfer_client.ReconciliationRequired))
      }
    Err(@transfer_journal.Physical(@sqlite.NotFound)) => ()
    Err(issue) => return Err(OutputTransfer(@transfer_client.Durable(issue)))
  }
  let completion = match producer.runtime.observed_completion(dispatch) {
    Ok(value) => value
    Err(_) => return Err(RetainedInput(@host.ProducerUnavailable))
  }
  let source = match
    @remote_output.open_native_remote_observed_transfer_source(
      producer.runtime,
      producer.journal,
      dispatch,
      completion,
      self.request,
      @transfer.destination_read_window_limit,
      require_current=() => self.require_current(),
    ) {
    Ok(value) => value
    Err(@remote_output.Transfer(issue)) => return Err(OutputTransfer(issue))
    Err(_) => return Err(RetainedInput(@host.ProducerUnavailable))
  }
  self.returned.val = false
  let charge_issue = Ref(None)
  let sent = @async.protect_from_cancel(async fn() {
    @transfer_client.send_durable_direct_transfer_from_source_cooperative(
      self.journal,
      self.origin,
      self.request,
      source,
      self.exchange,
      () => self.require_current(),
      before_chunk=bytes => {
        match charge(bytes) {
          Ok(_) => Ok(())
          Err(issue) => {
            charge_issue.val = Some(issue)
            Err(@transfer_client.Physical(@http.CapacityExceeded))
          }
        }
      },
    )
  }) catch {
    _ => {
      ignore(
        self.retain_stop(() => {
          @transfer_client.return_transfer_chunk_source(source)
        }),
      )
      return Err(TransferUnavailable)
    }
  }
  match sent {
    Ok(_) => {
      self.returned.val = true
      // The receiver's active custody is observed before issuing Compute.
      match
        @transfer_client.observe_direct_destination_material_cooperative(
          self.exchange,
          self.origin,
          self.request,
          () => self.require_current(),
        ) {
        Ok((receipt, false)) =>
          receive(receipt).map(value => TransferReceived(value))
        Ok((_, true)) => Err(RetainedInput(@host.ForeignTransfer))
        Err(@transfer_client.Physical(_) | @transfer_client.Rejected(404)) =>
          Ok(self.observe(receive))
        Err(issue) => Err(OutputTransfer(issue))
      }
    }
    Err(failure) => {
      let issue = @transfer_client.transfer_send_failure_issue(failure)
      if !self.retain_stop(async fn() noraise {
          !@transfer_client.transfer_send_failure_cleanup_pending(failure) ||
          @transfer_client.retry_transfer_send_failure_cleanup_cooperative(
            failure,
          )
        }) {
        return Err(TransferUnavailable)
      }
      if issue is @transfer_client.ReconciliationRequired {
        return Ok(self.observe(receive))
      }
      if charge_issue.val is Some(limit) {
        Err(Physical(limit))
      } else {
        Err(OutputTransfer(issue))
      }
    }
  }
}
