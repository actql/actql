///|
priv struct NativeEffectMutationExtents {
  recovery : @local.ClientInstalledEffectOperationExtent
  logical_request : @local.ClientInstalledEffectOperationExtent
  finalized_request : @local.ClientInstalledEffectOperationExtent
  row_controls : @execution.ExecutionCapacity
  metadata : @execution.ExecutionCapacity
  target : @execution.ExecutionCapacity
  target_receive : @execution.ExecutionCapacity
  target_projection : @installed_effect.InstalledEffectReadInput?
  mutation : @local.ClientInstalledEffectOperationExtent
  max_http_response_bytes : Int32
}

///|
/// The registered target recipe's declared output is already retained by its
/// physical envelope. Its private parser workspace can start after transport
/// return on Preview, which owns this staged read on the same operation.
fn NativeEffectMutationExtents::preparation_read(
  self : Self,
  role : @installed_effect.InstalledEffectMutationReadRole,
  input : @installed_effect.InstalledEffectReadInput?,
) -> (@execution.ExecutionCapacity, @installed_effect.InstalledEffectReadInput?) {
  if role == Metadata {
    (self.metadata, input)
  } else if input is Some(_) || self.target_projection is None {
    (self.target, input)
  } else {
    (self.target_receive, self.target_projection)
  }
}

///|
fn registered_mutation_metadata_slot(index : Int32) -> Int32 {
  2 + index
}

///|
fn registered_mutation_commit_metadata_slot(
  count : Int32,
  index : Int32,
) -> Int32 {
  registered_mutation_metadata_slot(count + index)
}

///|
fn NativeEffectMutationExtents::operation_demand(
  self : Self,
  prepared : @host.PreparedClientEffectComputation,
  stage_index : Int32,
  effect_id : String,
  codec : @installed_effect.InstalledEffectMutationCodec,
) -> Result[
  @local.ClientInstalledEffectOperationDemand,
  @local.ClientInstalledManagedRunIssue,
] {
  let members = [self.recovery, self.recovery]
  for check in codec.describe {
    guard check.role == Metadata &&
      effect_mutation_operation_extent(check, self.metadata) is Ok(extent) else {
      return Err(Unsupported)
    }
    members.push(extent)
  }
  for index in 0..<codec.describe.length() {
    members.push(members[registered_mutation_metadata_slot(index)])
  }
  let rows = [self.logical_request, self.finalized_request, self.mutation]
  // The preview and the commit each own a distinct check. The latter must
  // not re-use the Preview's borrowed transport or its operation extent.
  for phase in 0..<2 {
    for recipe in codec.target_read_recipes {
      let (capacity, input) = if phase == 0 {
        self.preparation_read(recipe.role, recipe.input)
      } else if recipe.role != Metadata {
        (self.target, recipe.input)
      } else {
        (self.metadata, recipe.input)
      }
      guard effect_mutation_extent(
          recipe.operation,
          recipe.max_request_bytes,
          recipe.max_response_bytes,
          capacity,
          input,
        )
        is Ok(extent) else {
        return Err(Unsupported)
      }
      rows.push(extent)
    }
  }
  @local.prepare_installed_effect_operation_demand_with_controls(
    prepared,
    stage_index,
    effect_id,
    members,
    rows,
    self.row_controls,
  )
}

///|
fn effect_mutation_operation_extent(
  check : @installed_effect.InstalledEffectMutationRead,
  capacity : @execution.ExecutionCapacity,
) -> Result[
  @local.ClientInstalledEffectOperationExtent,
  @local.ClientInstalledManagedRunIssue,
] {
  let request = check.request
  effect_mutation_extent(
    request.operation,
    request.max_request_bytes,
    request.max_response_bytes,
    capacity,
    check.input,
  )
}

///|
fn effect_mutation_extent(
  operation : String,
  max_request_bytes : Int32,
  max_response_bytes : Int32,
  capacity : @execution.ExecutionCapacity,
  input : @installed_effect.InstalledEffectReadInput?,
) -> Result[
  @local.ClientInstalledEffectOperationExtent,
  @local.ClientInstalledManagedRunIssue,
] {
  let transfer = max_request_bytes.to_int64() +
    max_response_bytes.to_int64() +
    1L
  let initial = @local.prepare_installed_effect_operation_extent(
    operation, capacity, transfer, true,
  )
  guard input is Some(staged) else { return initial }
  guard @execution.add_execution_capacity(capacity, staged.maximum)
    is Some(full) else {
    return Err(InsufficientCapacity)
  }
  initial.bind(first => {
    @local.prepare_installed_effect_operation_extent(
      operation, full, transfer, true,
    ).bind(maximum => {
      @local.prepare_installed_effect_staged_extent(first, maximum)
    })
  })
}

///|
/// Grow only the already spent read. The Plan checks the original coordinate,
/// transfer and ceiling before the connector can construct its projection.
fn fund_mutation_read_input(
  body : @local.ClientInstalledEffectOperationBorrow,
  check : @installed_effect.InstalledEffectMutationRead,
  initial : @execution.ExecutionCapacity,
  response : Bytes,
  receive_returned : Bool,
) -> Result[Unit, @local.ClientInstalledManagedRunIssue] {
  let quote = match check.input_capacity(response) {
    Ok(None) => return Ok(())
    Ok(Some(extra)) => extra
    Err(_) => return Err(InsufficientCapacity)
  }
  guard registered_mutation_preview_input_capacity(
      check.role,
      initial,
      quote,
      receive_returned,
    )
    is Some(total) else {
    return Err(InsufficientCapacity)
  }
  let request = check.request
  effect_mutation_extent(
    request.operation,
    request.max_request_bytes,
    request.max_response_bytes,
    total,
    None,
  ).bind(input => @local.begin_installed_effect_operation_input(body, input))
}

///|
fn registered_mutation_preview_input_capacity(
  role : @installed_effect.InstalledEffectMutationReadRole,
  receive : @execution.ExecutionCapacity,
  projection : @execution.ExecutionCapacity,
  receive_returned : Bool,
) -> @execution.ExecutionCapacity? {
  if !receive_returned {
    return @execution.add_execution_capacity(receive, projection)
  }
  // The original receipt and cleanup backing survive its transport return.
  // A Metadata check returns only a decision. Its refreshed catalog stays
  // inside the projector and needs the full peak only as workspace.
  let projection = if role == Metadata {
    @execution.project_preparation_capacity(projection, PeakAsWorkspace)
  } else {
    projection
  }
  @execution.preparation_sequence_capacity([receive, projection])
}

///|
fn project_registered_mutation_read(
  check : @installed_effect.InstalledEffectMutationRead,
  receipt : @connector_io.Receipt,
) -> @installed_effect.InstalledEffectTargetObservation? {
  let projected = (check.project)(receipt)
  match (check.role, projected) {
    (Metadata, Some(Verified | WriteDenied))
    | (Target | TargetOrNotFound, Some(Before(_, _, _) | Absent(_))) =>
      projected
    _ => None
  }
}

///|
fn native_effect_mutation_extents(
  codec : @installed_effect.InstalledEffectMutationCodec,
  binding_units : Int64,
  command : Bool,
  limits : @checkpoint.WireLimits,
  sizing : NativeSavedCreateTransportSizing,
) -> NativeEffectMutationExtents? {
  let recipe = codec.recipe
  let mutation_operation = recipe.operation
  guard !recipe.writes.is_empty() else { return None }
  // The common constructor needs a positive workspace extent even for a
  // bodyless DELETE, just as it does for the read operations below. Keep the
  // declared body limit and the actual transfer bound independent of it.
  let mut mutation_request = 1
  let mut mutation_response = 0
  let mut mutation_retained = 0L
  let mut mutation_execution = 0L
  let mut mutation_transfer = 0L
  for index, write in recipe.writes {
    guard !write.operation.is_empty() &&
      write.verb is (Post | Put | Patch | Delete) &&
      @connector_io.valid_credential_request_bytes(
        write.verb,
        0,
        write.max_request_bytes,
      ) &&
      write.max_response_bytes > 0 else {
      return None
    }
    for prior in 0..<index {
      if recipe.writes[prior].operation == write.operation {
        return None
      }
    }
    mutation_request = Int32::max(mutation_request, write.max_request_bytes)
    mutation_response = Int32::max(mutation_response, write.max_response_bytes)
    mutation_retained = Int64::max(
      mutation_retained,
      write.response.retained_bytes,
    )
    mutation_execution = Int64::max(
      mutation_execution,
      write.response.execution_bytes,
    )
    mutation_transfer = Int64::max(
      mutation_transfer,
      write.max_request_bytes.to_int64() +
      write.max_response_bytes.to_int64() +
      1L,
    )
  }
  let mut metadata_retained = 0L
  let mut metadata_peak = 0L
  let mut metadata_request = 1
  let mut metadata_response = 1
  let mut target_request = 1
  let mut target_response = 1
  let mut target_checks = 0
  let reads = []
  for check in codec.describe {
    reads.push(check.recipe())
  }
  for check in codec.target_read_recipes {
    reads.push(check)
  }
  for check in reads {
    if check.role != Metadata {
      target_request = Int32::max(target_request, check.max_request_bytes)
      target_response = Int32::max(target_response, check.max_response_bytes)
      target_checks += 1
    } else {
      metadata_retained = Int64::max(
        metadata_retained,
        check.capacity.retained_bytes,
      )
      metadata_peak = Int64::max(metadata_peak, check.capacity.execution_bytes)
      metadata_request = Int32::max(metadata_request, check.max_request_bytes)
      metadata_response = Int32::max(
        metadata_response,
        check.max_response_bytes,
      )
    }
  }
  guard @execution.execution_capacity(mutation_retained, mutation_execution)
    is Some(response) &&
    @execution.execution_capacity(metadata_retained, metadata_peak)
    is Some(metadata) &&
    @execution.execution_capacity(0L, 0L) is Some(zero) &&
    @execution.execution_capacity(
      recipe.finalization.retained_bytes,
      recipe.finalization.retained_bytes,
    )
    is Some(cold_row) else {
    return None
  }
  let storage = native_client_effect_storage_limits()
  let control = storage.control_wire_limits()
  guard @local.installed_described_effect_recipe_capacities(
      Some([
        (recipe.request, None, None),
        (recipe.target, None, None),
        (response, None, None),
        (metadata, None, None),
      ]),
      Some([zero, cold_row, zero]),
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      recipe.row_input.max_input_bytes,
      recipe.row_input.max_nodes,
      recipe.row_input.max_depth,
      mutation_request,
      mutation_response,
      target_checks > 0,
      target_request,
      target_response,
      metadata_request,
      metadata_response,
      sizing.secret_bytes,
      "Authorization: Bearer ".length(),
      sizing.response_header_bytes,
      storage.response_bytes,
      control.max_nodes,
      control.max_depth,
      binding_units,
      control_wire_bytes=Some(control.max_wire_bytes),
      response_buffer=sizing.response_buffer,
      metadata_on_child=true,
      target_on_child=target_checks > 0,
      metadata_occurrences=3 *
        Int32::max(
          1,
          if target_checks > 0 {
            codec.describe.length()
          } else {
            reads.length()
          },
        ),
      target_occurrences=if target_checks > 0 {
        3 * codec.target_read_recipes.length()
      } else {
        3
      },
    )
    is Ok([fixed, per_row, logical, write, row_controls, _, target, metadata]) &&
    installed_effect_command_workspace(sizing.secret_bytes, command)
    is Some(command_workspace) &&
    registered_mutation_target_preparation_capacity(
      target,
      if target_checks > 0 {
        Some(recipe.target)
      } else {
        None
      },
    )
    is Some((target_receive, target_projection)) &&
    registered_mutation_command_capacity(
      write, mutation_response, 0L, command_workspace, sizing,
    )
    is Some(write) &&
    registered_mutation_command_capacity(
      target,
      target_response,
      if target_checks > 0 {
        recipe.target.execution_bytes - recipe.target.retained_bytes
      } else {
        0L
      },
      command_workspace,
      sizing,
    )
    is Some(target) &&
    registered_mutation_command_capacity(
      target_receive, target_response, 0L, command_workspace, sizing,
    )
    is Some(target_receive) &&
    registered_mutation_command_capacity(
      metadata,
      metadata_response,
      metadata_peak - metadata_retained,
      command_workspace,
      sizing,
    )
    is Some(metadata) &&
    @local.prepare_installed_effect_host_input_capture_recipe_extent(
      mutation_operation,
      [fixed, per_row],
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(recovery) &&
    @local.prepare_installed_effect_operation_extent(
      mutation_operation, logical, 0L, false,
    )
    is Ok(logical_request) &&
    @local.prepare_installed_effect_operation_extent(
      mutation_operation,
      recipe.finalization,
      0L,
      false,
    )
    is Ok(finalized_request) &&
    @local.prepare_installed_effect_operation_extent(
      mutation_operation, write, mutation_transfer, true,
    )
    is Ok(mutation) else {
    return None
  }
  Some({
    recovery,
    logical_request,
    finalized_request,
    row_controls,
    metadata,
    target,
    target_receive,
    target_projection,
    mutation,
    max_http_response_bytes: Int32::max(
      mutation_response,
      Int32::max(metadata_response, target_response),
    ),
  })
}

///|
/// Registered transports await the command's returned output and finish the
/// original connection checks before constructing the HTTP receiver. The
/// original request and Grant/control reservations stay live in both stages.
/// Keep the secret and all other physical backing in the command stage, plus
/// the original response and its projector in the following stage. Hold the
/// resulting peak on the same occurrence until ordinary cleanup.
fn registered_mutation_command_capacity(
  physical : @execution.ExecutionCapacity,
  response_bytes : Int32,
  projection_workspace : Int64,
  command : @execution.ExecutionCapacity,
  sizing : NativeSavedCreateTransportSizing,
) -> @execution.ExecutionCapacity? {
  if command.execution_bytes == 0L {
    return Some(physical)
  }
  guard @execution.add_execution_capacity(physical, command)
    is Some(simultaneous) else {
    return None
  }
  guard command.retained_bytes == 0L &&
    projection_workspace >= 0L &&
    @local.installed_effect_http_response_construction_capacity(
      response_bytes,
      sizing.response_header_bytes,
      response_buffer=sizing.response_buffer,
    )
    is Some(receive) &&
    physical.retained_bytes >= receive.retained_bytes &&
    physical.execution_bytes >= receive.execution_bytes else {
    return Some(simultaneous)
  }
  let before_receive = physical.execution_bytes - receive.execution_bytes
  guard before_receive >= projection_workspace else {
    return Some(simultaneous)
  }
  let coheld = before_receive - projection_workspace
  guard coheld >= physical.retained_bytes - receive.retained_bytes &&
    @execution.checked_preparation_add_product(
      coheld,
      command.execution_bytes,
      1L,
    )
    is Some(peak) &&
    @execution.execution_capacity(0L, peak) is Some(credential) else {
    return Some(simultaneous)
  }
  @execution.preparation_sequence_capacity([credential, physical])
}

///|
/// The described recipe adds the decoder's private workspace to a receive
/// envelope that already includes its declared output. Preview returns the
/// transport before projection. Saved apply keeps the original coheld quote.
fn registered_mutation_target_preparation_capacity(
  target : @execution.ExecutionCapacity,
  decoder : @execution.ExecutionCapacity?,
) -> (@execution.ExecutionCapacity, @installed_effect.InstalledEffectReadInput?)? {
  guard decoder is Some(decoder) else { return Some((target, None)) }
  let workspace = decoder.execution_bytes - decoder.retained_bytes
  if workspace == 0L {
    return Some((target, None))
  }
  guard @execution.execution_capacity(
      target.retained_bytes,
      target.execution_bytes - workspace,
    )
    is Some(receive) &&
    @execution.execution_capacity(0L, workspace) is Some(projection) else {
    return None
  }
  Some(
    (receive, Some({ maximum: projection, measure: _ => Some(projection), })),
  )
}

///|
fn effect_mutation_binding_units(
  mapping : @decode.Cursor,
  selection : @installed_effect.InstalledEffectMappingSelection,
  scope_fields : Array[String],
  command~ : Bool = false,
) -> Int32? {
  guard @decode.lookup_original_field(
      mapping,
      if command {
        "permissions"
      } else {
        "writable_fields"
      },
    )
    is Some(fields) &&
    @decode.array_length(fields) is Some(count) else {
    return None
  }
  // Reserve the fixed binding envelope and its twelve references.
  let mut units = 1024L +
    12L * 71L +
    selection.resource.length().to_int64() +
    selection.mapping_ref.length().to_int64() +
    selection.mapping_cid.length().to_int64()
  for field in scope_fields {
    units += field.length().to_int64()
  }
  for index in 0..<count {
    guard @decode.element_at(fields, index).bind(field => {
        @decode.text(field).to_option()
      })
      is Some(field) else {
      return None
    }
    units += field.length().to_int64()
  }
  guard units <= 2147483647L else { return None }
  Some(units.to_int())
}

///|
fn installed_effect_command_workspace(
  max_secret_bytes : Int32,
  command : Bool,
) -> @execution.ExecutionCapacity? {
  guard command else { return @execution.execution_capacity(0L, 0L) }
  guard native_local_http_source_credential_capacity(max_secret_bytes)
    is Some(token) &&
    native_local_http_source_credential_capacity(max_secret_bytes, command=true)
    is Some(resolution) else {
    return None
  }
  @execution.execution_capacity(
    0L,
    resolution.execution_bytes - token.execution_bytes,
  )
}
