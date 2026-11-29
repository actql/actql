///|
fn sdk_payload_encoding_issue(
  issue : @local_run.LocalSDKPayloadEncodingIssue,
) -> Int {
  match issue {
    CapacityExceeded => -4
    Sink(DeliverySinkChunkOutstanding)
    | Sink(DeliverySinkClosed)
    | Sink(DeliverySinkSourceIncomplete) => -33
    _ => -32
  }
}

///|
/// Canonicalize this physical sample with the existing Common time codec.
/// Installed Local uses a nonnegative physical Unix clock.
fn sdk_payload_observed_at(milliseconds : Int64) -> String? {
  if milliseconds < 0L {
    return None
  }
  @values.epoch_milliseconds_timestamp(milliseconds)
}

///|
fn sdk_payload_access_current(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  observed_at_ms : Int64,
  current_configuration : Int,
) -> Result[Unit, Int] {
  let sealed_rows = if context.retained_saved_delivery &&
    first.sdk_payload_record is Some((handle, _, _)) &&
    value.payload_records.get(handle) is Some(payload) {
    sdk_saved_payload_rows(payload)
  } else {
    []
  }
  if sealed_rows.is_empty() {
    let current = sdk_payload_record_current(
      value, first, context, current_configuration,
    )
    if current != 0 {
      return Err(current)
    }
  }
  guard first.sdk_delivery_first is Some(original) else { return Err(-30) }
  with_sdk_delivery_read_phase(
    value,
    first,
    context,
    original,
    read => {
      if !sealed_rows.is_empty() {
        let current = sdk_payload_record_current(
          value,
          first,
          context,
          current_configuration,
          read_sealed=Some(read),
        )
        if current != 0 {
          return Err(current)
        }
      }
      guard first.state_borrow is Some(input) &&
        sdk_read_request_fields(value, input.slot) is Some(request) &&
        required_text(request, "result_name") == Some(context.result_name) &&
        required_text(request, "format") == Some(context.format) &&
        required_text(request, "attempt_id") is Some(attempt_id) &&
        sdk_payload_observed_at(observed_at_ms) is Some(at) else {
        return Err(-30)
      }
      @local_run.validate_local_sdk_payload_encoding_source_current(
        context.source,
        context.current.account,
        context.finite,
        context.selection,
        context.sdk.adoption_cid,
        context.owner,
        context.view,
        original,
        context.result_name,
        context.format,
        attempt_id,
        at,
        8,
        read,
        context.check_current,
      ).map_err(sdk_payload_codec_issue)
    },
    sealed_rows~,
  )
}

///|
/// Validate original current/availability and sink backpressure before the
/// physical caller advances its descriptor. Chunk production checks again.
pub fn prepare_publication_sdk_payload_input(
  nonce : Int64,
  first_handle : Int,
  observed_at_ms : Int64,
  current_configuration : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_payload_outcome is Some(Ok(encoding)) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) else {
    return -2
  }
  if first.pending {
    return -5
  }
  let context = match
    original_sdk_read_context(
      value,
      first,
      run,
      current_configuration,
      closed_read_phase=true,
    ) {
    Ok(context) => context
    Err(code) => return code
  }
  first.pending = true
  let result = match
    sdk_payload_access_current(
      value, first, context, observed_at_ms, current_configuration,
    ) {
    Err(code) => code
    Ok(_) =>
      match encoding.prepare_input() {
        Ok(_) => 0
        Err(issue) => sdk_payload_encoding_issue(issue)
      }
  }
  first.pending = false
  result
}

///|
fn sdk_payload_owned_bytes(
  value : Instance,
  raw : @buffers.BufferBorrow,
) -> Result[Bytes, Int] {
  if raw.slot.wire_length > 65536 {
    return Err(-4)
  }
  match @buffers.filled_payload_input_bytes(value.pool, raw) {
    Some(bytes) => Ok(bytes)
    None => Err(-33)
  }
}

///|
/// Feed one bounded physical input to existing framing/serialization/sink
/// Owners. These bytes are offered, not sink-confirmed or durably delivered.
pub fn produce_publication_sdk_payload_chunk(
  nonce : Int64,
  handle : Int,
  first_handle : Int,
  input : Int,
  observed_at_ms : Int64,
  eof : Int,
  current_configuration : Int,
) -> Int {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_payload_outcome is Some(Ok(encoding)) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) &&
    value.copies.get(input) is Some((raw_slot, raw_physical)) else {
    return -2
  }
  if handle == first_handle ||
    output.publication != first.publication ||
    (eof != 0 && eof != 1) {
    return -3
  }
  if output.closing || output.output_closed || output.pending {
    return -5
  }
  let projection = SDKPayloadChunk(first_handle, input, eof)
  if output.projection is Some(original) && original != projection {
    return -33
  }
  let context = match
    original_sdk_read_context(
      value,
      first,
      run,
      current_configuration,
      closed_read_phase=true,
    ) {
    Ok(context) => context
    Err(code) => return code
  }
  output.pending = true
  let access = sdk_payload_access_current(
    value, first, context, observed_at_ms, current_configuration,
  )
  let result = match access {
    Err(code) => code
    Ok(_) =>
      if output.produced {
        0
      } else if output.invoked {
        -33
      } else {
        output.invoked = true
        output.projection = Some(projection)
        output.sdk_payload_parent = Some(first_handle)
        let raw = @buffers.borrow_filled_payload_input(value.pool, raw_slot, () => {
          physical_reader_stop(raw_physical, handle) == 0
        })
        match raw {
          Err(issue) => issue_code(issue)
          Ok(raw) => {
            output.state_borrow = Some(raw)
            match sdk_payload_owned_bytes(value, raw) {
              Err(code) => code
              Ok(bytes) =>
                match encoding.feed(bytes, eof == 1) {
                  Err(issue) => sdk_payload_encoding_issue(issue)
                  Ok(encoded) => {
                    let code = status(
                      @buffers.supply_buffer_output(
                        value.pool,
                        output.slot,
                        encoded,
                      ),
                    )
                    if code == 0 {
                      output.produced = true
                    }
                    code
                  }
                }
            }
          }
        }
      }
  }
  output.pending = false
  result
}

///|
/// Record physical acceptance of this exact offered chunk through the existing
/// sink Owner. This is not a new read/publisher permit or durable Store receipt.
pub fn confirm_publication_sdk_payload_chunk(
  nonce : Int64,
  handle : Int,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    output.produced &&
    !output.closing &&
    output.projection is Some(SDKPayloadChunk(first_handle, _, _)) &&
    output.sdk_payload_parent == Some(first_handle) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    first.sdk_payload_outcome is Some(Ok(encoding)) else {
    return -2L
  }
  if output.sdk_payload_confirmed is Some(original) {
    return original
  }
  // Only this actual owned produced slot proves an empty output. Do not
  // convert a generic NoOutstandingChunk refusal into an acknowledgement.
  let progress = match @buffers.buffer_length(value.pool, output.slot) {
    Some(0) => encoding.observe_empty_output()
    Some(_) => encoding.confirm_chunk()
    None => return -33L
  }
  match progress {
    Err(issue) => sdk_payload_encoding_issue(issue).to_int64()
    Ok(confirmed) => {
      output.sdk_payload_confirmed = Some(confirmed)
      confirmed
    }
  }
}
