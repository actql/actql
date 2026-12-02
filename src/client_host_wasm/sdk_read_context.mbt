///|
priv enum SavedReadUse {
  ContinueDelivery
  ReconcileDelivery
}

///|
/// Ephemeral projection of the original Run/commit/current Owners. This is
/// neither a registry nor permission; every consumer must recheck the callback.
priv struct OriginalSDKReadContext {
  source : @local_run.LocalSDKReadSource
  finite : @host.ClientLocalRunPolicyOriginal
  sdk : StoredSDKRunConfiguration
  selection : @publication.LocalSDKResultReadSelection
  current : StoredRunConfiguration
  owner : @publication.PublicationCommitPreparation
  view : @publication.PublicationCommitReadView
  result_name : String
  format : String
  retained_saved_delivery : Bool
  closed_saved_read : Bool
  check_current : () -> Result[Unit, Int32]
}

///|
priv struct SDKReadRequest {
  result_name : String
  format : String
  attempt_id : String
  observed_at_ms : Int64
}

///|
const SDK_READ_REQUEST_LIMIT : Int32 = 1048576

///|
fn decode_sdk_read_request(wire : Bytes) -> SDKReadRequest? {
  let header = 24
  let extent = wire.length()
  guard extent >= header &&
    extent <= SDK_READ_REQUEST_LIMIT &&
    wire[:4].to_owned() == b"RDR1" else {
    return None
  }
  let name_bytes = bundle_get_u32(wire, 12)
  let format_bytes = bundle_get_u32(wire, 16)
  let attempt_bytes = bundle_get_u32(wire, 20)
  guard name_bytes >= 0 && name_bytes <= extent - header else { return None }
  let name_end = header + name_bytes
  guard format_bytes >= 0 && format_bytes <= extent - name_end else {
    return None
  }
  let format_end = name_end + format_bytes
  guard attempt_bytes == extent - format_end else { return None }
  let result_name = @utf8.decode(wire[header:name_end]) catch {
    _ => return None
  }
  let format = @utf8.decode(wire[name_end:format_end]) catch {
    _ => return None
  }
  let attempt_id = @utf8.decode(wire[format_end:]) catch { _ => return None }
  let observed_at_ms = reader_evidence_word(wire, 4).reinterpret_as_int64()
  Some({ result_name, format, attempt_id, observed_at_ms, })
}

///|
/// Fund and decode the exact input only once per original delivery projection.
/// The output keeps these fields until its existing cleanup, including refusal.
fn admit_sdk_read_request(
  value : Instance,
  record : StoredPublicationCommitExport,
  slot : @buffers.BufferSlot,
) -> Result[SDKReadRequest, Int32] {
  guard @buffers.filled_raw_input_available(
    value.pool,
    slot,
    SDK_READ_REQUEST_LIMIT,
  ) else {
    return Err(-30)
  }
  if record.sdk_read_request is Some((original, decoded)) {
    return if physical_equal(original, slot) { Ok(decoded) } else { Err(-33) }
  }
  if record.sdk_read_request_capacity is Some(_) {
    return Err(-33)
  }
  let extent = slot.wire_length
  guard extent >= 24 &&
    @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 12L,
      scalar_words: 10L,
      owned_utf16_units: (extent - 24).to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(working) else {
    return Err(-30)
  }
  let capacity = match
    @resources.reserve_capacity(value.root, working, working) {
    Ok(value) => value
    Err(_) => return Err(-4)
  }
  record.sdk_read_request_capacity = Some(capacity)
  guard @buffers.snapshot_filled_raw_input(
      value.pool,
      slot,
      SDK_READ_REQUEST_LIMIT,
    )
    is Some(wire) &&
    decode_sdk_read_request(wire) is Some(request) else {
    return Err(-30)
  }
  record.sdk_read_request = Some((slot, request))
  Ok(request)
}

///|
fn retained_sdk_read_request(
  value : Instance,
  record : StoredPublicationCommitExport,
) -> SDKReadRequest? {
  guard record.sdk_read_request is Some((slot, request)) &&
    sdk_read_request_slot(value, record, slot) else {
    return None
  }
  Some(request)
}

///|
fn saved_sdk_read_driver(
  value : Instance,
  record : StoredPublicationCommitExport,
  slot : @buffers.BufferSlot,
) -> @local_run.LocalSavedReadPlan? {
  guard saved_result_export_parent(value, record.publication)
    is Some((parent, saved)) &&
    parent.borrow is Ok(original) &&
    physical_equal(original.slot, slot) &&
    @buffers.buffer_source(value.pool, slot) is Some(_) &&
    saved.planning is Some(plan) else {
    return None
  }
  Some(plan)
}

///|
fn sdk_read_request_slot(
  value : Instance,
  record : StoredPublicationCommitExport,
  slot : @buffers.BufferSlot,
) -> Bool {
  guard record.sdk_read_request is Some((original, _)) &&
    physical_equal(original, slot) else {
    return false
  }
  if value.publications.get(record.publication) is None {
    return saved_sdk_read_driver(value, record, slot) is Some(_)
  }
  record.state_borrow is Some(input) &&
  physical_equal(input.slot, slot) &&
  @buffers.filled_raw_input_available(value.pool, slot, SDK_READ_REQUEST_LIMIT)
}

///|
fn sdk_first_delivery(
  record : StoredPublicationCommitExport,
) -> @local_run.LocalSDKReadDeliveryPreparation? {
  match record.sdk_saved_driver {
    Some(driver) => driver.first_delivery()
    None => record.sdk_delivery_first
  }
}

///|
fn sdk_delivery_encoding(
  record : StoredPublicationCommitExport,
) -> @local_run.LocalSDKPayloadEncoding? {
  match record.sdk_saved_driver {
    Some(driver) => driver.encoding()
    None =>
      if record.sdk_payload_outcome is Some(Ok(encoding)) {
        Some(encoding)
      } else {
        None
      }
  }
}

///|
fn sdk_delivery_terminal(
  record : StoredPublicationCommitExport,
) -> @local_run.LocalSDKDeliveryTerminal? {
  match record.sdk_saved_driver {
    Some(driver) => driver.terminal()
    None => record.sdk_payload_terminal
  }
}

///|
fn original_sdk_read_context(
  value : Instance,
  record : StoredPublicationCommitExport,
  run : Int32,
  current_configuration : Int32,
  request_input~ : @buffers.BufferSlot? = None,
  saved_use~ : SavedReadUse = ContinueDelivery,
  closed_read_phase~ : Bool = false,
) -> Result[OriginalSDKReadContext, Int32] {
  if value.publications.get(record.publication) is None {
    return saved_sdk_read_context(
      value,
      record,
      run,
      current_configuration,
      saved_use,
      closed_read_phase~,
    )
  }
  guard value.publications.get(record.publication) is Some(parent) &&
    value.runs.get(run) is Some(original_run) &&
    original_run.finite_policy is Some(finite) &&
    value.run_configurations.get(original_run.configuration)
    is Some(original_configuration) &&
    original_configuration.sdk is Some(sdk) &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    current.sdk is Some(current_sdk) else {
    return Err(-2)
  }
  if value.closing ||
    value.runtime_closing ||
    record.closing ||
    parent.observation_closing ||
    parent.lookup_closing {
    return Err(-5)
  }
  if current_sdk.adoption_cid != sdk.adoption_cid ||
    current_sdk.store_authority_cid != sdk.store_authority_cid ||
    @publication.local_sdk_result_read_selection_cid(current_sdk.read) !=
    @publication.local_sdk_result_read_selection_cid(sdk.read) {
    return Err(-32)
  }
  let code = validate_publication_run(
    value.nonce,
    record.publication,
    run,
    current_configuration,
  )
  if code != 0 {
    return Err(code)
  }
  let (owner, view) = match
    publication_commit_export_view(value, parent, current.account) {
    Ok(original) => original
    Err(code) => return Err(code)
  }
  guard value.publication_preflights.get(parent.preflight)
    is Some(
      {
        closing: false,
        origin: ComputePublicationPreflight({ prepared: Some(preflight), .. }),
        ..
      },
    ) &&
    parent.observation_checked &&
    !parent.observation_failed &&
    parent.observation_index is Some(index) &&
    parent.observation_publisher is Some(publisher) else {
    return Err(-32)
  }
  let (principal, connection, _, fixed_name, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    sdk.read,
  )
  if principal != current.tuple.principal ||
    connection != current.tuple.connection {
    return Err(-32)
  }
  let result_name = match fixed_name {
    Some(name) => name
    None => {
      // The initial call only selects a name from the filled input. It still
      // validates the exact name after borrowing that same request. Later
      // exports use the retained borrow from the original delivery.
      let selected = match record.state_borrow {
        Some(original) => Some(original.slot)
        None => request_input
      }
      guard selected is Some(slot) else { return Err(-30) }
      match admit_sdk_read_request(value, record, slot) {
        Ok(request) if !request.result_name.is_empty() => request.result_name
        Ok(_) => return Err(-30)
        Err(code) => return Err(code)
      }
    }
  }
  let source = @local_run.local_sdk_read_source(preflight, selection=sdk.read)
  let check_current = () => {
    if value.closing ||
      value.runtime_closing ||
      record.closing ||
      parent.closing ||
      parent.observation_closing ||
      parent.lookup_closing {
      return Err(-5)
    }
    match run_configuration_current(value, current) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
    if @local_run.validate_local_sdk_read_source_current(
        source,
        current.account,
        result_name,
      )
      is Err(_) {
      return Err(-35)
    }
    let auth = publication_observation_publisher(
      value,
      parent,
      publisher,
      current_configuration,
      Some(index),
    )
    if auth != 0 {
      return Err(auth)
    }
    match run_configuration_current(value, current) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
    if value.closing ||
      value.runtime_closing ||
      record.closing ||
      parent.closing ||
      parent.observation_closing ||
      parent.lookup_closing {
      return Err(-5)
    }
    if @local_run.validate_local_sdk_read_source_current(
        source,
        current.account,
        result_name,
      )
      is Err(_) {
      return Err(-35)
    }
    match publication_commit_export_view(value, parent, current.account) {
      Err(code) => Err(code)
      Ok(_) => Ok(())
    }
  }
  match check_current() {
    Err(code) => Err(code)
    Ok(_) =>
      Ok({
        source,
        finite,
        sdk,
        selection: sdk.read,
        current,
        owner,
        view,
        result_name,
        format,
        retained_saved_delivery: false,
        closed_saved_read: false,
        check_current,
      })
  }
}
