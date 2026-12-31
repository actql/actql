///|
/// Exact codec output retained by the Host's already funded preflight.
/// The original request and admitted installation remain nominal.
pub struct PreparedModelHttpChatRequest {
  priv request : ModelRequest
  priv provider : AdmittedStructuredModelProvider
  priv body : Bytes
  priv decision : NativeDecisionRequest?
  priv evidence : ModelPhysicalRequestEvidence?
}

///|
/// A funded preflight child on one selected physical model and checked Request.
/// Only the selected protocol owns temporary projection state.
pub struct ModelHttpChatProjection {
  priv provider : AdmittedStructuredModelProvider
  priv cursor : ModelHttpProjectionCursor
}

///|
priv enum ModelHttpProjectionCursor {
  Generate(ChatProjection, PortableGenerationHttp)
  Decide(NativeDecisionProjection)
}

///|
/// Admit the adopted portable Provider before selecting a physical credential
/// or opening an HTTP client. Both runtimes use the exact same profile, Task,
/// dependency and route checks.
pub fn admit_original_model_http_provider(
  implementation : ModelProvider,
  binding : @publication.RunEvidenceValue,
  configuration_wire : String,
  resolved : ResolvedStructuredModel,
  response : @environment.ModelResponseProfile,
  execution : @environment.ModelExecutionContract,
  dependencies : @environment.SingleAttemptModelDependencies,
  installation : @environment.ModelResponseProfileInstallation,
) -> AdmittedStructuredModelProvider? {
  guard register_structured_model_capability(
      implementation, binding, configuration_wire, resolved, response, true, true,
    )
    is Ok(capability) &&
    admit_structured_model_provider(
      capability,
      resolved,
      execution,
      dependencies,
      installation,
      (task, prompt) => {
        match @environment.model_task_kind(task) {
          @environment.StructuredGenerate =>
            @environment.model_chat_instructions(prompt) is Some(_)
          @environment.Decision =>
            @environment.single_attempt_model_decision(dependencies)
            is Some(decision) &&
            @environment.decision_contract_matches(decision, task, prompt)
        }
      },
    )
    is Ok(provider) &&
    model_http_chat_installation_matches(provider, installation) else {
    return None
  }
  Some(provider)
}

///|
/// Verify the precise portable route against the already admitted provider.
/// The Native installer separately retains its physical Runtime and Read.
pub fn model_http_chat_installation_matches(
  provider : AdmittedStructuredModelProvider,
  installation : @environment.ModelResponseProfileInstallation,
) -> Bool {
  let selected = provider.capability
  guard selected.http is Some(mode) else { return false }
  installation.codec_id == mode.route().codec_id &&
  installation.sdk is None &&
  installation.http_method == "POST" &&
  !installation.streaming &&
  installation.completion_basis == mode.completion_basis() &&
  selected.resolved.endpoint.has_prefix("https://") &&
  check_structured_model_selection(
    selected,
    selected.resolved,
    provider.original.execution,
    installation,
  )
  is Ok(_)
}

///|
/// The funded limits and the actual codec must use the same adopted profile.
pub fn model_http_chat_installation_profile_matches(
  provider : AdmittedStructuredModelProvider,
  profile : @environment.ModelResponseProfile,
  installation : @environment.ModelResponseProfileInstallation,
) -> Bool {
  physical_equal(profile, provider.capability.profile) &&
  model_http_chat_installation_matches(provider, installation)
}

///|
/// Borrow the admitted physical Provider only for the same execution
/// contract and independently checked portable installation.
pub fn admitted_model_http_chat_provider(
  provider : AdmittedStructuredModelProvider,
  execution : @environment.ModelExecutionContract,
  installation : @environment.ModelResponseProfileInstallation,
) -> ModelProvider? {
  if !model_http_chat_installation_matches(provider, installation) {
    return None
  }
  admitted_model_provider_for(provider.original, execution)
}

///|
/// Enter this preparation only after the original Model Read funds the codec,
/// its cursor and the simultaneous UTF-8 output.
pub fn start_model_http_chat_request_projection(
  provider : AdmittedStructuredModelProvider,
  request : ModelRequest,
  installation : @environment.ModelResponseProfileInstallation,
  max_frames : Int32,
) -> Result[ModelHttpChatProjection, ChatProjectionIssue] {
  let selected = provider.capability
  if !model_http_chat_installation_matches(provider, installation) {
    return Err(ForeignRequest)
  }
  let bounds = @environment.model_response_profile_limits(selected.profile)
  guard selected.http is Some(mode) else { return Err(Unsupported) }
  if mode.decision() is Some(protocol) {
    return start_decision_projection(
        provider.original,
        request,
        bounds.request_bytes,
        bounds.parse_nodes,
        bounds.parse_depth,
        max_frames,
        bounds.parse_work,
        Some((protocol.request, selected.resolved.model_id)),
      )
      .map(cursor => { provider, cursor: Decide(cursor), })
      .map_err(decision_projection_issue)
  }
  guard mode.generation() is Some(generation) else { return Err(Unsupported) }
  start_chat_projection(
    provider.original,
    request,
    bounds.request_bytes,
    bounds.parse_nodes,
    bounds.parse_depth,
    max_frames,
    bounds.parse_work,
  ).map(cursor => { provider, cursor: Generate(cursor, generation), })
}

///|
fn decision_projection_issue(
  issue : NativeDecisionProjectionIssue,
) -> ChatProjectionIssue {
  match issue {
    ForeignRequest => ForeignRequest
    Unsupported => Unsupported
    Limit => Limit
  }
}

///|
/// Advance the original projection. Only its completed portable request may
/// escape to the physical Plan. Finishing or refusing spends this child.
pub fn advance_model_http_chat_request_projection(
  value : ModelHttpChatProjection,
  full_evaluation~ : Bool = false,
) -> Result[PreparedModelHttpChatRequest?, ChatProjectionIssue] {
  let provider = value.provider
  match value.cursor {
    Decide(cursor) =>
      match advance_native_decision_projection(cursor) {
        Ok(None) => Ok(None)
        Ok(Some(original)) => {
          defer retire_native_decision_projection(cursor)
          guard original.request is Some(request) &&
            original.payload is Some(HttpBody(body)) &&
            native_decision_request_matches(
              original,
              provider.original,
              request,
            ) else {
            return Err(ForeignRequest)
          }
          if body.length() > cursor.max_bytes {
            return Err(Limit)
          }
          Ok(
            Some({
              request,
              provider,
              body,
              decision: Some(original),
              evidence: None,
            }),
          )
        }
        Err(issue) => Err(decision_projection_issue(issue))
      }
    Generate(cursor, mode) =>
      match advance_chat_projection(cursor) {
        Ok(None) => Ok(None)
        Ok(Some(_)) => {
          guard cursor.request is Some(request) else {
            retire_chat_projection(cursor)
            return Err(ForeignRequest)
          }
          let borrowed = if full_evaluation {
            cursor.physical_evidence()
          } else {
            None
          }
          let model_id = provider.capability.resolved.model_id
          finish_http_chat_projection(cursor, model_id, mode).bind(material => {
            let body = @utf8.encode(material.0)
            if body.length() > cursor.max_bytes {
              Err(Limit)
            } else {
              Ok(
                Some({
                  request,
                  provider,
                  body,
                  decision: None,
                  evidence: retained_physical_evidence(
                    borrowed,
                    body.length().to_int64(),
                  ),
                }),
              )
            }
          })
        }
        Err(issue) => {
          retire_chat_projection(cursor)
          Err(issue)
        }
      }
  }
}

///|
pub fn retire_model_http_chat_request_projection(
  value : ModelHttpChatProjection,
) -> Unit {
  match value.cursor {
    Generate(cursor, _) => retire_chat_projection(cursor)
    Decide(cursor) => retire_native_decision_projection(cursor)
  }
}

///|
/// Convenience for an already funded non-driving caller. Native execution
/// uses this same child through the original Model preflight.
pub fn prepare_model_http_chat_request(
  provider : AdmittedStructuredModelProvider,
  request : ModelRequest,
  installation : @environment.ModelResponseProfileInstallation,
  max_frames : Int32,
) -> Result[PreparedModelHttpChatRequest, ChatProjectionIssue] {
  let original = match
    start_model_http_chat_request_projection(
      provider, request, installation, max_frames,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  while true {
    match advance_model_http_chat_request_projection(original) {
      Ok(Some(value)) => return Ok(value)
      Ok(None) => ()
      Err(issue) => return Err(issue)
    }
  } nobreak {
    Err(Limit)
  }
}

///|
/// Borrow the nonsecret reference within the resolved portable installation.
/// This is used at construction, before retaining the original file handle.
pub fn model_http_original_credential_reference(
  provider : AdmittedStructuredModelProvider,
  configuration_wire : String,
) -> String? {
  match model_http_original_credential(provider, configuration_wire) {
    Some(@publication_host.PrivateFile(reference)) => Some(reference)
    _ => None
  }
}

///|
fn model_http_original_credential(
  provider : AdmittedStructuredModelProvider,
  configuration_wire : String,
) -> @publication_host.ClientModelHttpCredential? {
  let selected = provider.capability
  if selected.http is None {
    return None
  }
  @publication_host.select_client_model_http_credential(
    selected.binding,
    configuration_wire,
    selected.provider.provider_id,
    selected.resolved.selector,
    selected.resolved.model_id,
    selected.resolved.api_mode,
    selected.resolved.endpoint,
  )
}

///|
/// Borrow the same bytes for the exact request and the exact installed
/// selection. This cannot encode or adopt a replacement body at dispatch.
pub fn prepared_model_http_chat_material(
  original : PreparedModelHttpChatRequest,
  request : ModelRequest,
  provider : AdmittedStructuredModelProvider,
) -> (String, @environment.ModelResponseProfile, Bytes)? {
  if !physical_equal(original.request, request) ||
    !physical_equal(original.provider, provider) {
    return None
  }
  let capability = provider.capability
  Some((capability.resolved.endpoint, capability.profile, original.body))
}

///|
/// Installed port for the exact prepared material and consumed Entry.
pub type ModelHttpChatStart = (PreparedModelHttpChatRequest, ModelCallEntry) -> ModelPhysicalCall?

///|
/// Bind the exact retained body to the initialized portable physical plan.
/// The installed port registers the Call under the consumed Entry, then the
/// owning Native Read rechecks that same Entry before any HTTP operation.
pub fn prepared_model_http_chat_plan(
  original : PreparedModelHttpChatRequest,
  installation : @environment.ModelResponseProfileInstallation,
  quantities : @resources.QuantityAmounts,
  start : (ModelCallEntry) -> ModelPhysicalCall?,
  measured_transfer~ : Bool = false,
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  prepare_original_model_http_chat_plan(
    original,
    installation,
    quantities,
    Some((_, entry) => start(entry)),
    measured_transfer~,
  )
}

///|
fn prepare_original_model_http_chat_plan(
  original : PreparedModelHttpChatRequest,
  installation : @environment.ModelResponseProfileInstallation,
  quantities : @resources.QuantityAmounts,
  start : ModelHttpChatStart?,
  measured_transfer~ : Bool = false,
) -> Result[ModelPhysicalRequestPlan, ModelExecutionIssue] {
  let capability = original.provider.capability
  let execution = original.provider.original.execution
  if check_structured_model_selection(
      capability,
      capability.resolved,
      execution,
      installation,
    )
    is Err(_) {
    return Err(InvalidProvider)
  }
  let invocation : ModelPhysicalInvocation = if measured_transfer {
    guard start is Some(start) else { return Err(InvalidProvider) }
    AsynchronousMeasuredHttpChat(original, entry => start(original, entry))
  } else {
    AsynchronousHttpChat(original, start)
  }
  let wire_bytes = original.body.length().to_int64()
  if original.decision is Some(decision) {
    guard original.provider.decision_probability() is Some(probability) else {
      return Err(InvalidProvider)
    }
    return prepare_native_decision_physical_plan(
      original.request,
      decision,
      original.provider.original,
      wire_bytes,
      quantities,
      capability.profile,
      installation,
      probability,
      invocation,
    )
  }
  prepare_structured_model_physical_plan(
    original.request,
    wire_bytes,
    quantities,
    capability.profile,
    installation,
    invocation,
    original.evidence,
    [],
  )
}

///|
/// Drive the funded portable codec one bounded step at a time. The installed
/// Host receives the exact completed body with the Core-owned Call Entry at
/// start. Preflight cannot call that port or allocate a replacement attempt.
pub fn start_model_http_chat_preflight(
  provider : AdmittedStructuredModelProvider,
  request : ModelRequest,
  installation : @environment.ModelResponseProfileInstallation,
  quantities : @resources.QuantityAmounts,
  max_frames : Int32,
  fund : (@relation.ExecutionCapacity) -> Result[Unit, ModelExecutionIssue],
  start : ModelHttpChatStart?,
  measured_transfer~ : Bool = false,
) -> Result[ModelRequestPreflight, ModelExecutionIssue] {
  if !model_http_chat_installation_matches(provider, installation) {
    return Err(RequestIdentity)
  }
  guard model_http_chat_preflight_capacity(
      provider.capability.profile,
      max_frames,
    )
    is Some(capacity) else {
    return Err(RequestLimit)
  }
  match fund(capacity) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let projection = match
    start_model_http_chat_request_projection(
      provider, request, installation, max_frames,
    ) {
    Ok(value) => value
    Err(issue) => return Err(portable_chat_projection_issue(issue))
  }
  Ok({
    advance: () => {
      match advance_model_http_chat_request_projection(projection) {
        Ok(None) => Ok(PreflightContinue)
        Ok(Some(original)) =>
          prepare_original_model_http_chat_plan(
            original,
            installation,
            quantities,
            start,
            measured_transfer~,
          ).map(plan => PreflightPrepared(plan))
        Err(issue) => Err(portable_chat_projection_issue(issue))
      }
    },
    cleanup: () => {
      retire_model_http_chat_request_projection(projection)
      true
    },
  })
}

///|
fn portable_chat_projection_issue(
  issue : ChatProjectionIssue,
) -> ModelExecutionIssue {
  match issue {
    ForeignRequest => RequestIdentity
    Unsupported => InvalidProvider
    Limit => RequestLimit
  }
}

///|
/// Admit one handoff from the durable original Entry to the installed
/// transport. The handoff is not evidence of any network activity.
pub fn begin_prepared_model_http_chat_dispatch(
  call : ModelPhysicalCall,
  original : PreparedModelHttpChatRequest,
  raw : @publication_host.ClientModelRawCaptureRegistration,
) -> Result[Unit, ModelPhysicalDispatchReadIssue] {
  take_prepared_model_http_chat_dispatch_entry(call, original, raw).map(_ => ())
}

///|
fn take_prepared_model_http_chat_dispatch_entry(
  call : ModelPhysicalCall,
  original : PreparedModelHttpChatRequest,
  raw : @publication_host.ClientModelRawCaptureRegistration,
) -> Result[ModelCallEntry, ModelPhysicalDispatchReadIssue] {
  guard call.original_binding is Some(binding) &&
    binding.plan.invocation
    is (AsynchronousHttpChat(prepared, _)
    | AsynchronousMeasuredHttpChat(prepared, _)) &&
    physical_equal(prepared, original) else {
    return Err(Dispatch(CallEntryRefused))
  }
  take_model_http_dispatch_entry(
    call,
    original.request,
    original.provider.capability,
    raw,
  )
}

///|
fn take_model_http_dispatch_entry(
  call : ModelPhysicalCall,
  request : ModelRequest,
  capability : StructuredModelCapability,
  raw : @publication_host.ClientModelRawCaptureRegistration,
) -> Result[ModelCallEntry, ModelPhysicalDispatchReadIssue] {
  guard !call.has_issued_http_start() &&
    model_physical_call_dispatch_entry(call, request, capability.profile, raw)
    is Some(entry) &&
    entry.prepared.scope is Some(scope) &&
    @publication.model_invocation_scope_provider_cid(scope) ==
    @publication.run_evidence_value_identity(capability.binding) &&
    entry.prepared.owner.state.source is Provider(provider) &&
    physical_equal(provider, capability.provider) else {
    return Err(Dispatch(CallEntryRefused))
  }
  check_model_physical_call_dispatch_current(
    call,
    request,
    capability.profile,
    raw,
  ).bind(_ => {
    // The currentness callback can reenter before it returns.
    if !call.issue_http_start() {
      return Err(Dispatch(CallEntryRefused))
    }
    Ok(entry)
  })
}
