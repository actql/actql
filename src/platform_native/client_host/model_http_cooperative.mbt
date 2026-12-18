///|
pub(all) struct NativeModelCooperativeHttpObservation {
  entered : Bool
  receipt : @connector_io.Receipt?
  transport_eof : Bool
  stop_pending : (async () -> Bool noraise)?
}

///|
/// Ports prepare transport and report the original invocation and stop
/// observations. The Work owns the Entry gate, receipt and Store changes.
pub type NativeModelCooperativeHttp = async (
  @model.ModelOriginalHttpUse,
  @filesystem.PrivateFileProjection,
  NativeModelCooperativeHttpPolicy,
  Bytes,
  () -> Bool,
) -> NativeModelCooperativeHttpObservation noraise

///|
priv enum NativeModelCooperativeIo {
  NotStarted
  Waiting
  Stopping
  StopPending(async () -> Bool noraise)
  Stopped
}

///|
priv struct NativeModelCooperativeCall {
  plan : NativeClientModelHttpPlan
  registration : @host.ClientModelRawCaptureRegistration
  credential : @filesystem.PrivateFileProjection
  port : NativeModelCooperativeHttp
  mut call : @model.ModelPhysicalCall?
  mut entry : @model.ModelCallEntry?
  mut io : NativeModelCooperativeIo
  mut cancelled : Bool
  mut outcome : @model.ModelPhysicalCallPoll?
  mut interrupted_response : Bool
  mut raw : NativeClientModelRawCapture?
}

///|
fn prepare_cooperative_model_http_call(
  plan : NativeClientModelHttpPlan,
  registration : @host.ClientModelRawCaptureRegistration,
  port : NativeModelCooperativeHttp,
  configuration : NativeModelHttpConfiguration,
) -> Result[NativeModelCooperativeCall, NativeClientModelHttpIssue] {
  let installation = plan.installation
  guard !plan.attempted else { return Err(ForeignOriginal) }
  let credential = match
    installation.capture.restore_cooperative_model_credential(configuration) {
    Ok(projection) => projection
    Err(issue) => return Err(issue)
  }
  let maximum = @environment.model_response_profile_limits(
    installation.response,
  ).response_bytes.to_int64()
  guard installation.capture.original_resources is Some(resources) &&
    resources.read.physical_copy_buffer_extent(maximum) is Some(block) &&
    @execution.preparation_representation_cost({
      // Keep the original Entry option and interruption flag through stop.
      // A partial receipt uses the same response body buffer as a full one.
      record_headers: 15L,
      reference_slots: 38L,
      scalar_words: 17L,
      owned_utf16_units: 0L,
      owned_wire_bytes: maximum + 1L,
    })
    is Some(copy) else {
    return Err(Original(ConfigurationLimit))
  }
  installation.capture
  .fund_model_http_material_in_original_read(copy, block)
  .map(_ => {
    let call : NativeModelCooperativeCall = {
      plan,
      registration,
      credential,
      port,
      call: None,
      entry: None,
      io: NotStarted,
      cancelled: false,
      outcome: None,
      interrupted_response: false,
      raw: None,
    }
    plan.attempted = true
    plan.start = Some(entry => call.register(entry))
    call
  })
}

///|
fn NativeModelCooperativeCall::register(
  self : Self,
  entry : @model.ModelCallEntry,
) -> @model.ModelPhysicalCall? {
  let call = @model.register_model_physical_call_for_request(
    entry,
    self.plan.request,
    () => {
      let outcome = if self.cancelled && self.io is NotStarted {
        cooperative_model_http_rejected(@model.Cancelled)
      } else {
        self.outcome.unwrap_or(@model.PhysicalPending)
      }
      guard self.call is Some(original) else { return outcome }
      if self.stopped() {
        @model.PhysicalIoQuiescent(original, outcome)
      } else {
        @model.PhysicalIoPending(original, outcome)
      }
    },
    () => self.cancelled = true,
    _ => self.stopped(),
  )
  self.call = call
  self.entry = call.map(_ => entry)
  call
}

///|
fn NativeModelCooperativeCall::stopped(self : Self) -> Bool {
  self.io is Stopped || (self.cancelled && self.io is NotStarted)
}

///|
fn cooperative_model_http_rejected(
  failure : @model.ModelProviderFailure,
) -> @model.ModelPhysicalCallPoll {
  @model.PhysicalRejected(failure, { input_tokens: None, output_tokens: None, })
}

///|
/// Select only a Call already issued by the original Core task. No second
/// acquisition, execution loop or Journal transaction is started by the port.
pub fn NativeClientMockModelWork::wait_cooperative_model_http(
  self : Self,
  operation : NativeLocalStoreOperation,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[@local.LocalScheduledModelStep, @local.LocalValuesExecutionIssue] {
  guard self.provider_role is PortableHttp(http) else {
    return Err(model_issue(ForeignOriginal))
  }
  for saved in http.cooperative_calls {
    guard saved is Some(call) && call.call is Some(_) && !call.stopped() else {
      continue
    }
    return Ok(
      @local.ModelAwaitIo(async fn() noraise {
        self.drive_cooperative_model_http(
          operation, call, model_issue, operation_issue,
        )
      }),
    )
  }
  Err(model_issue(ForeignOriginal))
}

///|
async fn NativeClientMockModelWork::drive_cooperative_model_http(
  self : Self,
  operation : NativeLocalStoreOperation,
  call : NativeModelCooperativeCall,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[Unit, @local.LocalValuesExecutionIssue] noraise {
  if call.io is StopPending(_) {
    if call.confirm_stop() {
      return Ok(())
    }
    return Err(model_issue(CleanupPending))
  }
  guard call.io is NotStarted && !call.cancelled && call.call is Some(original) else {
    return Err(model_issue(ForeignOriginal))
  }
  let (physical, ca) = match
    self.with_scheduled_model_original_read(
      operation,
      () => {
        self
        .observe_model_step_in_original_read(physical=true)
        .bind(_ => {
          self.with_observed_step(_ => {
            @model.prepare_model_original_http_use(
              original,
              call.plan.original,
              call.registration,
            ).map_err(cooperative_model_dispatch_issue)
          })
        })
        .map_err(model_issue)
        .map(physical => {
          let ca = self.capture.read_model_http_ca_in_original_read(
            call.plan.installation.run_policy.ca_path,
            stop => call.io = StopPending(() => stop()),
          )
          if ca is Err(_) {
            if call.io is NotStarted {
              call.io = Stopped
            }
            call.outcome = Some(
              cooperative_model_http_rejected(@model.ProviderError),
            )
          }
          (physical, ca)
        })
      },
      operation_issue,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ca = match ca {
    Ok(value) => value
    Err(issue) => return Err(model_issue(Transport(issue)))
  }
  guard self.waiting_cooperative_model_http_policy(operation, physical)
    is Some(policy) else {
    return Err(model_issue(ForeignOriginal))
  }
  call.io = Waiting
  let observed = (call.port)(physical, call.credential, policy, ca, () => {
    !call.cancelled &&
    self.authorize_waiting_cooperative_model_http(operation, physical)
  })
  call.io = match observed.stop_pending {
    Some(stop) => StopPending(stop)
    None => Stopped
  }
  guard observed.entered else {
    call.outcome = Some(cooperative_model_http_rejected(@model.ProviderError))
    return Ok(())
  }
  let outcome = match observed.receipt {
    Some(receipt) =>
      self.save_waiting_cooperative_model_http_receipt(
        operation,
        physical,
        receipt,
        observed.transport_eof,
        raw => call.raw = Some(raw),
        model_issue,
        operation_issue,
      )
    None =>
      physical
      .observe_missing_response(true)
      .map_err(issue => model_issue(Transport(Raw(issue))))
  }
  outcome.map(value => {
    call.outcome = Some(value)
    call.interrupted_response = observed.receipt is Some(_) &&
      !observed.transport_eof
    call.raw = None
  })
}

///|
/// The SDK close can observe actual stop on the same transport after an
/// earlier stop could not be acknowledged. An invocation still waiting
/// retains its owner and no second operation is opened.
pub async fn NativeClientMockModelWork::retire_cooperative_model_http(
  self : Self,
) -> Bool noraise {
  guard self.provider_role is PortableHttp(work) else { return true }
  for original in work.cooperative_calls {
    guard original is Some(call) else { continue }
    if !call.confirm_stop() {
      return false
    }
    if call.raw is Some(raw) && raw.phase is StoreAttempted {
      return false
    }
  }
  true
}

///|
async fn NativeModelCooperativeCall::confirm_stop(self : Self) -> Bool noraise {
  match self.io {
    Waiting | Stopping => false
    StopPending(stop) => {
      self.io = Stopping
      let stopped = stop()
      self.io = if stopped { Stopped } else { StopPending(stop) }
      stopped
    }
    NotStarted | Stopped => true
  }
}
