///|
pub(all) enum ResidentRetainedExecutionIssue {
  Host(ResidentHostIssue)
  Input(@output.NativeRemoteRetainedTaskInputIssue)
  Compute(ResidentSourceComputeIssue)
  Inventory(@publication.PublicationInventoryIssue)
  EffectMaterials(@host.ClientEffectRunMaterialsIssue)
  EffectDispatch(@host.ClientEffectSourceDispatchIssue)
}

///|
/// Pre-admission failure leaves the pinned borrow with its caller. Once a
/// Runtime has acquired input cleanup, a failed close retains that same
/// Runtime here. Neither case permits another attempt or Source acquisition.
pub(all) struct ResidentRetainedExecutionFailure {
  issue : ResidentRetainedExecutionIssue
  pending_runtime : @runtime.NativeRemoteRuntime?
}

///|
fn retained_execution_failed(
  issue : ResidentRetainedExecutionIssue,
) -> ResidentRetainedExecutionFailure {
  { issue, pending_runtime: None, }
}

///|
fn retained_execution_failed_after_runtime(
  runtime : @runtime.NativeRemoteRuntime,
  issue : ResidentRetainedExecutionIssue,
) -> Result[ResidentExecuted, ResidentRetainedExecutionFailure] {
  match runtime.close() {
    Ok(_) => Err(retained_execution_failed(issue))
    Err(_) => Err({ issue, pending_runtime: Some(runtime), })
  }
}

///|
fn retained_execution_source(
  admission : ResidentRunAdmission,
  configuration : ResidentSourceComputeConfiguration,
) -> Result[(String, String), ResidentRetainedExecutionIssue] {
  guard admission.source is Some((source_ref, source_contract_cid)) &&
    configuration.source.source_ref == source_ref &&
    configuration.source.source_contract_cid == source_contract_cid else {
    return Err(Compute(Source(ForeignInput)))
  }
  Ok((source_ref, source_contract_cid))
}

///|
fn validate_resident_retained_receiver(
  input : @output.NativeRemoteRetainedTaskInput,
  binding : @remote.RemoteInputBinding,
  request : @remote.DispatchRequest,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  current : @output.NativeRemoteRetainedInputCurrent,
) -> Result[Unit, @output.NativeRemoteRetainedTaskInputIssue] {
  let expected = @output.native_remote_retained_task_input_binding(input)
  if @remote.remote_input_binding_body(binding) !=
    @remote.remote_input_binding_body(expected) ||
    !@remote.remote_input_binding_matches_dispatch(expected, request) {
    return Err(InvalidBinding)
  }
  @output.validate_native_remote_retained_task_input_borrow(
    input, material, current,
  )
}

///|
/// Execute the exact saved consumer envelope in the existing holder. Its
/// restore-input port reissues the checked edge against these rebuilt materials
/// and re-admits the saved binding against live producer and Transfer Owners.
/// It creates no physical borrow, reservation or dispatch acceptance.
/// The holder keeps the producer, receiver and their cleanup duties separate.
pub fn execute_resident_retained_attempt(
  journal : @journal.Journal,
  execution : ResidentExecution,
  admission : ResidentRunAdmission,
  configuration : ResidentSourceComputeConfiguration,
  restore_input : (@host.ClientRunMaterials, @remote.RemoteInputBinding) -> Result[
    @output.NativeRemoteRetainedTaskInput,
    @output.NativeRemoteRetainedTaskInputIssue,
  ],
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  codec : @output.NativeRemoteStandardRowCodec,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  current : @output.NativeRemoteRetainedInputCurrent,
  attempt_identity : String,
  claimant : String,
  current_time : () -> String,
  executor_entry : ((String) -> Bool)?,
  release_retired_input~ : (() -> Bool)? = None,
) -> Result[ResidentExecuted, ResidentRetainedExecutionFailure] {
  execute_resident_retained_original_attempt(
    journal,
    execution,
    admission,
    configuration,
    restore_input,
    material,
    codec,
    input_limits,
    current,
    attempt_identity,
    claimant,
    current_time,
    executor_entry,
    release_retired_input,
    None,
  )
}

///|
fn execute_resident_retained_original_attempt(
  journal : @journal.Journal,
  execution : ResidentExecution,
  admission : ResidentRunAdmission,
  configuration : ResidentSourceComputeConfiguration,
  restore_input : (@host.ClientRunMaterials, @remote.RemoteInputBinding) -> Result[
    @output.NativeRemoteRetainedTaskInput,
    @output.NativeRemoteRetainedTaskInputIssue,
  ],
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  codec : @output.NativeRemoteStandardRowCodec,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  current : @output.NativeRemoteRetainedInputCurrent,
  attempt_identity : String,
  claimant : String,
  current_time : () -> String,
  executor_entry : ((String) -> Bool)?,
  release_retired_input : (() -> Bool)?,
  placed : ResidentPlacedRetainedInput?,
) -> Result[ResidentExecuted, ResidentRetainedExecutionFailure] {
  execute_resident_retained_attempt_owned(
    journal,
    execution,
    material,
    current,
    attempt_identity,
    claimant,
    executor_entry,
    (request, binding, materials) => {
      // A placed edge was admitted from this exact envelope. Its output
      // preparation is owned by that CheckedDAG occurrence, even when a
      // second compilation would yield the same logical identity.
      let rebuilt = match placed {
        Some(value) => value.materials
        None =>
          match rebuild_materials(admission, request, materials) {
            Ok(value) => value
            Err(refusal) =>
              return Err(retained_execution_failed(Host(Refused(refusal))))
          }
      }
      match retained_execution_source(admission, configuration) {
        Ok(_) => ()
        Err(issue) => return Err(retained_execution_failed(issue))
      }
      let input = match restore_input(rebuilt, binding) {
        Ok(value) => value
        Err(issue) => return Err(retained_execution_failed(Input(issue)))
      }
      match
        validate_resident_retained_receiver(
          input, binding, request, material, current,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(retained_execution_failed(Input(issue)))
      }
      let (configuration, input_limits) = if placed is Some(placed) {
        let budget_cid = @remote.dispatch_request_budget_cid(request)
        guard execution.budgets
          .iter()
          .find_first(budget => {
            @remote.remote_dispatch_budget_cid(budget) == budget_cid
          })
          is Some(budget) else {
          return Err(
            retained_execution_failed(Host(Runtime(BudgetUnsupported))),
          )
        }
        let transfer = @host.client_retained_task_route_transfer(placed.route)
        let manifest = @transfer.request_manifest(transfer)
        guard @output.native_remote_retained_compute_limits(
            @host.prepared_client_checked_row_ceiling(rebuilt.prepared),
            manifest.row_count,
            budget,
          )
          is Some(limits) &&
          limits.accepts_input(
            manifest.referenced_bytes,
            @transfer.request_max_bytes(transfer),
          ) else {
          return Err(retained_execution_failed(Host(Runtime(CapacityRejected))))
        }
        // Reserve the exact original manifest's byte allowance. The shared
        // ceiling controls admission, while the engine and actual decoder
        // must fit simultaneously in this receiver's installed Ledger.
        let decoder = @output.native_remote_placed_file_decoder_limits(
          manifest.row_count,
          manifest.referenced_bytes.to_int(),
        )
        guard @output.native_remote_standard_transfer_source_capacity(decoder)
          is Some(decoding) &&
          resident_retained_engine_fits(
            configuration.source.ledger,
            configuration.source.memory_bytes,
            decoding,
          ) else {
          return Err(retained_execution_failed(Host(Runtime(CapacityRejected))))
        }
        (
          placed_retained_compute_configuration(configuration, limits, decoding),
          decoder,
        )
      } else {
        (configuration, input_limits)
      }
      let compute_failure : Ref[ResidentSourceComputeIssue?] = Ref(None)
      let (executor, task) = match
        install_resident_retained_consumer(
          rebuilt,
          configuration,
          input,
          material,
          request,
          codec,
          input_limits,
          current,
          execution.limits.output,
          Some(issue => compute_failure.val = Some(issue)),
          release_retired_input,
          placed,
        ) {
        Ok(value) => value
        Err(issue) => return Err(retained_execution_failed(Compute(issue)))
      }
      let result_definition_cid = match
        resident_single_task_result_definition(rebuilt.prepared, task) {
        Ok(value) => value
        Err(Inventory(issue)) =>
          return Err(retained_execution_failed(Inventory(issue)))
        Err(issue) =>
          return Err(retained_execution_failed(Compute(Source(issue))))
      }
      Ok({
        input,
        executor,
        result_definition_cid,
        compute_failure,
        run_current: () => {
          @resident.check_resident_materials_current(rebuilt, current_time())
          is Ok(_)
        },
      })
    },
    saved_dispatch=placed.map(value => value.dispatch),
  )
}

///|
/// The installed Native engine is independent of the portable Dispatch budget
/// projection. Check the receiver's shared Ledger before an executor can claim
/// a start. Control uses the minimum decoder quote until the manifest arrives.
pub fn resident_retained_engine_fits(
  ledger : @resources.LedgerLimits,
  engine_bytes : Int64,
  decoder : @output.NativeRemoteStandardTransferSourceCapacity,
) -> Bool {
  engine_bytes > 0L &&
  decoder.retained_bytes <= ledger.retained_bytes &&
  decoder.execution_bytes <= ledger.execution_bytes &&
  engine_bytes < ledger.execution_bytes - decoder.execution_bytes
}

///|
/// Keep the original executor and all its guards. The admitted profile
/// supplies the physical ceilings and the existing estimates spend only the
/// part of the receiver Ledger left after decoding.
fn placed_retained_compute_configuration(
  configuration : ResidentSourceComputeConfiguration,
  limits : @output.NativeRemotePlacedFileLimits,
  decoding : @output.NativeRemoteStandardTransferSourceCapacity,
) -> ResidentSourceComputeConfiguration {
  let { source, dispatch, imports, estimates, .. } = configuration
  let rows = limits.compute.capacity.max_rows
  {
    ..configuration,
    dispatch: {
      ..dispatch,
      capacity: limits.compute.capacity,
      join_validation: limits.join_validation,
      local_execution: {
        ..dispatch.local_execution,
        rows: { ..dispatch.local_execution.rows, max_rows: rows, },
      },
      native: {
        ..dispatch.native,
        physical: {
          ..dispatch.native.physical,
          max_rows: rows,
          max_cells: limits.cell_entries,
          max_nodes: limits.decoder.values.max_nodes,
        },
      },
      transport: { ..dispatch.transport, max_rows: rows, },
    },
    imports: { ..imports, max_rows: rows, max_cells: limits.cell_entries, },
    estimates: estimates.map(estimate => {
      let capacity = estimate.native_capacity
      {
        ..estimate,
        native_capacity: {
          ..capacity,
          retained_bytes: Int64::min(
            capacity.retained_bytes,
            source.ledger.retained_bytes - decoding.retained_bytes,
          ),
          execution_bytes: Int64::min(
            capacity.execution_bytes,
            source.ledger.execution_bytes - decoding.execution_bytes,
          ),
        },
      }
    }),
  }
}

///|
/// Execute the original saved Effect consumer envelope. Rebuilding materials
/// preserves the original Run and authorization lifetime. Input restoration
/// must use the existing producer/receiver Owners; it creates no new dispatch,
/// borrow or reservation. Computation completion does not publish an Effect
/// Result or imply approval: its private output remains owned by Runtime.
// Profile-bound materials require independent producer context; absent context
// remains an ordinary Owner refusal, never a request copied from candidate wire.
pub fn execute_resident_effect_retained_attempt(
  journal : @journal.Journal,
  execution : ResidentExecution,
  admission : ResidentRunAdmission,
  effect_limits : @host.ClientEffectComputationLimits,
  configuration : ResidentSourceComputeConfiguration,
  restore_input : (@host.ClientEffectRunMaterials, @remote.RemoteInputBinding) -> Result[
    @output.NativeRemoteRetainedTaskInput,
    @output.NativeRemoteRetainedTaskInputIssue,
  ],
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  codec : @output.NativeRemoteStandardRowCodec,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  current : @output.NativeRemoteRetainedInputCurrent,
  attempt_identity : String,
  claimant : String,
  current_time : () -> String,
  executor_entry : ((String) -> Bool)?,
  retain_computation? : (ResidentSourceCompute) -> Unit,
  producer_context~ : (@journal.Journal, @remote.DispatchRequest)? = None,
) -> Result[ResidentExecuted, ResidentRetainedExecutionFailure] {
  execute_resident_retained_attempt_owned(
    journal,
    execution,
    material,
    current,
    attempt_identity,
    claimant,
    executor_entry,
    (request, binding, wire) => {
      let rebuilt = match
        (match producer_context {
          Some((producer_journal, producer)) =>
            retained_effect_consumer_materials(
              producer_journal, producer, request, wire, admission, effect_limits,
            )
          None =>
            retained_effect_direct_materials(
              wire, request, admission, effect_limits,
            )
        }) {
        Ok(value) => value
        Err(issue) => return Err(retained_execution_failed(issue))
      }
      let fragment = match @host.issue_client_effect_task_fragment(rebuilt, 1) {
        Ok(value) => value
        Err(issue) =>
          return Err(retained_execution_failed(EffectDispatch(issue)))
      }
      if @remote.dispatch_request_task_scope(request) !=
        (
          @publication.publication_contract_identity(rebuilt.run_definition),
          @host.client_task_fragment_node_id(fragment),
        ) {
        return Err(retained_execution_failed(Input(InvalidBinding)))
      }
      let (source_ref, source_contract_cid) = match
        retained_execution_source(admission, configuration) {
        Ok(value) => value
        Err(issue) => return Err(retained_execution_failed(issue))
      }
      // Resolve the original checked Source before restoring any receiver.
      match
        prepare_resident_effect_source_requirement(
          rebuilt.prepared,
          0,
          0,
          configuration.installed_contracts,
          configuration.values_body,
          Some(configuration.source.fragment_contract_body),
          source_ref,
          source_contract_cid,
          max_rows=configuration.query_receive.max_rows,
        ) {
        Ok(_) => ()
        Err(issue) =>
          return Err(retained_execution_failed(Compute(Source(issue))))
      }
      let input = match restore_input(rebuilt, binding) {
        Ok(value) => value
        Err(issue) => return Err(retained_execution_failed(Input(issue)))
      }
      match
        validate_resident_retained_receiver(
          input, binding, request, material, current,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(retained_execution_failed(Input(issue)))
      }
      let compute_failure : Ref[ResidentSourceComputeIssue?] = Ref(None)
      let executor = match
        install_resident_effect_retained_compute_executor(
          rebuilt,
          configuration,
          input,
          material,
          request,
          codec,
          input_limits,
          current,
          execution.limits.output,
          observe_failure=issue => compute_failure.val = Some(issue),
          retain_computation?,
        ) {
        Ok(value) => value
        Err(issue) => return Err(retained_execution_failed(Compute(issue)))
      }
      Ok({
        input,
        executor,
        result_definition_cid: None,
        compute_failure,
        run_current: () => {
          @host.client_effect_run_start_current(
            rebuilt.allowed,
            rebuilt.run_definition,
            current_time(),
          )
        },
      })
    },
  )
}

///|
// The legacy direct path has no independent original producer context. A
// candidate's absent request cannot select a trusted absent expected request.
fn retained_effect_direct_materials(
  body : String,
  consumer : @remote.DispatchRequest,
  admission : ResidentRunAdmission,
  limits : @host.ClientEffectComputationLimits,
) -> Result[@host.ClientEffectRunMaterials, ResidentRetainedExecutionIssue] {
  let materials = match
    @host.admit_client_effect_run_materials(
      body,
      @remote.dispatch_request_task_scope(consumer).0,
      admission.expressions,
      admission.operations,
      admission.manifests,
      @host.explicit_client_effect_material_limits(admission.limits),
      limits,
      graph=false,
      before_typed_environment=None,
      before_compilation=None,
    ) {
    Ok(value) => value
    Err(issue) => return Err(EffectMaterials(issue))
  }
  if materials.normalization is Some(_) {
    return Err(EffectMaterials(Normalization(UnverifiedOriginalMaterials)))
  }
  Ok(materials)
}

///|
priv struct ResidentRetainedExecutionPlan {
  input : @output.NativeRemoteRetainedTaskInput
  executor : @output.NativeRemoteStandardTaskExecutor
  result_definition_cid : String?
  compute_failure : Ref[ResidentSourceComputeIssue?]
  run_current : () -> Bool
}

///|
// Material families prepare their existing checked Owner; the journal,
// physical start, completion and cleanup boundary is shared.
fn execute_resident_retained_attempt_owned(
  journal : @journal.Journal,
  execution : ResidentExecution,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  current : @output.NativeRemoteRetainedInputCurrent,
  attempt_identity : String,
  claimant : String,
  executor_entry : ((String) -> Bool)?,
  prepare : (@remote.DispatchRequest, @remote.RemoteInputBinding, String) -> Result[
    ResidentRetainedExecutionPlan,
    ResidentRetainedExecutionFailure,
  ],
  saved_dispatch~ : @remote.RemotePollDispatch? = None,
) -> Result[ResidentExecuted, ResidentRetainedExecutionFailure] {
  let dispatch = match saved_dispatch {
    Some(value) => value
    None => {
      let envelope = match journal.dispatch_envelope(attempt_identity) {
        Ok(Some(value)) => value
        Ok(None) => return Err(retained_execution_failed(Host(EnvelopeMissing)))
        Err(issue) =>
          return Err(retained_execution_failed(Host(Journal(issue))))
      }
      match @remote.admit_remote_poll_dispatch_json(envelope) {
        Ok(value) => value
        Err(_) => return Err(retained_execution_failed(Host(EnvelopeMissing)))
      }
    }
  }
  let request = @remote.remote_poll_dispatch_request(dispatch)
  guard @remote.remote_poll_dispatch_run_materials(dispatch) is Some(materials) &&
    @remote.dispatch_request_attempt_identity(request) is Ok(identity) &&
    identity == attempt_identity else {
    return Err(retained_execution_failed(Host(EnvelopeMissing)))
  }
  let binding = @remote.remote_poll_dispatch_input_binding(dispatch)
  if @transfer_client.destination_material_use_reader_id(material) !=
    @remote.dispatch_request_identity(request) {
    return Err(retained_execution_failed(Input(ForeignTransfer)))
  }
  match journal.require(request) {
    Ok(_) => ()
    Err(issue) => return Err(retained_execution_failed(Host(Journal(issue))))
  }
  let plan = match prepare(request, binding, materials) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let input = plan.input
  let executor = plan.executor
  let result_definition_cid = plan.result_definition_cid
  let compute_failure = plan.compute_failure
  let accepted_run_current = (plan.run_current)()
  let runtime = match
    @output.open_native_remote_standard_site_runtime(
      execution.site,
      execution.active_runtime,
      execution.operation_capability_cid,
      execution.issuer_capability_cid,
      [executor],
      journal,
      execution.bundles,
      execution.budgets,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(retained_execution_failed(Compute(Source(Standard(issue)))))
  }
  match
    runtime.guard_executor_start(() => {
      accepted_run_current &&
      (plan.run_current)() &&
      @output.validate_native_remote_retained_task_input_borrow(
        input, material, current,
      )
      is Ok(_)
    }) {
    Ok(_) => ()
    Err(issue) =>
      return retained_execution_failed_after_runtime(
        runtime,
        Host(Runtime(issue)),
      )
  }
  match runtime.claim_starts_as(claimant) {
    Ok(_) => ()
    Err(issue) =>
      return retained_execution_failed_after_runtime(
        runtime,
        Host(Runtime(issue)),
      )
  }
  match executor_entry {
    Some(observer) =>
      match runtime.observe_executor_entry(observer) {
        Ok(_) => ()
        Err(issue) =>
          return retained_execution_failed_after_runtime(
            runtime,
            Host(Runtime(issue)),
          )
      }
    None => ()
  }
  match runtime.start(request, binding) {
    Ok(completion) =>
      Ok({ runtime, completion, request, result_definition_cid, })
    Err(@runtime.StartAuthorizationRejected) =>
      retained_execution_failed_after_runtime(
        runtime,
        Host(Refused(@resident.NotCurrent)),
      )
    Err(issue) =>
      retained_execution_failed_after_runtime(
        runtime,
        match compute_failure.val {
          Some(cause) => Compute(cause)
          None => Host(Runtime(issue))
        },
      )
  }
}
