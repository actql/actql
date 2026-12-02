///|
/// Couple existing Sealed payload validation with the existing selected read
/// binding. Neither a Python ordinal nor a different Result is read authority.
fn sdk_payload_record_binding_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  payload_record : Int32,
  result : Int32,
  binding_index : Int32,
  current_configuration : Int32,
  read_sealed~ : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int32,
  ])? = None,
) -> Int32 {
  if value.payload_records.get(payload_record) is Some(payload) {
    if payload.source is SavedResult(parent, saved) {
      guard saved_result_export_parent(value, first.publication)
        is Some((actual, original)) &&
        physical_equal(parent, actual) &&
        physical_equal(saved, original) &&
        sdk_delivery_encoding(first) is Some(encoding) else {
        return -32
      }
      let ordinals = match
        encoding.stored_payload_ordinals(
          context.owner,
          context.view,
          context.result_name,
          8,
          256,
        ) {
        Ok(value) => value
        Err(_) => return -32
      }
      if ordinals != (result, binding_index) {
        return -32
      }
      // Compare the selected Sealed record and allocation against the
      // retained publication. This does not reload its dependency graph.
      match
        sdk_saved_payload_selected_binding(
          value,
          payload,
          context,
          current_configuration,
          binding_index,
          read_sealed~,
        ) {
        Ok(_) => ()
        Err(code) => return code
      }
    } else {
      let code = validate_original_publication_payload_binding(
        value.nonce,
        first.publication,
        payload_record,
        current_configuration,
        result,
        binding_index,
      )
      if code != 0 {
        return code
      }
    }
  } else {
    return -2
  }
  let binding = match context.owner.view_binding(context.view, binding_index) {
    Ok(binding) => binding
    Err(_) => return -32
  }
  let materials = match
    context.owner.observed_result_read_materials(
      context.view,
      context.result_name,
      8,
    ) {
    Ok(materials) => materials
    Err(_) => return -32
  }
  if @publication.publication_contract_identity(binding) !=
    materials.read.durable_result_binding_cid {
    return -32
  }
  0
}

///|
fn sdk_saved_payload_selected_binding(
  value : Instance,
  payload : StoredPayloadRecord,
  context : OriginalSDKReadContext,
  current_configuration : Int32,
  binding_index : Int32,
  read_sealed~ : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int32,
  ])? = None,
) -> Result[Unit, Int32] {
  // The caller has matched this record to the same nominal Saved source.
  // The context reuses its exact synchronous Reader or reobserves the source
  // when effects have retired that phase. Sealed rows are still compared below.
  let source_current = if context.retained_saved_delivery {
    Some(context.check_current)
  } else {
    None
  }
  let binding = match
    saved_payload_binding(
      value,
      payload,
      current_configuration,
      read_sealed~,
      source_current~,
    ) {
    Ok(value) => value
    Err(code) => return Err(code)
  }
  let selected = match context.owner.view_binding(context.view, binding_index) {
    Ok(value) => value
    Err(_) => return Err(-32)
  }
  if @publication.publication_contract_json(binding) !=
    @publication.publication_contract_json(selected) {
    return Err(-32)
  }
  Ok(())
}

///|
fn sdk_saved_payload_rows(
  payload : StoredPayloadRecord,
) -> Array[(String, String, Int32)] {
  guard payload.source is SavedResult(_, _) &&
    payload.record is Some(record) &&
    payload.saved_row is Some((_, body)) &&
    payload.saved_allocation is Some((_, allocation, _)) else {
    return []
  }
  let key = @payload.publication_payload_material_identity(
    @payload.publication_payload_record_request(record),
  )
  [
    (@payload.PUBLICATION_PAYLOAD_NAMESPACE, key, body.length()),
    ("publication_payload_allocation", key, allocation.length()),
  ]
}

///|
// Admit the payload already selected by the original reader evidence. Keep
// the same record on the first delivery holder before an external effect.
fn admit_sdk_saved_first_payload(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  current_configuration : Int32,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32],
) -> Result[Unit, Int32] {
  guard saved_result_export_parent(value, first.publication)
    is Some((parent, saved)) &&
    saved.reader_payload is Some(handle) &&
    value.payload_records.get(handle) is Some(payload) &&
    payload.source is SavedResult(actual_parent, actual_saved) &&
    physical_equal(actual_parent, parent) &&
    physical_equal(actual_saved, saved) else {
    return Err(-32)
  }
  let (result, binding) = match
    @local_run.local_sdk_saved_result_coordinates(
      context.source,
      context.current.account,
      context.owner,
      context.view,
      context.result_name,
    ) {
    Ok(value) => value
    Err(_) => return Err(-32)
  }
  first.sdk_payload_record = Some((handle, result, binding))
  sdk_saved_payload_selected_binding(
    value,
    payload,
    context,
    current_configuration,
    binding,
    read_sealed=Some(read),
  )
}

///|
fn sdk_payload_record_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  current_configuration : Int32,
  read_sealed~ : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int32,
  ])? = None,
) -> Int32 {
  guard first.sdk_payload_record is Some((record, result, binding)) else {
    return -33
  }
  sdk_payload_record_binding_current(
    value,
    first,
    context,
    record,
    result,
    binding,
    current_configuration,
    read_sealed~,
  )
}

///|
fn sdk_payload_finish_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  current_configuration : Int32,
) -> Int32 {
  if !context.retained_saved_delivery {
    match (context.check_current)() {
      Err(code) => return code
      Ok(_) => ()
    }
  }
  sdk_payload_record_current(value, first, context, current_configuration)
}

///|
/// Retain the exact selected Sealed record until first-delivery full cleanup.
/// The physical Host keeps its matching original descriptor/generation facts.
/// Binding is not a new read grant or acknowledgement of any Store write.
pub fn bind_publication_sdk_payload_record(
  nonce : Int64,
  first_handle : Int32,
  payload_record : Int32,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    sdk_delivery_encoding(first) is Some(_) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) else {
    return -2
  }
  if first.pending {
    return -5
  }
  let selected_record = (payload_record, result, binding_index)
  if first.sdk_payload_record is Some(original) && original != selected_record {
    return -33
  }
  let context = match
    original_sdk_read_context(value, first, run, current_configuration) {
    Ok(context) => context
    Err(code) => return code
  }
  let code = sdk_payload_record_binding_current(
    value, first, context, payload_record, result, binding_index, current_configuration,
  )
  if code != 0 {
    return code
  }
  // Register this borrow before an external current callback can close Source
  // custody. A denied callback retains it for explicit child-first cleanup.
  first.sdk_payload_record = Some(selected_record)
  first.pending = true
  let current = (context.check_current)()
  first.pending = false
  match current {
    Err(code) => return code
    Ok(_) => ()
  }
  sdk_payload_record_current(value, first, context, current_configuration)
}

///|
fn retain_sdk_live_return(
  value : Instance,
  first : StoredPublicationCommitExport,
  run : Int32,
  current_configuration : Int32,
  policy : @host.ClientLocalRunPolicyOriginal,
) -> Result[Unit, Int32] {
  guard first.sdk_live_return is None && first.sdk_transport_capacity is None else {
    return Err(-33)
  }
  // One retained key and header/deadline per original first delivery. The
  // source Run body stays with its original snapshot owner.
  let capacity = match @resources.reserve_capacity(value.root, 0L, 256L) {
    Ok(capacity) => capacity
    Err(_) => return Err(-4)
  }
  let result = with_sdk_run_state_snapshot(
    value,
    first,
    run,
    current_configuration,
    (_, _, snapshot) => {
      match @host.retain_client_local_sdk_live_return(snapshot, policy) {
        Some(control) => Ok(control)
        None => Err(-32)
      }
    },
  )
  match result {
    Ok(control) => {
      first.sdk_live_return = Some((control, current_configuration, capacity))
      Ok(())
    }
    Err(code) => {
      // Return the construction funding through the existing output owner if
      // its immediate settlement fails. The original refusal remains primary.
      match @resources.settle_capacity(value.root, capacity) {
        Ok(_) => ()
        Err(_) => first.sdk_transport_capacity = Some(capacity)
      }
      Err(code)
    }
  }
}

///|
/// Advance the already-admitted live return using one clock/header/clock
/// observation in the same original synchronous read.
pub fn validate_publication_sdk_live_return(
  nonce : Int64,
  first_handle : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_live_return is Some((control, original_configuration, _)) &&
    first.sdk_payload_record is Some(_) &&
    sdk_delivery_encoding(first) is Some(_) &&
    current_configuration == original_configuration &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    current.host_current is Some(current_handle) &&
    value.host_currents.get(current_handle) is Some(host) else {
    return -2
  }
  if value.closing || value.runtime_closing || first.closing || first.pending {
    return -5
  }
  first.pending = true
  let outcome = run_configuration_current(value, current).bind(_ => {
    @host.observe_client_local_sdk_live_return(
      control,
      clock => journal_live_return_clock(host.physical, clock),
      target => journal_live_return_header(host.physical, target),
    ).map_err(issue => {
      match issue {
        @host.Physical(code) => code
        @host.InvalidClock => -41
        @host.Expired => -42
        @host.ChangedRun => -32
      }
    })
  })
  first.pending = false
  match outcome {
    Ok(_) =>
      if value.closing || value.runtime_closing || first.closing || host.closing {
        -5
      } else {
        0
      }
    Err(code) => code
  }
}
