///|
fn sdk_payload_codec_issue(
  issue : @local_run.LocalSDKReadPayloadCodecIssue[Int32],
) -> Int32 {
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
) -> Result[@local_run.LocalSDKPayloadEncoding, Int32] {
  guard sdk_first_delivery(record) is Some(first) else { return Err(-30) }
  with_sdk_delivery_read_phase(value, record, context, first, read => {
    sdk_payload_codecs_from_rows(
      value, record, context, first, observed_at_ms, read,
    )
  })
}

///|
fn saved_sdk_delivery_read(
  value : Instance,
  configuration : StoredRunConfiguration,
) -> @local_run.LocalSDKSavedRead? {
  guard configuration_host_current(value, configuration)
    is Some(
      { installed_read: Some(journal), publication_read: Some(publication), .. },
    ) else {
    return None
  }
  Some({ journal, publication, })
}

///|
fn sdk_payload_codecs_from_rows(
  value : Instance,
  record : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  first : @local_run.LocalSDKReadDeliveryPreparation,
  observed_at_ms : Int64,
  read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32],
  saved_payload~ : (StoredPayloadRecord, Int32, Int32)? = None,
) -> Result[@local_run.LocalSDKPayloadEncoding, Int32] {
  guard retained_sdk_read_request(value, record) is Some(request) &&
    request.result_name == context.result_name &&
    request.format == context.format &&
    sdk_payload_observed_at(observed_at_ms) is Some(observed_at) else {
    return Err(-30)
  }
  let saved_read = if saved_payload is Some(_) && context.closed_saved_read {
    saved_sdk_delivery_read(value, context.current)
  } else {
    None
  }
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
    request.attempt_id,
    observed_at,
    8,
    65536,
    65536,
    (table, key) => {
      // Preserve logical admission order inside the single physical response.
      // The codec admits the schema before it can use any payload row.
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
    saved_read~,
  ).map_err(issue => {
    match issue {
      FirstDeliveryUnconfirmed => -33
      Codecs(issue) => sdk_payload_codec_issue(issue)
      Encoding(CapacityExceeded) => -4
      Encoding(_) => -32
    }
  })
}

///|
fn finish_sdk_payload_selection(
  value : Instance,
  record : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  encoding : @local_run.LocalSDKPayloadEncoding,
) -> Int32 {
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
  handle : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(record) &&
    record.sdk_saved_driver is None &&
    sdk_first_delivery(record) is Some(_) &&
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
  ).bind(encoding => {
    match
      retain_sdk_live_return(
        value,
        record,
        run,
        current_configuration,
        context.finite,
      ) {
      Ok(_) => Ok(encoding)
      Err(code) => {
        encoding.cancel_frames()
        Err(code)
      }
    }
  })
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
  first_handle : Int32,
  payload_record : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
  result : Int32,
  binding_index : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_saved_driver is Some(driver) &&
    sdk_first_delivery(first) is Some(delivery) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) &&
    saved_result_export_parent(value, first.publication)
    is Some((parent, saved)) &&
    value.payload_records.get(payload_record) is Some(payload) &&
    payload.source is SavedResult(expected_parent, expected_source) &&
    physical_equal(parent, expected_parent) &&
    physical_equal(saved, expected_source) else {
    return -2
  }
  if !first.produced || !first.output_closed || first.pending {
    return -33
  }
  if first.sdk_payload_record != Some((payload_record, result, binding_index)) {
    return -32
  }
  guard driver.begin_encoding() else { return -33 }
  first.pending = true
  let prepared = with_saved_sdk_delivery_body(
    value,
    first,
    first,
    run,
    current_configuration,
    @local_run.sdk_read_delivery_phase_rows(delivery),
    CodecDeliveryPayload(@local_run.sdk_read_delivery_schema_target(delivery)),
    (context, read) => {
      sdk_payload_codecs_from_rows(
        value,
        first,
        context,
        delivery,
        observed_at_ms,
        read,
        saved_payload=Some((payload, current_configuration, binding_index)),
      )
    },
    mode=ExactRead,
  )
  let result_code = match prepared {
    Ok(encoding) =>
      if !driver.retain_encoding(encoding) {
        encoding.cancel_frames()
        -33
      } else {
        match encoding.prepare_input() {
          Ok(_) => 0
          Err(issue) => sdk_payload_encoding_issue(issue)
        }
      }
    Err(code) => code
  }
  first.pending = false
  result_code
}
