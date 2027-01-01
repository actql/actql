///|
pub(all) enum NativeModelCooperativeHttpStart {
  HttpEntered
  HttpRefused(@local.LocalModelDispatchRefusal)
  HttpCancelled
}

///|
pub(all) struct NativeModelCooperativeHttpObservation {
  start : NativeModelCooperativeHttpStart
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
  Bytes?,
  () -> Bool,
  (() -> Unit) -> Unit,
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
priv enum NativeModelCooperativeCallTransport {
  PortableCall(
    @model.PreparedModelHttpChatRequest,
    @filesystem.PrivateFileProjection,
    NativeModelCooperativeHttp,
  )
  RegisteredCall(NativeRegisteredSdkPrepared)
}

///|
type NativeModelCooperativeInvoke = async (
  NativeModelCooperativeHttpPolicy,
  Bytes?,
  () -> Bool,
  (() -> Unit) -> Unit,
) -> NativeModelCooperativeHttpObservation noraise

///|
priv struct NativeModelCooperativeCall {
  plan : NativeClientModelHttpPlan
  registration : @host.ClientModelRawCaptureRegistration
  transport : NativeModelCooperativeCallTransport
  mut call : @model.ModelPhysicalCall?
  mut entry : @model.ModelCallEntry?
  mut io : NativeModelCooperativeIo
  mut cancelled : Bool
  mut outcome : @model.ModelPhysicalCallPoll?
  mut dispatch_refusal : @local.LocalModelDispatchRefusal?
  mut interrupted_response : Bool
  mut raw : NativeClientModelRawCapture?
  mut scratch : NativeModelReadScratch?
  mut next_scratch : NativeModelCooperativeCall?
}

///|
fn prepare_cooperative_model_http_call(
  plan : NativeClientModelHttpPlan,
  registration : @host.ClientModelRawCaptureRegistration,
  transport : NativeModelCooperativeTransport,
) -> Result[NativeModelCooperativeCall, NativeClientModelHttpIssue] {
  let installation = plan.installation
  guard !plan.attempted else { return Err(ForeignOriginal) }
  let transport = match (transport, plan.original) {
    (PortableCooperative(port, configuration), PortableRequest(original)) =>
      match
        installation.capture.restore_original_model_http_credential(
          configuration,
        ) {
        Ok(credential) => PortableCall(original, credential, port)
        Err(issue) => return Err(issue)
      }
    (RegisteredCooperative(_), RegisteredRequest(original)) =>
      RegisteredCall(original)
    _ => return Err(ForeignOriginal)
  }
  let maximum = @environment.model_response_profile_limits(
    installation.response,
  ).response_bytes.to_int64()
  guard installation.capture.original_resources is Some(resources) &&
    resources.read.physical_copy_buffer_extent(maximum) is Some(block) &&
    @execution.preparation_representation_cost({
      // The transport variant and shared dispatch, including the invoke
      // closure and its paired handoff, coexist with the original Entry.
      // A partial receipt uses the same response body buffer as a full one.
      record_headers: 19L,
      reference_slots: 50L,
      scalar_words: 17L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(proof) else {
    return Err(Original(ConfigurationLimit))
  }
  installation.capture
  .fund_model_read_scratch(maximum + 1L, proof, block)
  .map(scratch => {
    let call : NativeModelCooperativeCall = {
      plan,
      registration,
      transport,
      call: None,
      entry: None,
      io: NotStarted,
      cancelled: false,
      outcome: None,
      dispatch_refusal: None,
      interrupted_response: false,
      raw: None,
      scratch: Some(scratch),
      next_scratch: None,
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
    () => {
      self.cancelled = true
      if self.transport is RegisteredCall(physical) {
        (physical.cancel)()
      }
    },
    _ => self.stopped(),
  )
  if self.scratch is Some(scratch) {
    scratch.call = call
  }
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
  observe_terminal~ : () -> Unit = () => (),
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
        self.waiting_for_original_io = true
        defer {
          self.waiting_for_original_io = false
        }
        self.drive_cooperative_model_http(
          operation,
          call,
          model_issue,
          operation_issue,
          observe_terminal~,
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
  observe_terminal~ : () -> Unit = () => (),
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
  let ((physical, invoke), ca) = match
    self.with_scheduled_model_original_read(
      operation,
      () => {
        self
        .observe_model_step_in_original_read(physical=true)
        .bind(_ => {
          self.with_observed_step(_ => {
            call
            .prepare_invoke(original)
            .map_err(cooperative_model_dispatch_issue)
          })
        })
        .map_err(model_issue)
        .map(exchange => {
          let ca = match call.plan.installation.run_policy.authority {
            ConfiguredCa(path, _) =>
              self.capture
              .read_model_http_ca_in_original_read(path, stop => {
                call.io = StopPending(() => stop())
              })
              .map(bytes => Some(bytes))
            SystemCa => Ok(None)
          }
          if ca is Err(_) {
            if call.io is NotStarted {
              call.io = Stopped
            }
            call.outcome = Some(
              cooperative_model_http_rejected(@model.ProviderError),
            )
          }
          (exchange, ca)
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
  guard self.waiting_cooperative_model_dispatch_policy(operation, physical)
    is Some(policy) else {
    return Err(model_issue(ForeignOriginal))
  }
  call.io = Waiting
  let handoff_failure : Ref[NativeLocalStoreOperationIssue?] = Ref(None)
  let authorization_refused = Ref(false)
  let requested = Ref(false)
  let stop : Ref[(() -> Unit)?] = Ref(None)
  let request_return = () => {
    requested.val = true
    if stop.val is Some(notify) {
      notify()
    }
  }
  let send = async fn() noraise {
    invoke(
      policy,
      ca,
      () => {
        if requested.val || call.cancelled {
          return false
        }
        if !self.authorize_waiting_cooperative_model_dispatch(
            operation, physical,
          ) {
          authorization_refused.val = true
          return false
        }
        match operation.return_for_model_wait() {
          Ok(_) => true
          Err(issue) => {
            handoff_failure.val = Some(issue)
            false
          }
        }
      },
      notify => {
        stop.val = Some(notify)
        if requested.val {
          notify()
        }
      },
    )
  }
  let observed = operation.with_physical_stop(request_return, () => {
    guard self.resumption is None &&
      self.first_start is Some(start) &&
      start.target_claim() is Some(claim) &&
      claim.entered else {
      return Some(send())
    }
    claim.wait_for_target_model(
      send,
      async fn(pending) noraise {
        if requested.val || call.cancelled {
          return false
        }
        if operation.enter_after_model_wait() is Err(issue) {
          handoff_failure.val = Some(issue)
          return false
        }
        if !pending() {
          return true
        }
        // Re-enter only the existing physical call's journal scope. The
        // common Model observation renews its owner and checks the Run cut.
        let renewed = self.with_waiting_cooperative_model_http(
          operation,
          physical,
          () => Ok(()),
          _ => (),
          _ => (),
        )
        if operation.return_for_model_wait() is Err(issue) {
          handoff_failure.val = Some(issue)
          return false
        }
        renewed is Ok(_)
      },
      request_return,
    )
  })
  guard observed is Some(observed) else {
    // No transport return was observed. Keep the entered child outstanding.
    if operation.enter_after_model_wait() is Err(issue) {
      return Err(operation_issue(issue))
    }
    return Err(model_issue(CleanupPending))
  }
  call.io = match observed.stop_pending {
    Some(stop) => StopPending(stop)
    None => Stopped
  }
  if operation.enter_after_model_wait() is Err(issue) {
    return Err(operation_issue(issue))
  }
  if handoff_failure.val is Some(issue) {
    return Err(operation_issue(issue))
  }
  guard observed.start is HttpEntered else {
    // This rejection only retires Core's reserved attempt on cleanup. The
    // original scheduler owns the Run outcome and never publishes this row.
    call.outcome = Some(cooperative_model_http_rejected(@model.Cancelled))
    let accepted_stop = operation.receiver.source_control
      is Some({ stop_requested: true, .. })
    if accepted_stop {
      self.acknowledged_http_call = Some(call)
    }
    let refusal = if accepted_stop ||
      requested.val ||
      call.cancelled ||
      observed.start is HttpCancelled {
      None
    } else if authorization_refused.val {
      Some(@local.AuthorizationRefused)
    } else {
      match observed.start {
        HttpRefused(reason) => Some(reason)
        HttpEntered | HttpCancelled => None
      }
    }
    call.dispatch_refusal = refusal
    if refusal is Some(_) {
      return self.finish_returned_model_dispatch(
        refusal, observe_terminal, model_issue,
      )
    }
    if accepted_stop && call.io is Stopped {
      if self.stop_unsent_model_execution(observe_terminal) is Err(issue) {
        return Err(model_issue(issue))
      }
    }
    return Err(@local.Fenced)
  }
  // A committed cancellation fences Raw capture. The entered call still
  // needs its real transport return before Core can retire the attempt.
  let receipt = if operation.receiver.source_control
    is Some({ stop_requested: true, .. }) {
    None
  } else {
    observed.receipt
  }
  let outcome = match receipt {
    Some(receipt) =>
      self.finish_waiting_cooperative_model_receipt(
        operation,
        call,
        original,
        physical,
        receipt,
        observed.transport_eof,
        model_issue,
        operation_issue,
      )
    None =>
      physical
      .observe_missing_response(true)
      .map_err(issue => model_issue(Transport(Raw(issue))))
  }
  outcome.bind(value => {
    call.outcome = Some(value)
    call.interrupted_response = observed.receipt is Some(_) &&
      !observed.transport_eof
    call.raw = None
    // A cancellation accepted while the provider was in flight fences the
    // next ordinary step. Let the same Core attempt observe the actual return
    // before that fence routes it to cleanup and releases the live evidence.
    if operation.receiver.source_control is Some({ stop_requested: true, .. }) &&
      call.io is Stopped &&
      value is @model.PhysicalUnknown(_) &&
      self.active is Some(_) {
      return self
        .observe_returned_model_stop(observe_terminal)
        .map_err(model_issue)
    }
    Ok(())
  })
}

///|
fn NativeModelCooperativeCall::prepare_invoke(
  self : Self,
  call : @model.ModelPhysicalCall,
) -> Result[
  (@model.ModelOriginalHttpDispatch, NativeModelCooperativeInvoke),
  @model.ModelPhysicalDispatchReadIssue,
] {
  match self.transport {
    PortableCall(original, credential, port) =>
      @model.prepare_model_original_http_use(call, original, self.registration).map(physical => {
          (
            physical.dispatch(),
            async fn(policy, ca, authorize, prepared) noraise {
              port(physical, credential, policy, ca, authorize, prepared)
            },
          )
        },
      )
    RegisteredCall(original) =>
      @model.prepare_model_original_registered_sdk_dispatch(
        call,
        self.registration,
      ).map(physical => {
        (
          physical,
          async fn(policy, ca, authorize, prepared) noraise {
            prepared(original.cancel)
            (original.invoke)(physical.use_cid, policy, ca, authorize)
          },
        )
      })
  }
}

///|
async fn NativeClientMockModelWork::finish_waiting_cooperative_model_receipt(
  self : Self,
  operation : NativeLocalStoreOperation,
  call : NativeModelCooperativeCall,
  original : @model.ModelPhysicalCall,
  physical : @model.ModelOriginalHttpDispatch,
  receipt : @connector_io.Receipt,
  transport_eof : Bool,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[@model.ModelPhysicalCallPoll, @local.LocalValuesExecutionIssue] noraise {
  guard call.scratch is Some(scratch) else {
    return Err(model_issue(ForeignOriginal))
  }
  let retain = raw => call.raw = Some(raw)
  let store = () => {
    self.persist_cooperative_model_http_receipt_in_original_read(
      physical, receipt, transport_eof, scratch, retain,
    )
  }
  match call.transport {
    PortableCall(_, _, _) =>
      self.with_waiting_cooperative_model_http(
        operation,
        physical,
        () => {
          store().bind(raw => {
            self.decode_cooperative_model_http_receipt_in_original_read(raw)
          })
        },
        model_issue,
        operation_issue,
      )
    RegisteredCall(sdk) => {
      let saved = self.with_waiting_cooperative_model_http(
        operation,
        physical,
        () => {
          store().bind(raw => {
            raw
            .prepare_saved_model_decode(raw.bytes.length().to_int64())
            .map(receipt => (receipt, raw.bytes))
            .map_err(issue => Transport(issue))
          })
        },
        model_issue,
        operation_issue,
      )
      let (saved, bytes) = match saved {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if !transport_eof {
        return Ok(
          @model.PhysicalUnknown({ input_tokens: None, output_tokens: None, }),
        )
      }
      // Release the original intercepted fetch after persistence even when
      // the HTTP status is a rejection. Core decides whether to borrow its
      // decoded projection.
      let transport = call.io
      call.io = Waiting
      (sdk.confirm_saved)(saved, bytes)
      call.io = transport
      self.with_waiting_cooperative_model_http(
        operation,
        physical,
        () => {
          @model.model_physical_saved_structured_response(
            original, saved, bytes,
          ).map_err(issue => Capture(issue))
        },
        model_issue,
        operation_issue,
      )
    }
  }
}

///|
/// The SDK close can observe actual stop on the same transport after an
/// earlier stop could not be acknowledged. An invocation still waiting
/// retains its owner and no second operation is opened.
pub async fn NativeClientMockModelWork::retire_cooperative_model_http(
  self : Self,
) -> Bool noraise {
  guard self.provider_role is PortableHttp(work) else { return true }
  for pending in work.plans {
    guard pending is Some(plan) &&
      !plan.attempted &&
      plan.original is RegisteredRequest(port) else {
      continue
    }
    if !(port.retire_unentered)(
        plan.installation.run_policy.operation_timeout_ms,
      ) {
      return false
    }
  }
  for original in work.cooperative_calls {
    guard original is Some(call) else { continue }
    if !call.confirm_stop() {
      return false
    }
    if call.raw is Some(raw) &&
      raw.phase is (StoreAttempted | StoreCapacityRefused) {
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

///|
/// A pending Model call cannot drive the scheduler's next step. Lend its
/// existing owner a wake-up for each renewal, and join the last wake-up
/// before the caller observes a transport return. Refusal asks the same
/// physical operation to stop and never fabricates its acknowledgement.
async fn NativeLocalTargetReadClaim::wait_for_target_model(
  self : Self,
  send : async () -> NativeModelCooperativeHttpObservation noraise,
  renew : async (() -> Bool) -> Bool noraise,
  request_return : () -> Unit,
) -> NativeModelCooperativeHttpObservation? noraise {
  let observed : Ref[NativeModelCooperativeHttpObservation?] = Ref(None)
  let pending = () => observed.val is None
  @async.with_task_group(group => {
    group.spawn_bg(
      async fn() {
        while pending() {
          let due = self.lease.renew_after_ms()
          let delay = due - (self.clock)()
          if delay > 0L {
            @async.sleep(Int64::min(delay, self.lease.lease_ms).to_int())
            continue
          }
          if !renew(pending) || self.lease.renew_after_ms() <= due {
            if pending() {
              request_return()
            }
            return
          }
        }
      },
      no_wait=true,
    )
    observed.val = Some(send())
  }) catch {
    _ => request_return()
  }
  observed.val
}

///|
/// The indexed call remains as the original cancellation proof. Only its
/// returned transport and decoding storage can be used by the next call.
fn NativeClientModelHttpWork::retire_settled_cooperative_scratch(
  self : Self,
) -> Unit {
  let mut previous : NativeModelCooperativeCall? = None
  let mut pending = self.unreturned_scratch
  while pending is Some(call) {
    let next = call.next_scratch
    // A partial response still carries the original Unknown observation.
    // A durable settlement is evidence of persistence, not full transport.
    if call.io is Stopped &&
      !call.interrupted_response &&
      !(call.outcome is Some(@model.PhysicalUnknown(_))) &&
      call.raw is None &&
      call.call is Some(physical) &&
      call.scratch is Some(scratch) &&
      scratch.return_settled(self.installation.capture, physical) {
      // A cancelled result is also used by the final stop proof.
      if !(call.outcome is Some(@model.PhysicalRejected(@model.Cancelled, _))) {
        call.outcome = None
      }
      call.scratch = None
      call.next_scratch = None
      match previous {
        Some(older) => older.next_scratch = next
        None => self.unreturned_scratch = next
      }
    } else {
      previous = pending
    }
    pending = next
  }
}
