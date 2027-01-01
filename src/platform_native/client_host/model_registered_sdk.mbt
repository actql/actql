///|
/// Physical SDK work created from the selected Task's bounded projection.
/// Advance and retirement borrow the same intercepted request each time.
pub(all) struct NativeRegisteredSdkPreparation {
  advance : () -> Result[
    NativeRegisteredSdkPrepared?,
    @model.ModelExecutionIssue,
  ]
  cleanup : () -> Bool
}

///|
pub(all) struct NativeRegisteredSdkPrepared {
  wire_bytes : Int64
  invoke : async (String, NativeModelCooperativeHttpPolicy, Bytes?, () -> Bool) -> NativeModelCooperativeHttpObservation noraise
  cancel : () -> Unit
  retire_unentered : async (Int32) -> Bool noraise
  confirm_saved : async (@model.ModelSavedRawReceipt, Bytes) -> Unit noraise
  read_decoded : (@model.ModelPhysicalCall, @model.ModelSavedRawReceipt, Bytes) -> @model.ModelSavedSdkReport?
}

///|
pub type NativeRegisteredSdkGeneration = (String, Double, Double, Int64, Int64?)

///|
pub type NativeRegisteredSdkPort = (
  @model.AdmittedStructuredModelProvider,
  (String, String, String, String, String, String, String),
  NativeRegisteredSdkGeneration,
) -> Result[NativeRegisteredSdkPreparation, @model.ModelExecutionIssue]

///|
/// Read the installed provider original and open only its selected physical port.
pub(all) struct NativeRegisteredSdkPorts {
  provider_original : (String) -> String?
  model_port : (String, String, @environment.ModelResponseProfileLimits) -> NativeRegisteredSdkPort
}

///|
priv enum NativeModelCooperativeTransport {
  PortableCooperative(NativeModelCooperativeHttp, NativeModelHttpConfiguration)
  RegisteredCooperative(NativeRegisteredSdkPort)
}

///|
/// Exact originals lent by the already checked registration and Task. The
/// caller selects their source; this admission only binds them to Model Work.
pub(all) struct NativeRegisteredSdkModelOriginal {
  binding : @publication.RunEvidenceValue
  configuration_wire : String
  route : @model.ResolvedStructuredModel
  response : @environment.ModelResponseProfile
  profile : @environment.ModelResponseProfileInstallation
  policy_file : String
  credential_file : String?
}

///|
pub(all) struct NativeRegisteredSdkModelRecovery {
  original : NativeRegisteredSdkModelOriginal
  dependencies : @environment.SingleAttemptModelDependencies
  port : NativeRegisteredSdkPort?
}

///|
fn registered_sdk_structured_model_issue(
  issue : @model.StructuredModelCapabilityIssue,
) -> NativeClientModelHttpIssue {
  match issue {
    UnsupportedModel => RegisteredModelUnsupported
    _ => Dispatch(@model.InvalidProvider)
  }
}

///|
fn prepare_registered_sdk_structured_model_capability(
  operations : NativeClientJournalOperationAccess,
  task : @environment.ModelTaskContract,
  original : NativeRegisteredSdkModelOriginal,
  retained : @execution.PreparationRepresentationUnits,
) -> Result[
  Result[
    (@model.ModelProvider, @model.StructuredModelCapability),
    NativeClientModelHttpIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  guard native_model_http_capability_construction(
      original.binding,
      original.configuration_wire,
    )
    is Some(working) else {
    return Err(ConfigurationLimit)
  }
  if fund_native_model_http_configuration(operations, retained, working)
    is Err(issue) {
    return Err(issue)
  }
  guard @model.install_async_model_provider(
      @environment.model_task_connector(task),
    )
    is Ok(implementation) else {
    return Ok(Err(NativeClientModelHttpIssue::Dispatch(@model.InvalidProvider)))
  }
  Ok(
    @model.register_installed_sdk_structured_model_capability(
      implementation,
      original.binding,
      original.configuration_wire,
      original.route,
      original.response,
    )
    .map(capability => (implementation, capability))
    .map_err(registered_sdk_structured_model_issue),
  )
}

///|
pub fn NativeLocalJournalCapture::admit_registered_sdk_model_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  occurrence : @host.ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  dependencies : @environment.SingleAttemptModelDependencies,
  original : NativeRegisteredSdkModelOriginal,
  limits : @environment.Limits,
  port : NativeRegisteredSdkPort?,
) -> Result[NativeModelHttpInstallation, NativeClientModelHttpIssue] {
  guard port is Some(_) else { return Err(Dispatch(@model.InvalidProvider)) }
  self.admit_registered_sdk_model_original_in_original_read(
    runtime, occurrence, execution, dependencies, original, limits, port,
  )
}

///|
fn NativeLocalJournalCapture::admit_registered_sdk_model_original_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  occurrence : @host.ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  dependencies : @environment.SingleAttemptModelDependencies,
  original : NativeRegisteredSdkModelOriginal,
  limits : @environment.Limits,
  port : NativeRegisteredSdkPort?,
) -> Result[NativeModelHttpInstallation, NativeClientModelHttpIssue] {
  guard original.profile.sdk is Some(_) &&
    original.profile.completion_basis == "generation_finish" &&
    original.route.endpoint.has_prefix("https://") else {
    return Err(Dispatch(@model.InvalidProvider))
  }
  if self.require_model_http_runtime_in_original_read(runtime, transport=false)
    is Err(issue) {
    return Err(issue)
  }
  self
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    let task = @environment.model_execution_task(execution)
    let (implementation, capability) = match
      prepare_registered_sdk_structured_model_capability(
        operations,
        task,
        original,
        {
          record_headers: 12L,
          reference_slots: 48L,
          scalar_words: 10L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        },
      ) {
      Ok(Ok(value)) => value
      Ok(Err(issue)) => return Ok(Err(issue))
      Err(issue) => return Err(issue)
    }
    let provider = match
      @model.admit_structured_model_provider(
        capability,
        original.route,
        execution,
        dependencies,
        original.profile,
        // The existing async adapter uses the Task's checked dependencies.
        // They are not issued by the physical SDK.
        (_, prompt) => @environment.model_chat_instructions(prompt) is Some(_),
      ) {
      Ok(provider) => provider
      Err(issue) => return Ok(Err(registered_sdk_structured_model_issue(issue)))
    }
    let run_policy = match
      read_native_model_http_run_policy(
        host.session.settings,
        Some(original.policy_file),
        original.credential_file,
        original.response,
        occurrence,
        execution,
        original.binding,
        limits,
        operations,
      ) {
      Ok(value) => value
      Err(PolicyOriginal(issue)) => return Err(issue)
      Err(PolicyEgress(issue)) =>
        return Ok(Err(NativeClientModelHttpIssue::Egress(issue)))
    }
    Ok(
      Ok({
        capture: self,
        runtime,
        execution,
        implementation,
        binding: original.binding,
        provider,
        response: original.response,
        profile: original.profile,
        post_headers: None,
        credential: None,
        run_policy,
        cooperative: port.map(port => RegisteredCooperative(port)),
      }),
    )
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(result => result)
}

///|
fn NativeModelHttpInstallation::start_registered_model_preflight(
  self : Self,
  port : NativeRegisteredSdkPort,
  request : @model.ModelRequest,
  quantities : @resources.QuantityAmounts,
  max_frames : Int32,
  retain : (NativeClientModelHttpPlan) -> Unit,
  full_evaluation : Bool,
) -> Result[@model.ModelRequestPreflight, @model.ModelExecutionIssue] {
  let limits = @environment.model_response_profile_limits(self.response)
  @model.start_admitted_structured_sdk_projection(
    self.provider,
    request,
    self.response,
    self.profile,
    limits.request_bytes,
    limits.parse_nodes,
    limits.parse_depth,
    max_frames,
    limits.parse_work,
  )
  .map_err(native_model_http_projection_issue)
  .map(projection => {
    let child : Ref[NativeRegisteredSdkPreparation?] = Ref(None)
    let evidence = Ref(None)
    {
      advance: () => {
        if child.val is Some(physical) {
          return (physical.advance)().bind(result => {
            match result {
              None => Ok(@model.PreflightWait)
              Some(prepared) => {
                let handoff : NativeClientModelHttpPlan = {
                  request,
                  original: RegisteredRequest(prepared),
                  installation: self,
                  attempted: false,
                  start: None,
                }
                @model.bound_structured_model_async_request_plan(
                  self.provider,
                  request,
                  prepared.wire_bytes,
                  quantities,
                  self.response,
                  self.profile,
                  entry => handoff.take_start(entry),
                  (call, receipt, bytes) => {
                    (prepared.read_decoded)(call, receipt, bytes).map(report => {
                      @model.project_saved_sdk_response(self.response, report)
                    })
                  },
                  evidence?=evidence.val,
                ).map(plan => {
                  retain(handoff)
                  @model.PreflightPrepared(plan)
                })
              }
            }
          })
        }
        @model.advance_chat_projection(projection)
        .map_err(native_model_http_projection_issue)
        .bind(result => {
          match result {
            None => Ok(@model.PreflightContinue)
            Some(input) => {
              guard @environment.model_task_generation_config(request.task)
                is Some(generation) else {
                return Err(@model.InvalidProvider)
              }
              let policy = (
                @environment.model_task_model_selector(request.task),
                generation.temperature,
                generation.top_p,
                generation.max_output_tokens,
                generation.seed_requested,
              )
              port(self.provider, input, policy).map(physical => {
                if full_evaluation {
                  evidence.val = projection.physical_evidence()
                }
                child.val = Some(physical)
                @model.retire_chat_projection(projection)
                @model.PreflightWait
              })
            }
          }
        })
      },
      cleanup: () => {
        evidence.val = None
        match child.val {
          None => {
            @model.retire_chat_projection(projection)
            true
          }
          Some(physical) => (physical.cleanup)()
        }
      },
    }
  })
}

///|
pub type NativeRegisteredModelRecoverySelector = (
  @host.ClientInferPlanGraph,
  @environment.ModelTaskLimits,
  Bool,
) -> Result[NativeRegisteredSdkModelRecovery?, NativeClientModelHttpIssue]

///|
/// Bind the runtime port to the exact graph restored for this occurrence.
fn NativeLocalJournalCapture::prepare_registered_sdk_recovery_provider(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  saved : NativeRegisteredSdkModelRecovery,
  graph : @host.ClientInferPlanGraph,
  limits : @environment.Limits,
  lend_transport~ : Bool,
) -> Result[
  (NativeSavedModelProvider, @publication.RunEvidenceValue),
  NativeClientModelHttpIssue,
] {
  let execution = @host.client_infer_plan_graph_execution_contract(graph)
  guard !lend_transport || saved.port is Some(_) else {
    return Err(Dispatch(@model.InvalidProvider))
  }
  self
  .admit_registered_sdk_model_original_in_original_read(
    runtime,
    graph.occurrence,
    execution,
    saved.dependencies,
    saved.original,
    limits,
    if lend_transport {
      saved.port
    } else {
      None
    },
  )
  .map(installation => {
    (SavedRegisteredModel(installation), installation.binding)
  })
}
