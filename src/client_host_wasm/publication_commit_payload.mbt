///|
/// Admit the original binding, copy one fixed physical observation, and keep
/// its immutable bytes in the existing buffer owner for later validation.
pub fn acquire_result_reader_evidence(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  physical_ticket : Int32,
  physical_copy_bytes : Int64,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.payload_records.get(payload_record) is Some(record) else {
    return -2L
  }
  let prepared_reader = if record.saved_descriptor_reader > 0L {
    Some(Ref(0L))
  } else {
    None
  }
  let binding = validate_original_publication_payload_binding(
    nonce,
    publication,
    payload_record,
    current_configuration,
    result,
    binding_index,
    prepared_reader~,
  )
  if binding != 0 {
    return binding.to_int64()
  }
  if physical_ticket == 0 && physical_copy_bytes == 0L {
    // Preserve binding-first refusal if the Host has exhausted its tickets.
    return 0L
  }
  let admission = reserve_input_admission(value, physical_ticket)
  if admission != 0 {
    return admission.to_int64()
  }
  let mut serial = 0L
  if record.source is SavedResult(parent, _) &&
    parent.kind == INCREMENTAL_SAVED_RESULT_KIND {
    guard value.run_configurations.get(current_configuration) is Some(current) &&
      current.host_current is Some(current_handle) &&
      value.host_currents.get(current_handle) is Some(reader) else {
      return -32L
    }
    serial = match prepared_reader {
      Some(observed) if observed.val > 0L => observed.val
      _ => saved_payload_evidence_reader(reader)
    }
    if serial < 0L {
      return -41L
    }
  }
  let slot = match
    @buffers.reserve_output_buffer(
      value.pool,
      READER_EVIDENCE_BYTES,
      physical_copy_bytes,
      () => physical_input_cleanup(physical_ticket) == 0,
    ) {
    Err(issue) => return issue_code(issue).to_int64()
    Ok(slot) => slot
  }
  let handle = value.next_handle
  value.next_handle += 1
  value.copies[handle] = (slot, physical_ticket)
  let output : FixedArray[Byte] = FixedArray::make(READER_EVIDENCE_BYTES, 0)
  let wire = output.unsafe_reinterpret_as_bytes()
  let copied = physical_input_copy(
    physical_ticket,
    0,
    journal_bytes_offset(wire),
    READER_EVIDENCE_BYTES,
  )
  let reserved = handle.to_int64() << 32
  if copied != READER_EVIDENCE_BYTES {
    return reserved | 5L
  }
  let settled = status(@buffers.supply_buffer_output(value.pool, slot, wire))
  if settled != 0 {
    return reserved | (-settled).to_int64()
  }
  let code = validate_original_payload_record_snapshot(
    nonce,
    payload_record,
    handle,
    current_configuration,
    same_reader_census=false,
    prepared_reader=serial,
  )
  let outcome = if code != 0 {
    code
  } else {
    bind_result_reader_evidence(
      value, record, payload_record, current_configuration,
    )
  }
  // High word owns the original buffer, bit 31 records immutable transfer,
  // and the remaining bits carry the magnitude of the typed status.
  reserved | 2147483648L | (-outcome).to_int64()
}

///|
/// Validate binding and snapshot on the same selected Saved reader.
/// The observation is a separate sealed input, not a binding coordinate.
pub fn validate_saved_result_reader_facts(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  observation : Int32,
) -> Int32 {
  guard result >= 0 &&
    result < 8 &&
    binding_index >= 0 &&
    binding_index < 8 &&
    selected(nonce) is Some(value) &&
    value.payload_records.get(payload_record) is Some(payload) &&
    payload.source is SavedResult(_, saved) else {
    return -2
  }
  let binding = validate_original_publication_payload_binding(
    nonce, publication, payload_record, current_configuration, result, binding_index,
  )
  if binding != 0 {
    return binding
  }
  let same_reader_census = saved_result_export_parent(value, publication)
    is Some((parent, original)) &&
    physical_equal(saved, original) &&
    parent.kind == INCREMENTAL_SAVED_RESULT_KIND
  let snapshot = validate_original_payload_record_snapshot(
    nonce,
    payload_record,
    observation,
    current_configuration,
    same_reader_census~,
  )
  // Keep the binding, snapshot and first physical refusal distinguishable.
  if snapshot == 0 || snapshot == -41 {
    snapshot
  } else {
    snapshot - 1024
  }
}

///|
/// Validate both facts on one current live Compute Read. The binding check
/// observes the exact current Done View and retains the original Sealed record.
/// The following snapshot check consumes only the sealed input in that frame.
pub fn validate_live_result_reader_facts(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  observation : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.publications.get(publication)
    is Some({ file: None, saved_effect: None, preflight, .. }) &&
    value.publication_preflights.get(preflight)
    is Some({ origin: ComputePublicationPreflight(_), .. }) &&
    value.payload_records.get(payload_record)
    is Some({ source: LiveRequest, .. } as payload) else {
    return -2
  }
  let binding = validate_original_publication_payload_binding(
    nonce, publication, payload_record, current_configuration, result, binding_index,
  )
  if binding != 0 {
    return binding
  }
  // Retain the first standalone snapshot error only after binding succeeds.
  guard payload.confirmed &&
    payload.record is Some(original) &&
    value.copies.get(observation) is Some((slot, _)) else {
    return -1026
  }
  if value.closing || value.runtime_closing || payload.closing {
    return -1029
  }
  let snapshot = validate_sealed_payload_snapshot_input(value, original, slot)
  if snapshot == 0 {
    0
  } else {
    snapshot - 1024
  }
}

///|
/// Validate a sealed reader on its current physical frame. Each judgment keeps
/// its own current check on write frames and on other publication owners.
pub fn validate_sealed_result_reader_facts(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  observation : Int32,
) -> Int32 {
  let binding = validate_original_publication_payload_binding(
    nonce, publication, payload_record, current_configuration, result, binding_index,
  )
  if binding != 0 {
    return binding
  }
  let snapshot = validate_original_payload_record_snapshot(
    nonce,
    payload_record,
    observation,
    current_configuration,
    same_reader_census=false,
  )
  if snapshot == 0 {
    0
  } else {
    snapshot - 1024
  }
}

///|
fn validate_original_publication_payload_binding(
  nonce : Int64,
  publication : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
  prepared_reader~ : Ref[Int64]? = None,
) -> Int32 {
  if selected(nonce) is Some(value) &&
    value.payload_records.get(payload_record) is Some(payload) &&
    payload.source is SavedResult(parent, saved) {
    guard saved_result_export_parent(value, publication)
      is Some((actual, original)) &&
      physical_equal(parent, actual) &&
      physical_equal(saved, original) &&
      saved.planning is Some(plan) &&
      plan.source() is Some(source) &&
      plan.context() is Some((owner, view)) &&
      value.run_configurations.get(current_configuration) is Some(current) else {
      return -2
    }
    let same_descriptor = if prepared_reader is Some(observed) &&
      payload.saved_descriptor_reader > 0L &&
      parent.kind == INCREMENTAL_SAVED_RESULT_KIND &&
      parent.configuration == current_configuration &&
      payload.confirmed &&
      payload.record is Some(_) &&
      payload.saved_row is Some(_) &&
      payload.saved_allocation is Some(_) &&
      !payload.pending &&
      !payload.closing &&
      current.host_current is Some(handle) &&
      value.host_currents.get(handle) is Some(reader) {
      let expected = payload.saved_descriptor_reader
      payload.saved_descriptor_reader = 0L
      match
        saved_result_read_current(
          value,
          parent,
          current,
          saved.request.result_name,
        ) {
        Err(code) => return code
        Ok(_) => ()
      }
      let serial = saved_payload_evidence_reader(reader)
      if serial < 0L {
        return -41
      }
      if serial == expected {
        observed.val = serial
        true
      } else {
        false
      }
    } else {
      false
    }
    if !same_descriptor {
      match saved_payload_binding(value, payload, current_configuration) {
        Ok(_) => ()
        Err(code) => return code
      }
    }
    match
      @local_run.local_sdk_saved_result_coordinates(
        source,
        current.account,
        owner,
        view,
        saved.request.result_name,
      ) {
      Ok(ordinals) if ordinals == (result, binding_index) => return 0
      _ => return -32
    }
  }
  guard selected(nonce) is Some(value) &&
    value.publications.get(publication) is Some(parent) &&
    value.payload_records.get(payload_record) is Some(payload) &&
    value.run_configurations.get(current_configuration) is Some(current) else {
    return -2
  }
  if payload.closing {
    return -5
  }
  let selected_view = match parent.file {
    Some(file) =>
      checked_publication_commit_view(value, parent, () => {
        sdk_file_observed_payload_current(
          value, publication, parent, file, current,
        )
      })
    None => publication_commit_export_view(value, parent, current.account)
  }
  let (commit, view) = match selected_view {
    Ok(original) => original
    Err(code) => return code
  }
  if result < 0 ||
    result >= publication_result_count(parent) ||
    binding_index < 0 {
    return -3
  }
  guard payload.confirmed &&
    payload.record is Some(original) &&
    @payload.publication_payload_record_state(original) is Sealed &&
    @payload.publication_payload_record_generation(original) is Some(_) &&
    @payload.publication_payload_record_ownership(original) is Some(_) &&
    @payload.publication_payload_record_opaque_ownership(original) is None &&
    value.payload_requests.get(payload.request)
    is Some(
      {
        publication: original_parent,
        index: original_result,
        closing: false,
        ..
      } as request,
    ) &&
    original_parent == publication &&
    original_result == result &&
    value.publication_preflights.get(parent.preflight)
    is Some({ closing: false, .. } as preflight) else {
    return -32
  }
  if parent.file is None &&
    parent.saved_effect is None &&
    preflight.origin is ComputePublicationPreflight(_) {
    // The Done view above already checked this exact Compute publication and
    // configuration. Request ownership is separate; its pure handle checks
    // here do not open a new current observation.
    guard payload.source is LiveRequest &&
      request.produced &&
      request.request is Some(_) else {
      return -32
    }
  } else {
    match observed_live_payload_current(value, payload, current_configuration) {
      Err(code) => return code
      Ok(_) => ()
    }
  }
  let binding = match commit.view_binding(view, binding_index) {
    Ok(binding) => binding
    Err(_) => return -32
  }
  match preflight.origin {
    ComputePublicationPreflight({ prepared: Some(prepared), .. }) =>
      if @local_run.validate_local_preflight_commit_binding(
          prepared,
          result,
          parent.publications[result],
          original,
          current.account,
          binding,
          65536,
          4096,
          64,
        )
        is Ok(_) {
        0
      } else {
        -32
      }
    FilePublicationPreflight(file) => {
      let recheck = () => {
        observed_live_payload_current(value, payload, current_configuration).map_err(code => {
            @local_run.LocalCapturedTaskPublicationPreflightIssue::Binding(
              @local_run.LocalRunPublicationBindingIssue::Current(
                @host.ClientLocalAdoptedCurrentIssue::Physical(code),
              ),
            )
          },
        )
      }
      let expected = with_sdk_file_payload_result_current(
        parent,
        file,
        result,
        recheck,
        (prepared, row, recheck) => {
          @local_run.issue_local_captured_task_sealed_result_binding(
            prepared,
            result,
            row,
            original,
            {
              max_results: value.workspace_slots,
              max_wire_bytes: 65536,
              max_nodes: 4096,
              max_depth: 64,
            },
            recheck,
          )
        },
      )
      match expected {
        Ok(value) => if same_sdk_file_binding(value, binding) { 0 } else { -35 }
        Err(code) => code
      }
    }
    SavedEffectPublicationPreflight({ prepared: Some(prepared), .. }) =>
      match prepared.bind_sealed_payload(result, original) {
        Ok(expected) if same_sdk_file_binding(expected, binding) =>
          if payload_record_current(value, payload, current_configuration) {
            0
          } else {
            -32
          }
        _ => -35
      }
    _ => -32
  }
}
