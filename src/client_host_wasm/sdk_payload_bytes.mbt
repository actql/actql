///|
fn sdk_payload_encoding_issue(
  issue : @local_run.LocalSDKPayloadEncodingIssue,
) -> Int32 {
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
  output : StoredPublicationCommitExport,
  first : StoredPublicationCommitExport,
  run : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
) -> Result[Unit, Int32] {
  guard sdk_first_delivery(first) is Some(original) else { return Err(-30) }
  fn validate(
    context : OriginalSDKReadContext,
    read : (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32],
    saved_read : (
      @local_run.LocalSDKPayloadEncoding,
      @local_run.LocalSDKSavedRead,
    )?,
  ) -> Result[Unit, Int32] {
    guard retained_sdk_read_request(value, first) is Some(request) &&
      request.result_name == context.result_name &&
      request.format == context.format &&
      sdk_payload_observed_at(observed_at_ms) is Some(at) else {
      return Err(-30)
    }
    let attempt_id = request.attempt_id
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
      saved_read~,
    ).map_err(sdk_payload_codec_issue)
  }
  if value.publications.get(first.publication) is None &&
    first.sdk_payload_record is Some((payload_handle, _, _)) {
    if sdk_delivery_encoding(first) is Some(encoding) &&
      value.run_configurations.get(current_configuration) is Some(current) &&
      saved_sdk_delivery_read(value, current) is Some(read) &&
      encoding.matches_saved_read(read) {
      let context = match
        saved_sdk_read_context(
          value,
          first,
          run,
          current_configuration,
          ContinueDelivery,
          staged_observation=Some((parent, saved, configuration) => {
            guard saved.reader_payload == Some(payload_handle) else {
              return Err(-32)
            }
            saved_result_read_current(
              value,
              parent,
              configuration,
              saved.request.result_name,
            ).map(_ => true)
          }),
        ) {
        Ok(context) => context
        Err(code) => return Err(code)
      }
      let code = sdk_stamped_saved_payload_binding(
        value, first, context, current_configuration, payload_handle,
      )
      if code != 0 {
        return Err(code)
      }
      // Both the physical continuity and the encoder's nominal first holder
      // are checked in Common. The supplier cannot silently read on this path.
      return validate(context, (_, _) => Err(-41), Some((encoding, read)))
    }
    return with_saved_sdk_delivery_body(
      value,
      output,
      first,
      run,
      current_configuration,
      @local_run.sdk_read_delivery_phase_rows(original),
      TerminalDeliveryPayload,
      (context, read) => {
        let observed = if context.closed_saved_read &&
          sdk_delivery_encoding(first) is Some(encoding) &&
          saved_sdk_delivery_read(value, context.current) is Some(mark) {
          Some((encoding, mark))
        } else {
          None
        }
        validate(context, read, observed)
      },
      mode=ExactRead,
    )
  }
  let context = match
    original_sdk_read_context(
      value,
      first,
      run,
      current_configuration,
      closed_read_phase=true,
    ) {
    Err(code) => return Err(code)
    Ok(context) => context
  }
  let current = sdk_payload_record_current(
    value, first, context, current_configuration,
  )
  if current != 0 {
    return Err(current)
  }
  with_sdk_delivery_read_phase(value, output, context, original, read => {
    validate(context, read, None)
  })
}

///|
// The exact read proved these two already-owned rows during codec admission.
// Still bind them to the active holder, Result coordinates and current view.
fn sdk_stamped_saved_payload_binding(
  value : Instance,
  first : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  configuration : Int32,
  payload_handle : Int32,
) -> Int32 {
  guard value.payload_records.get(payload_handle) is Some(payload) &&
    payload.source is SavedResult(_, _) &&
    payload.record is Some(original) &&
    payload.saved_row is Some((revision, body)) &&
    payload.saved_allocation is Some((allocation_revision, allocation_body, _)) else {
    return -32
  }
  let material = @payload.publication_payload_material_identity(
    @payload.publication_payload_record_request(original),
  )
  sdk_payload_record_current(
    value,
    first,
    context,
    configuration,
    read_sealed=Some((table, key) => {
      if key != material {
        return Err(-32)
      }
      match table {
        table if table == @payload.PUBLICATION_PAYLOAD_NAMESPACE =>
          Ok(Some({ key, revision, body, }))
        "publication_payload_allocation" =>
          Ok(
            Some({ key, revision: allocation_revision, body: allocation_body, }),
          )
        _ => Err(-32)
      }
    }),
  )
}

///|
/// Validate original current/availability and sink backpressure before the
/// physical caller advances its descriptor. Chunk production checks again.
pub fn prepare_publication_sdk_payload_input(
  nonce : Int64,
  first_handle : Int32,
  observed_at_ms : Int64,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    sdk_delivery_encoding(first) is Some(encoding) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) else {
    return -2
  }
  if first.pending {
    return -5
  }
  first.pending = true
  let result = match
    sdk_payload_access_current(
      value, first, first, run, observed_at_ms, current_configuration,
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
/// Feed one bounded physical input to existing framing/serialization/sink
/// Owners. These bytes are offered, not sink-confirmed or durably delivered.
pub fn produce_publication_sdk_payload_chunk(
  nonce : Int64,
  handle : Int32,
  first_handle : Int32,
  source_extent : Int32,
  observed_at_ms : Int64,
  eof : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    sdk_delivery_encoding(first) is Some(encoding) &&
    first.projection is Some(SDKReadDeliveryStorage(_, run)) &&
    value.copies.get(handle) is Some((slot, physical)) &&
    physical_equal(output.slot, slot) else {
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
  if source_extent < 0 || source_extent > 65536 {
    return -4
  }
  let projection = SDKPayloadChunk(first_handle, source_extent, eof)
  if output.projection is Some(original) && original != projection {
    return -33
  }
  output.pending = true
  let access = sdk_payload_access_current(
    value, output, first, run, observed_at_ms, current_configuration,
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
        // The output ticket owns the original source bytes and the returned
        // wire. The copy is synchronous and has no independent raw borrower.
        match
          with_sdk_export_transport_capacity(
            value,
            output,
            source_extent.to_int64() * 2L + 4096L,
            () => {
              let staging : FixedArray[Byte] = FixedArray::make(
                source_extent, 0,
              )
              let raw = staging.unsafe_reinterpret_as_bytes()
              let mut copied = 0
              while copied < source_extent {
                let count = Int32::min(16384, source_extent - copied)
                let offset = journal_bytes_offset(raw) + copied
                if physical_input_copy(physical, copied, offset, count) != count {
                  return Err(issue_code(@buffers.InvalidByte))
                }
                copied += count
              }
              match encoding.feed(raw, eof == 1) {
                Err(issue) => Err(sdk_payload_encoding_issue(issue))
                Ok(encoded) =>
                  @buffers.supply_buffer_output(value.pool, slot, encoded).map_err(issue => {
                      issue_code(issue)
                    },
                  )
              }
            },
          ) {
          Err(code) => code
          Ok(_) => {
            output.produced = true
            0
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
  handle : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.commit_exports.get(handle) is Some(output) &&
    output.produced &&
    !output.closing &&
    output.projection is Some(SDKPayloadChunk(first_handle, _, _)) &&
    output.sdk_payload_parent == Some(first_handle) &&
    value.commit_exports.get(first_handle) is Some(first) &&
    sdk_delivery_encoding(first) is Some(encoding) else {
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
