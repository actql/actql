///|
/// Couple existing Sealed payload validation with the existing selected read
/// binding. Neither a Python ordinal nor a different Result is read authority.
fn sdk_payload_record_binding_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  payload_record : Int,
  result : Int,
  binding_index : Int,
  current_configuration : Int,
  read_sealed? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
) -> Int {
  if value.payload_records.get(payload_record) is Some(payload) {
    if payload.source is SavedResult(parent, saved) {
      guard saved_result_export_parent(value, first.publication)
        is Some((actual, original)) &&
        physical_equal(parent, actual) &&
        physical_equal(saved, original) &&
        first.sdk_payload_outcome is Some(Ok(encoding)) else {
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
  current_configuration : Int,
  binding_index : Int,
  read_sealed? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
) -> Result[Unit, Int] {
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
) -> Array[(String, String, Int)] {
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
    ("payload_record", key, body.length()),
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
  current_configuration : Int,
) -> Result[Unit, Int] {
  guard saved_result_export_parent(value, first.publication) is Some((parent, saved)) &&
    saved.reader_payload is Some(handle) &&
    value.payload_records.get(handle) is Some(payload) &&
    payload.source is SavedResult(actual_parent, actual_saved) &&
    physical_equal(actual_parent, parent) &&
    physical_equal(actual_saved, saved) else {
    return Err(-32)
  }
  let (result, binding) = match
    @local_run.local_sdk_saved_result_coordinates(
      context.source, context.current.account, context.owner, context.view, context.result_name,
    ) {
    Ok(value) => value
    Err(_) => return Err(-32)
  }
  first.sdk_payload_record = Some((handle, result, binding))
  observe_sdk_saved_first_payload(value, first, context, current_configuration)
}

///|
fn observe_sdk_saved_first_payload(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  current_configuration : Int,
) -> Result[Unit, Int] {
  guard saved_result_export_parent(value, first.publication) is Some((parent, saved)) &&
    first.sdk_payload_record is Some((handle, _, binding)) &&
    saved.reader_payload == Some(handle) &&
    value.payload_records.get(handle) is Some(payload) &&
    payload.source is SavedResult(actual_parent, actual_saved) &&
    physical_equal(actual_parent, parent) &&
    physical_equal(actual_saved, saved) else {
    return Err(-32)
  }
  let expected = sdk_saved_payload_rows(payload)
  if expected.length() != 2 {
    return Err(-32)
  }
  with_sdk_ordered_body_bundle(value, first, context, expected, read => {
    sdk_saved_payload_selected_binding(
      value, payload, context, current_configuration, binding, read_sealed=Some(read),
    )
  })
}

///|
fn sdk_payload_record_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  current_configuration : Int,
  read_sealed? : ((String, String) -> Result[
    @host.ClientJournalPhysicalRow?,
    Int,
  ])? = None,
) -> Int {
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
  current_configuration : Int,
) -> Int {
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
  first_handle : Int,
  payload_record : Int,
  current_configuration : Int,
  result : Int,
  binding_index : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_payload_outcome is Some(Ok(_)) &&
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
/// Export only the original Live read's Run control for a later physical
/// point observation. The checked result, grant and payload remain owned by
/// the existing reader. The header supplies no permission or delivery ACK.
pub fn produce_publication_sdk_live_return_control(
  nonce : Int64,
  handle : Int,
  first_handle : Int,
  current_configuration : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    handle != first_handle &&
    output.publication == first.publication &&
    value.publications.contains(first.publication) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) &&
    first.sdk_payload_outcome is Some(Ok(_)) else {
    return -2
  }
  if output.closing || output.output_closed || first.closing || first.pending {
    return -5
  }
  if output.invoked ||
    output.pending ||
    @buffers.buffer_output_limit(value.pool, output.slot) != Some(107) {
    return -33
  }
  output.invoked = true
  output.projection = Some(SDKLiveReturnControl(first_handle))
  output.sdk_payload_parent = Some(first_handle)
  output.pending = true
  let result = with_sdk_export_transport_capacity(value, output, 4096L, () => {
    let context = match
      original_sdk_read_context(value, first, run, current_configuration) {
      Ok(context) => context
      Err(code) => return Err(code)
    }
    let wire = match
      with_sdk_run_state_snapshot(value, first, run, current_configuration, (
        _,
        _,
        snapshot,
      ) => {
        guard @host.client_saved_submission_run_row(snapshot) is Some(row) &&
          row.key.length() == 71 &&
          row.revision >= 0L &&
          row.body.length() > 0 &&
          row.body.length() <= 262144 else {
          return Err(-32)
        }
        let key = @utf8.encode(row.key)
        let deadline = @utf8.encode(
          @host.client_local_run_policy_original_read_expires_at(context.finite),
        )
        guard key.length() == 71 && deadline.length() == 24 else {
          return Err(-34)
        }
        let coordinates = Bytes::makei(12, index => {
          if index < 8 {
            (row.revision >> (index * 8)).to_byte()
          } else {
            (row.body.length() >> ((index - 8) * 8)).to_byte()
          }
        })
        Ok(key + coordinates + deadline)
      }) {
      Ok(wire) => wire
      Err(code) => return Err(code)
    }
    match (context.check_current)() {
      Ok(_) => ()
      Err(code) => return Err(code)
    }
    let code = status(
      @buffers.supply_buffer_output(value.pool, output.slot, wire),
    )
    if code == 0 {
      Ok(())
    } else {
      Err(code)
    }
  })
  output.pending = false
  match result {
    Err(code) => code
    Ok(_) => {
      output.produced = true
      0
    }
  }
}
