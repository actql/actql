///|
fn sdk_payload_codec_issue(
  issue : @local_run.LocalSDKReadPayloadCodecIssue[Int],
) -> Int {
  match issue {
    Observation(code)
    | Store(Observation(code))
    | Original(Observation(code))
    | Original(Store(Observation(code))) => code
    Store(Preparation(Preflight(_)))
    | Original(Store(Preparation(Preflight(_)))) => -35
    Store(Preparation(Expired)) | Original(Store(Preparation(Expired))) => -42
    Store(Preparation(Codec(CapacityExceeded)))
    | Original(Store(Preparation(Codec(CapacityExceeded)))) => -4
    Original(MissingOriginal) | Original(MissingAttempt) => -41
    _ => -32
  }
}

///|
fn original_sdk_payload_codecs(
  value : Instance,
  record : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  observed_at_ms : Int64,
  saved_payload? : (StoredPayloadRecord, Int, Int)? = None,
) -> Result[@local_run.LocalSDKPayloadEncoding, Int] {
  guard record.sdk_delivery_first is Some(first) &&
    record.state_borrow is Some(original_input) &&
    sdk_read_request_fields(value, original_input.slot) is Some(request) &&
    required_text(request, "result_name") == Some(context.result_name) &&
    required_text(request, "format") == Some(context.format) &&
    required_text(request, "attempt_id") is Some(attempt_id) &&
    sdk_payload_observed_at(observed_at_ms) is Some(observed_at) else {
    return Err(-30)
  }
  let sealed_rows = match saved_payload {
    None => []
    Some((payload, _, _)) => {
      let rows = sdk_saved_payload_rows(payload)
      if rows.is_empty() {
        return Err(-32)
      }
      rows
    }
  }
  with_sdk_delivery_read_phase(
    value,
    record,
    context,
    first,
    read => {
      let mut checked_binding = false
      @local_run.prepare_local_sdk_payload_encoding_for_source(
        context.source,
        context.current.account,
        context.finite,
        context.selection,
        context.sdk.adoption_cid,
        context.owner,
        context.view,
        first,
        context.result_name,
        context.format,
        attempt_id,
        observed_at,
        8,
        65536,
        65536,
        (table, key) => {
          // Core checks the schema first. When it observes the streaming
          // attempt, consume the selected Sealed record and allocation first
          // from the same bounded read as the delivery state.
          if table != "result_schema" && !checked_binding {
            if saved_payload is Some((payload, configuration, binding_index)) {
              match
                sdk_saved_payload_selected_binding(
                  value,
                  payload,
                  context,
                  configuration,
                  binding_index,
                  read_sealed=Some(read),
                ) {
                Ok(_) => ()
                Err(code) => return Err(code)
              }
            }
            checked_binding = true
          }
          read(table, key)
        },
        context.check_current,
      ).map_err(issue => {
        match issue {
          FirstDeliveryUnconfirmed => -33
          Codecs(issue) => sdk_payload_codec_issue(issue)
          Encoding(CapacityExceeded) => -4
          Encoding(_) => -32
        }
      })
    },
    sealed_rows~,
  )
}

///|
fn finish_sdk_payload_selection(
  value : Instance,
  record : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  encoding : @local_run.LocalSDKPayloadEncoding,
) -> Int {
  record.pending = true
  let current = (context.check_current)()
  record.pending = false
  match current {
    Err(code) => return code
    Ok(_) => ()
  }
  // The admitted view supplies both coordinates without another physical read.
  let selected = match value.publications.get(record.publication) {
    Some(parent) =>
      encoding.original_payload_ordinals(
        context.owner,
        context.view,
        parent.publications,
        context.result_name,
        8,
      )
    None =>
      encoding.stored_payload_ordinals(
        context.owner,
        context.view,
        context.result_name,
        8,
        256,
      )
  }
  match selected {
    Ok((result, binding)) if result >= 0 &&
      result < 8 &&
      binding >= 0 &&
      binding < 8 => result * 8 + binding
    _ => -32
  }
}

///|
/// Prepare the codecs and return the exact Result and binding coordinates.
/// The Host supplies one fresh physical clock snapshot under its same-Store
/// read frame. No payload opens, source re-execution, sink confirmation or
/// Store/Run ACK occurs. Caller workspace is funded before first preparation.
pub fn prepare_publication_sdk_payload_selection(
  nonce : Int64,
  handle : Int,
  observed_at_ms : Int64,
  current_configuration : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    record.sdk_delivery_first is Some(_) &&
    record.projection is Some(SDKReadDeliveryStorage(_, run)) else {
    return -2
  }
  if !record.output_closed || !record.produced || record.pending {
    return -33
  }
  let context = match
    original_sdk_read_context(value, record, run, current_configuration) {
    Ok(context) => context
    Err(code) => return code
  }
  if record.sdk_payload_outcome is Some(outcome) {
    // A cached constructor retains the same codecs; it never restarts rows,
    // rewrites the original grant or resets sink progress.
    return match outcome {
      Ok(encoding) =>
        finish_sdk_payload_selection(value, record, context, encoding)
      Err(code) => code
    }
  }
  if record.sdk_payload_invoked {
    return -33
  }
  record.sdk_payload_invoked = true
  // Reentrant close cannot retire this output during the physical checks.
  record.pending = true
  let prepared = original_sdk_payload_codecs(
    value, record, context, observed_at_ms,
  )
  record.sdk_payload_outcome = Some(prepared)
  record.pending = false
  match prepared {
    Err(code) => code
    Ok(encoding) =>
      finish_sdk_payload_selection(value, record, context, encoding)
  }
}

///|
/// Admit the first Saved descriptor against one retained Result and clock.
/// Only the physical host opens the descriptor after this phase succeeds.
pub fn prepare_publication_sdk_saved_payload(
  nonce : Int64,
  first_handle : Int,
  payload_record : Int,
  observed_at_ms : Int64,
  current_configuration : Int,
  result : Int,
  binding_index : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_delivery_first is Some(_) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) &&
    saved_result_export_parent(value, first.publication)
    is Some((parent, saved)) &&
    value.payload_records.get(payload_record) is Some(payload) &&
    payload.source is SavedResult(expected_parent, expected_source) &&
    physical_equal(parent, expected_parent) &&
    physical_equal(saved, expected_source) else {
    return -2
  }
  if !first.produced ||
    !first.output_closed ||
    first.pending ||
    first.sdk_payload_invoked {
    return -33
  }
  let context = match
    saved_sdk_read_context(
      value,
      first,
      run,
      current_configuration,
      ContinueDelivery,
      closed_read_phase=true,
    ) {
    Ok(context) => context
    Err(code) => return code
  }
  if first.sdk_payload_record != Some((payload_record, result, binding_index)) {
    return -32
  }
  first.sdk_payload_invoked = true
  first.pending = true
  let prepared = original_sdk_payload_codecs(
    value,
    first,
    context,
    observed_at_ms,
    saved_payload=Some((payload, current_configuration, binding_index)),
  )
  first.sdk_payload_outcome = Some(prepared)
  let result_code = match prepared {
    Ok(encoding) =>
      match encoding.prepare_input() {
        Ok(_) => 0
        Err(issue) => sdk_payload_encoding_issue(issue)
      }
    Err(code) => code
  }
  first.pending = false
  result_code
}
