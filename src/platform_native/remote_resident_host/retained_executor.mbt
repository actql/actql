///|
/// Install the original checked consumer in the existing remote Runtime.
/// Registration performs no acquisition, capture or physical input read. The
/// fixed factory opens its owned borrow only after Runtime admission, current
/// authorization and the exclusive start claim. Output release returns the
/// consumer borrow. After a durable independent file handoff, the optional
/// retained-input cleanup callback reclaims the existing receiver Owner.
pub fn install_resident_retained_compute_executor(
  materials : @host.ClientRunMaterials,
  configuration : ResidentSourceComputeConfiguration,
  input : @output.NativeRemoteRetainedTaskInput,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  dispatch : @remote.DispatchRequest,
  codec : @output.NativeRemoteStandardRowCodec,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  current : @output.NativeRemoteRetainedInputCurrent,
  output_limits : @output.NativeRemoteStandardTaskLimits,
  observe_failure? : (ResidentSourceComputeIssue) -> Unit,
  release_retired_input~ : (() -> Bool)? = None,
) -> Result[
  @output.NativeRemoteStandardTaskExecutor,
  ResidentSourceComputeIssue,
] {
  install_resident_retained_consumer(
    materials,
    configuration,
    input,
    material,
    dispatch,
    codec,
    input_limits,
    current,
    output_limits,
    observe_failure,
    release_retired_input,
    None,
  ).map(pair => pair.0)
}

///|
fn install_resident_retained_consumer(
  materials : @host.ClientRunMaterials,
  configuration : ResidentSourceComputeConfiguration,
  input : @output.NativeRemoteRetainedTaskInput,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  dispatch : @remote.DispatchRequest,
  codec : @output.NativeRemoteStandardRowCodec,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  current : @output.NativeRemoteRetainedInputCurrent,
  output_limits : @output.NativeRemoteStandardTaskLimits,
  observe_failure : ((ResidentSourceComputeIssue) -> Unit)?,
  release_retired_input : (() -> Bool)?,
  placed : ResidentPlacedRetainedInput?,
) -> Result[
  (@output.NativeRemoteStandardTaskExecutor, Int32),
  ResidentSourceComputeIssue,
] {
  guard resident_checked_task_index(materials, dispatch) is Some(consumer_task) &&
    resident_retained_task_selection(materials.prepared, consumer_task)
    is Some(selection) else {
    return Err(UnsupportedGraph)
  }
  let (definition_cid, task_key) = @remote.dispatch_request_task_scope(dispatch)
  install_resident_retained_executor_owned(
    configuration,
    input,
    dispatch,
    definition_cid,
    task_key,
    consumer_task,
    output_limits,
    release_retired_input,
    () => {
      let open = placed_input_rows => {
        open_checked_resident_retained_compute(
          materials.prepared,
          selection,
          configuration,
          input,
          material,
          dispatch,
          codec,
          input_limits,
          current,
          None,
          placed_input_rows~,
        )
      }
      match placed {
        Some(owner) =>
          // The placed receiver has verified the Dispatch budget and Transfer
          // manifest and installed their compute row ceiling in the dispatch.
          owner.open_current_compute(() => {
            open(Some(configuration.dispatch.capacity.max_rows))
          })
        None => open(None)
      }
    },
    observe_failure,
    placed~,
  ).map(executor => (executor, consumer_task))
}

///|
/// Register the original Effect computation consumer with the existing remote
/// Runtime. The factory borrows its independent receiver holding only after
/// admission, current authorization and the exclusive start claim. It does not
/// approve or apply an Effect; task output and cleanup stay with Runtime.
pub fn install_resident_effect_retained_compute_executor(
  materials : @host.ClientEffectRunMaterials,
  configuration : ResidentSourceComputeConfiguration,
  input : @output.NativeRemoteRetainedTaskInput,
  material : @transfer_client.NativeRemoteDestinationMaterialUse,
  dispatch : @remote.DispatchRequest,
  codec : @output.NativeRemoteStandardRowCodec,
  input_limits : @output.NativeRemoteStandardTransferSourceLimits,
  current : @output.NativeRemoteRetainedInputCurrent,
  output_limits : @output.NativeRemoteStandardTaskLimits,
  observe_failure? : (ResidentSourceComputeIssue) -> Unit,
  release_retired_input~ : (() -> Bool)? = None,
  retain_computation? : (ResidentSourceCompute) -> Unit,
) -> Result[
  @output.NativeRemoteStandardTaskExecutor,
  ResidentSourceComputeIssue,
] {
  let fragment = match @host.issue_client_effect_task_fragment(materials, 1) {
    Ok(value) => value
    Err(_) => return Err(UnsupportedGraph)
  }
  let definition_cid = @publication.publication_contract_identity(
    materials.run_definition,
  )
  let task_key = @host.client_task_fragment_node_id(fragment)
  if @remote.dispatch_request_task_scope(dispatch) != (definition_cid, task_key) {
    return Err(Source(ForeignInput))
  }
  install_resident_retained_executor_owned(
    configuration,
    input,
    dispatch,
    definition_cid,
    task_key,
    1,
    output_limits,
    release_retired_input,
    () => {
      open_resident_effect_retained_compute(
        materials, configuration, input, material, dispatch, codec, input_limits,
        current,
      ).map(owner => {
        match retain_computation {
          Some(retain) => retain(owner)
          None => ()
        }
        owner
      })
    },
    observe_failure,
  )
}

///|
// Both prepared owners enter the same physical factory and cleanup path.
fn install_resident_retained_executor_owned(
  configuration : ResidentSourceComputeConfiguration,
  input : @output.NativeRemoteRetainedTaskInput,
  dispatch : @remote.DispatchRequest,
  definition_cid : String,
  task_key : String,
  consumer_task : Int32,
  output_limits : @output.NativeRemoteStandardTaskLimits,
  release_retired_input : (() -> Bool)?,
  open_consumer : () -> Result[
    ResidentSourceCompute,
    (ResidentSourceComputeIssue, @output.NativeRemoteStandardInputFailure),
  ],
  observe_failure : ((ResidentSourceComputeIssue) -> Unit)?,
  placed~ : ResidentPlacedRetainedInput? = None,
) -> Result[
  @output.NativeRemoteStandardTaskExecutor,
  ResidentSourceComputeIssue,
] {
  if !@output.native_remote_retained_task_dispatch_matches(input, dispatch) {
    return Err(Source(ForeignInput))
  }
  let binding = @output.native_remote_retained_task_input_binding(input)
  // A completed consumer must retain its exact output independently of the
  // process-local Compute owner. Reuse the same physical file/custody path as
  // the producer; never reacquire input to reconstruct a lost completion.
  guard configuration.source.retained_output_root is Some(output_root) else {
    return Err(Source(UnsupportedSource))
  }
  let output_storage = () => {
    @retained_file.begin_native_retained_task_file(
      output_root,
      @remote.dispatch_request_identity(dispatch)[7:].to_owned(),
      output_limits.max_retained_bytes,
    ).map_err(_ => "consumer-output-storage")
  }
  let factory = match
    @output.register_native_remote_standard_dispatch_run_factory(
      dispatch,
      binding,
      () => {
        let consumer = match open_consumer() {
          Ok(value) => value
          Err((issue, cleanup)) => {
            match observe_failure {
              Some(observer) => observer(issue)
              None => ()
            }
            return Err(cleanup)
          }
        }
        // The independent file must be durably handed off before retiring the
        // Compute/input owner. A pending cleanup remains owned by the output.
        Ok(
          @output.prepare_native_remote_standard_captured_run_owner(
            consumer.compute,
            () => {
              if placed is Some(owner) {
                owner.borrowed_current.val = None
              }
              consumer.close()
            },
            () => true,
            output_storage=Some(output_storage),
            retire_run_after_file_handoff=release_retired_input is Some(_),
            retired_input_cleanup=release_retired_input,
            confirm_output=placed.map(owner => {
              () => owner.confirm_current_output()
            }),
          ),
        )
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Source(Standard(issue)))
  }
  @output.install_native_remote_standard_bound_task_executor(
    definition_cid, task_key, consumer_task, factory, output_limits,
  ).map_err(issue => Source(Standard(issue)))
}
