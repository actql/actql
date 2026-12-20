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
/// Install the actual active Site supplied by the runtime owner. The original
/// Host Read chose the Site and its grants before these handles were lent.
pub fn NativeLocalFileSiteInstallation::open_producer_runtime(
  self : Self,
  live_site : @site.ExecutionSite,
  bundles : @runtime_bundle.NativeRuntimeBundleStore,
  active : @runtime_bundle.NativeActiveRuntimeBinding,
  max_record_bytes : Int64,
) -> Result[
  NativeLocalFileProducerRuntime,
  @remote_runtime.NativeRemoteRuntimeIssue,
] {
  guard self.site.file_producer is Some(producer) &&
    @runtime_bundle.native_active_runtime_bundle_cid(active) ==
    producer.binding.runtime_revision else {
    return Err(@remote_runtime.RuntimeUnsupported)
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
    Err(issue) => return Err(issue)
  }
  let control = match
    @remote_site.create_site_dispatch_journal(
      live_site, "actql-remote-site/0.1",
    ) {
    Ok(value) => value
    Err(issue) => return Err(@remote_runtime.Protocol(issue))
  }
  let journal = match
    self.borrow_producer_site_journal(control, max_record_bytes) {
    Ok(value) => value
    Err(issue) => return Err(@remote_runtime.Journal(issue))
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
      // A failed runtime open has not taken the process hold. This borrowed
      // view has no connection to close on behalf of the Host.
      ignore(journal.close())
      return Err(issue)
    }
  }
  runtime
  .claim_starts_as(
    @runtime_bundle.native_active_runtime_process_hold_id(active),
  )
  .map(_ => { installation: self, producer, live_site, journal, runtime, })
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
