///|
/// The existing described-record driver has three member Describe reads and,
/// for targeted writes, three distinct row reads. Its Native constructors use
/// the SAME four-entry request/target/response/metadata profile as the standard
/// composer. Metadata output lives once per member; its synchronous workspace
/// lives on the existing Run control frame by default. Input-staged metadata
/// instead lives on its SAME physical child through native decode/projection.
/// A multi-read installation declares its additional metadata/target Grant
/// occurrences and may place the target decoder on that physical child too.
/// No provider policy, authority, new allocation Owner or tariff is selected.
pub fn installed_described_effect_recipe_capacities(
  original : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]?,
  capture_original : Array[@execution.ExecutionCapacity]?,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  row_input_bytes : Int32,
  row_input_nodes : Int32,
  row_input_depth : Int32,
  request_bytes : Int32,
  response_bytes : Int32,
  target_reads : Bool,
  target_request_bytes : Int32,
  target_response_bytes : Int32,
  metadata_request_bytes : Int32,
  metadata_response_bytes : Int32,
  secret_bytes : Int32,
  secret_prefix_units : Int32,
  header_bytes : Int32,
  stored_bytes : Int32,
  stored_nodes : Int32,
  stored_depth : Int32,
  metadata_units : Int64,
  response_buffer~ : InstalledEffectResponseBuffer = Chunked(1),
  metadata_on_child~ : Bool = false,
  control_wire_bytes~ : Int32? = None,
  host_input_bytes~ : Int32? = None,
  defer_ledger_codec~ : Bool = false,
  metadata_occurrences~ : Int32 = 3,
  target_occurrences~ : Int32 = 3,
  target_on_child~ : Bool = false,
  cold_includes_request~ : Bool = false,
) -> Result[Array[@execution.ExecutionCapacity], ClientInstalledManagedRunIssue] {
  guard original is Some(entries) &&
    entries.length() == 4 &&
    capture_original is Some(capture) &&
    capture.length() == 3 &&
    target_request_bytes > 0 &&
    target_response_bytes > 0 &&
    metadata_request_bytes > 0 &&
    metadata_response_bytes > 0 else {
    return Err(Unsupported)
  }
  // A driver may describe locally and perform all its metadata validation in
  // the guarded target children. Otherwise each phase owns its describe read.
  let target_metadata_only = metadata_occurrences == 0 &&
    metadata_on_child &&
    target_reads &&
    target_on_child
  if (metadata_occurrences < 3 && !target_metadata_only) ||
    target_occurrences < 3 ||
    (!target_reads && (target_occurrences != 3 || target_on_child)) {
    return Err(Unsupported)
  }
  let (native_metadata, metadata_input, metadata_output) = entries[3]
  let (native_request, request_input, request_output) = entries[0]
  let metadata = match
    installed_standard_create_constructor_capacity(
      native_metadata, metadata_input, metadata_output,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let empty = @execution.execution_capacity(0L, 0L).unwrap()
  // Cold recovery rebuilds requests inside the member capture, rather than
  // invoking the warm row constructor child. Each synchronous row returns
  // before the next starts: keep every request/output R on the checked-row
  // quantity, but keep one private constructor W on the SAME fixed member.
  // Catalog/Preview decoding completes before these row constructors. Its
  // returned material stays retained; only completed scratch can be shared.
  // An explicit zero Host input selects the existing warm path: its requests
  // already belong to base[2] and are only borrowed by capture. Actual cold
  // input and the maximum/unspecified recipe retain the complete constructor.
  let request = match
    installed_standard_create_constructor_capacity(
      native_request, request_input, request_output,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let capture = capture.copy()
  if host_input_bytes != Some(0) && !cold_includes_request {
    let retained = @execution.execution_capacity_retained_bytes(request)
    guard @execution.execution_capacity(retained, retained)
      is Some(request_retained) &&
      @execution.execution_capacity(
        0L,
        @execution.execution_capacity_execution_bytes(request) - retained,
      )
      is Some(request_workspace) &&
      @execution.add_execution_capacity(capture[1], request_retained)
      is Some(recovered_row) &&
      standard_create_sequence_pair_capacity(capture[0], request_workspace)
      is Some(recovered_fixed) else {
      return Err(Unsupported)
    }
    capture[0] = recovered_fixed
    capture[1] = recovered_row
  }
  let adjusted = entries.copy()
  adjusted[3] = (empty, None, None)
  let base = match
    installed_standard_recipe_capacities(
      Some(adjusted),
      Some(capture),
      input_bytes,
      input_nodes,
      input_depth,
      row_input_bytes,
      row_input_nodes,
      row_input_depth,
      request_bytes,
      response_bytes,
      if target_reads {
        target_request_bytes
      } else {
        0
      },
      if target_reads {
        target_response_bytes
      } else {
        0
      },
      false,
      secret_bytes,
      secret_prefix_units,
      header_bytes,
      stored_bytes,
      stored_nodes,
      stored_depth,
      metadata_units,
      response_buffer~,
      control_wire_bytes~,
      host_input_bytes~,
      defer_ledger_codec~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let metadata_retained = if metadata_on_child {
    0L
  } else {
    @execution.execution_capacity_retained_bytes(metadata)
  }
  let metadata_workspace = if metadata_on_child {
    0L
  } else {
    @execution.execution_capacity_execution_bytes(metadata) - metadata_retained
  }
  guard @execution.execution_capacity(metadata_retained, metadata_retained)
    is Some(retained) &&
    @execution.add_execution_capacity(base[0], retained) is Some(fixed) &&
    // Warm capability/footprint/recheck constructors and cold reconstruction
    // use this SAME synchronous frame. Their original capture material stays
    // on the member/row children. Only completed private scratch is reused.
    @execution.execution_capacity(
      0L,
      Int64::max(
        metadata_workspace,
        Int64::max(
          @execution.execution_capacity_execution_bytes(base[2]) -
          @execution.execution_capacity_retained_bytes(base[2]),
          Int64::max(
            @execution.execution_capacity_execution_bytes(capture[0]) -
            @execution.execution_capacity_retained_bytes(capture[0]),
            @execution.execution_capacity_execution_bytes(capture[1]) -
            @execution.execution_capacity_retained_bytes(capture[1]),
          ),
        ),
      ),
    )
    is Some(workspace) &&
    standard_create_sequence_pair_capacity(base[4], workspace) is Some(controls) &&
    standard_create_grant_capacity() is Some(grant) &&
    installed_effect_http_response_construction_capacity(
      metadata_response_bytes,
      header_bytes,
      response_buffer~,
    )
    is Some(receive) &&
    standard_create_secret_capacity(secret_bytes, secret_prefix_units)
    is Some(secret) &&
    standard_create_sum_capacities(
      if metadata_on_child {
        [receive, secret, metadata]
      } else {
        [receive, secret]
      },
    )
    is Some(metadata_physical) else {
    return Err(Unsupported)
  }
  let mut controls = controls
  // capture/apply/resume Describe grants are distinct original occurrences;
  // grant construction completes before the HTTP await. This does not alter
  // the declared physical-attempt/transfer inventory or refund consumed work.
  for _ in 0..<Int32::min(3, metadata_occurrences) {
    guard standard_create_sequence_pair_capacity(controls, grant) is Some(next) else {
      return Err(Unsupported)
    }
    controls = next
  }
  let metadata_extra = Int32::max(0, metadata_occurrences - 3)
  let target_extra = if target_reads { target_occurrences - 3 } else { 0 }
  if metadata_extra > 0 || target_extra > 0 {
    // Original Grant/auth/purpose records remain for EACH actual occurrence.
    // Signing/Journal scratch completes synchronously on this SAME control
    // frame. Inventory multiplication is checked and does not loop over an
    // untrusted count or alter any Grant's actual maxUses/current duty.
    let retained = @execution.execution_capacity_retained_bytes(grant)
    let workspace = @execution.execution_capacity_execution_bytes(grant) -
      retained
    guard @execution.execution_capacity_inventory(
        [
          { unit: QuotedBytes, count: retained, copies: metadata_extra, },
          { unit: QuotedBytes, count: retained, copies: target_extra, },
        ],
        [{ unit: QuotedBytes, count: workspace, copies: 1, }],
        RetainedAlongsideExecution,
      )
      is Some(additional) &&
      standard_create_sequence_pair_capacity(controls, additional) is Some(next) else {
      return Err(Unsupported)
    }
    controls = next
  }
  let target_physical = if target_reads {
    if target_on_child {
      let (native, input, output) = entries[1]
      let complete = match
        installed_standard_create_constructor_capacity(native, input, output) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      // The original target result/body retention is already on base[5].
      // Its Native decoder now runs INSIDE the SAME physical child; keep its
      // complete private W there until that child's projection-complete cut.
      guard @execution.execution_capacity(
          0L,
          @execution.execution_capacity_execution_bytes(complete) -
          @execution.execution_capacity_retained_bytes(complete),
        )
        is Some(workspace) &&
        @execution.add_execution_capacity(base[5], workspace) is Some(physical) else {
        return Err(Unsupported)
      }
      physical
    } else {
      base[5]
    }
  } else {
    empty
  }
  Ok([
    fixed,
    base[1],
    base[2],
    base[3],
    controls,
    base[base.length() - 1],
    target_physical,
    metadata_physical,
  ])
}
