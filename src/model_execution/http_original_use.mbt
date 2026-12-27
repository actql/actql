///|
/// The physical port lends the selected credential to this original Entry.
/// The request contains only public headers and the already encoded body.
pub struct ModelOriginalHttpUse {
  use_cid : String
  request : @io.Request
  chunk_extent : Int32
  chunk_count : Int32
  max_header_bytes : Int32
  credential_header : String
  credential_prefix : String
  priv dispatch : ModelOriginalHttpDispatch
}

///|
/// The original consumed Entry and Raw registration shared by both HTTP
/// adapters. This value carries no credential or permission to invoke.
pub struct ModelOriginalHttpDispatch {
  use_cid : String
  priv call : ModelPhysicalCall
  priv raw : @publication_host.ClientModelRawCaptureRegistration
  priv mut invoke : ModelOriginalHttpInvoke
}

///|
priv enum ModelOriginalHttpInvoke {
  AwaitingFinalCheck
  InvokeAuthorized
  Consumed
}

///|
/// The registered SDK's existing bound on captured request header fields.
pub const MODEL_REGISTERED_SDK_REQUEST_HEADER_COUNT : Int32 = @io.MODEL_REGISTERED_SDK_REQUEST_HEADER_COUNT

///|
pub fn model_original_http_response_headers() -> Array[String] {
  ["content-type", "x-request-id"]
}

///|
/// Borrow the request under the same durable send gate as the Native call.
/// The existing attempt CID identifies the request, receipt and cleanup.
pub fn prepare_model_original_http_use(
  call : ModelPhysicalCall,
  original : PreparedModelHttpChatRequest,
  raw : @publication_host.ClientModelRawCaptureRegistration,
) -> Result[ModelOriginalHttpUse, ModelPhysicalDispatchReadIssue] {
  let capability = original.provider.capability
  guard capability.http is Some(mode) else {
    return Err(Dispatch(CallEntryRefused))
  }
  take_prepared_model_http_chat_dispatch_entry(call, original, raw).map(entry => {
    let dispatch = original_model_http_dispatch(call, raw, entry)
    let headers = mode.route().headers
    let public_headers = [("content-type", "application/json")]
    if headers.provider_header() is Some(header) {
      public_headers.push(header)
    }
    let limits = @environment.model_response_profile_limits(capability.profile)
    {
      use_cid: dispatch.use_cid,
      request: {
        operation: "infer",
        verb: Post,
        path: capability.resolved.endpoint,
        headers: public_headers,
        response_headers: model_original_http_response_headers(),
        body: original.body,
        max_request_bytes: limits.request_bytes,
        max_response_bytes: limits.response_bytes,
      },
      chunk_extent: limits.chunk_bytes,
      chunk_count: limits.chunks,
      max_header_bytes: limits.header_bytes,
      credential_header: headers.credential_name(),
      credential_prefix: headers.credential_prefix(),
      dispatch,
    }
  })
}

///|
fn original_model_http_dispatch(
  call : ModelPhysicalCall,
  raw : @publication_host.ClientModelRawCaptureRegistration,
  entry : ModelCallEntry,
) -> ModelOriginalHttpDispatch {
  {
    use_cid: @publication.run_evidence_value_identity(entry.trace.attempt),
    call,
    raw,
    invoke: AwaitingFinalCheck,
  }
}

///|
/// Lend the original Entry to the registered SDK's already prepared request.
pub fn prepare_model_original_registered_sdk_dispatch(
  call : ModelPhysicalCall,
  raw : @publication_host.ClientModelRawCaptureRegistration,
) -> Result[ModelOriginalHttpDispatch, ModelPhysicalDispatchReadIssue] {
  guard call.original_binding is Some(binding) &&
    binding.plan.invocation is AsynchronousSavedStructured(capability, _, _) &&
    capability.resolved.adapter_kind == "ai-sdk" else {
    return Err(Dispatch(CallEntryRefused))
  }
  take_model_http_dispatch_entry(call, binding.plan.request, capability, raw).map(entry => {
      original_model_http_dispatch(call, raw, entry)
    },
  )
}

///|
/// Confirm that the admitted physical use was made from this exact Entry.
pub fn ModelOriginalHttpDispatch::matches_entry(
  self : Self,
  entry : ModelCallEntry,
) -> Bool {
  self.call.entry is Some(original) && physical_equal(entry, original)
}

///|
/// Recheck the same Call in its current Read after physical preparation,
/// just before the receiver invokes HTTP. Both outcomes consume this check.
/// A successful check is not evidence that the receiver sent bytes.
pub fn ModelOriginalHttpDispatch::authorize_invoke(
  self : Self,
  final_gate~ : () -> Bool = () => true,
) -> Result[Unit, ModelPhysicalDispatchReadIssue] {
  guard self.invoke is AwaitingFinalCheck &&
    self.call.original_binding is Some(binding) &&
    binding.plan.response_profile is Some(profile) else {
    return Err(Dispatch(CallEntryRefused))
  }
  // The original currentness callback can reenter before it returns.
  self.invoke = Consumed
  check_model_physical_call_dispatch_current(
    self.call,
    binding.plan.request,
    profile,
    self.raw,
  ).bind(_ => {
    if !final_gate() {
      return Err(Dispatch(CallEntryRefused))
    }
    self.invoke = InvokeAuthorized
    Ok(())
  })
}

///|
/// Attach a complete physical receipt to the original entered Call. Receipt
/// admission neither acknowledges Store persistence nor confirms I/O stopped.
pub fn ModelOriginalHttpDispatch::observe_raw_receipt(
  self : Self,
  receipt : @io.Receipt,
  observed_at : String,
  digest : (Bytes) -> Bytes,
  transport_eof~ : Bool = true,
) -> Result[(ModelPhysicalCall, ModelRawCaptureSave), ModelRawCaptureSaveIssue] {
  let call = self.call
  guard self.invoke is InvokeAuthorized &&
    receipt.use_cid == self.use_cid &&
    call.entry is Some(entry) &&
    call.has_issued_http_start() &&
    @publication.run_evidence_value_identity(entry.trace.attempt) ==
    self.use_cid else {
    return Err(ForeignCall)
  }
  // A handed-off receipt remains with the same Store child if a later write
  // or Read return fails. It cannot reenter this normal save path.
  self.invoke = Consumed
  let response = receipt.response
  observe_model_raw_capture_body(
    call,
    self.raw,
    response.body,
    response.status,
    transport_eof,
    observed_at,
    digest,
  ).map(raw => (call, raw))
}

///|
/// Missing response is Unknown only after the physical receiver confirms it
/// entered the original invocation. The same receipt slot is then spent.
pub fn ModelOriginalHttpDispatch::observe_missing_response(
  self : Self,
  entered : Bool,
) -> Result[ModelPhysicalCallPoll, ModelRawCaptureSaveIssue] {
  guard entered &&
    self.invoke is InvokeAuthorized &&
    model_raw_capture_call_owned(self.call) else {
    return Err(ForeignCall)
  }
  self.invoke = Consumed
  Ok(PhysicalUnknown({ input_tokens: None, output_tokens: None, }))
}

///|
pub fn ModelOriginalHttpUse::dispatch(self : Self) -> ModelOriginalHttpDispatch {
  self.dispatch
}
