///|
priv enum JournalBodyRead {
  ExactRead
  PublicationLookup
  BeforeDeliveryWrite
  StagedDeliveryRead
}

///|
fn JournalBodyRead::wire(self : JournalBodyRead) -> Int32 {
  match self {
    ExactRead => 0
    PublicationLookup => 1
    BeforeDeliveryWrite => 2
    StagedDeliveryRead => 3
  }
}

///|
fn bundle_put_u32(
  buffer : FixedArray[Byte],
  offset : Int32,
  word : Int32,
) -> Unit {
  for index in 0..<4 {
    buffer[offset + index] = (word >> (8 * index)).to_byte()
  }
}

///|
fn bundle_get_u32(buffer : Bytes, offset : Int32) -> Int32 {
  let mut word = 0
  for index in 0..<4 {
    word = word | (buffer[offset + index].to_int() << (8 * index))
  }
  word
}

///|
fn read_journal_physical_body_batch(
  physical : Int32,
  batch : @host.ClientJournalPhysicalBodyBatch,
  request_bytes : Int32,
  oversized_code : (Int32) -> Int32,
  mode~ : JournalBodyRead = ExactRead,
) -> Result[@host.ClientJournalPhysicalBodyBatchResult[Int32], Int32] {
  @host.read_client_journal_physical_body_window(batch, (batch, transfer) => {
    transfer_journal_physical_body_batch(
      physical, batch, request_bytes, oversized_code, mode, transfer,
    )
  })
}

///|
fn transfer_journal_physical_body_batch(
  physical : Int32,
  batch : @host.ClientJournalPhysicalBodyBatch,
  request_bytes : Int32,
  oversized_code : (Int32) -> Int32,
  mode : JournalBodyRead,
  transfer : @host.ClientJournalPhysicalBodyTransfer,
) -> Result[@host.ClientJournalPhysicalBodyBatchResult[Int32], Int32] {
  guard batch.targets.length() > 0 &&
    batch.targets.length() <= 10 &&
    batch.max_response_bytes >= 16L &&
    batch.max_response_bytes <= 524288L &&
    request_bytes > 0 &&
    request_bytes <= 8192 else {
    return Err(-4)
  }
  let response_capacity = batch.max_response_bytes.to_int()
  let keys : Array[(Bytes, Bytes, Int32)] = []
  let request : FixedArray[Byte] = FixedArray::make(request_bytes, 0)
  let mut pos = 0
  for target in batch.targets {
    let table = @utf8.encode(target.key.namespace_name)
    let key = @utf8.encode(target.key.key)
    guard target.max_body_bytes >= 0L &&
      target.max_body_bytes <= 524288L &&
      12 + table.length() + key.length() <= request_bytes - pos else {
      return Err(-4)
    }
    let cap = target.max_body_bytes.to_int()
    keys.push((table, key, cap))
    bundle_put_u32(request, pos, table.length())
    bundle_put_u32(request, pos + 4, key.length())
    bundle_put_u32(request, pos + 8, cap)
    pos += 12
    for byte in table {
      request[pos] = byte
      pos += 1
    }
    for byte in key {
      request[pos] = byte
      pos += 1
    }
  }
  guard pos == request_bytes else { return Err(-41) }
  let output : FixedArray[Byte] = FixedArray::make(response_capacity, 0)
  guard batch.exact.is_empty() else { return Err(-41) }
  let received = physical_journal_read_body_batch(
    physical,
    mode.wire() | (if transfer is PrepaidBodyWindow { 4 } else { 0 }),
    request,
    request_bytes,
    output,
    response_capacity,
    keys.length(),
  )
  if received < 0 {
    return Err(received)
  }
  let (control64, slot64) = @host.client_journal_physical_body_response_layout()
  let control = control64.to_int()
  let slot = slot64.to_int()
  guard received >= control && received <= response_capacity else {
    return Err(-41)
  }
  let response = output.unsafe_reinterpret_as_bytes()
  let kind = bundle_get_u32(response, 0)
  let count = bundle_get_u32(response, 4)
  let required = reader_evidence_word(response, 8).reinterpret_as_int64()
  if kind == 3 &&
    transfer is PrepaidBodyWindow &&
    count == 0 &&
    received == control &&
    required == control64 {
    return Ok(@host.BodyWindowUnfunded)
  }
  if kind == 1 &&
    count == 0 &&
    received == control &&
    required > response_capacity.to_int64() {
    return Ok(@host.ResponseTooSmall(required))
  }
  guard kind == 0 &&
    count > 0 &&
    count <= keys.length() &&
    required == received.to_int64() else {
    return Err(-41)
  }
  let rows : FixedArray[Result[@host.ClientJournalPhysicalRow?, Int32]] = FixedArray::make(
    count,
    Ok(None),
  )
  let mut offset = control
  for ordinal in 0..<count {
    let (_, key, cap) = keys[ordinal]
    guard received - offset >= slot &&
      bundle_get_u32(response, offset) == ordinal else {
      return Err(-41)
    }
    let code = bundle_get_u32(response, offset + 4)
    let revision = reader_evidence_word(response, offset + 8).reinterpret_as_int64()
    let key_bytes = reader_evidence_word(response, offset + 16).reinterpret_as_int64()
    let body_bytes = reader_evidence_word(response, offset + 24).reinterpret_as_int64()
    offset += slot
    if code != 1 {
      guard revision == 0L && key_bytes == 0L && body_bytes == 0L else {
        return Err(-41)
      }
      match code {
        0 => ()
        2 | 3 if ordinal == count - 1 =>
          rows[ordinal] = Err(
            if code == 3 {
              oversized_code(ordinal)
            } else {
              -41
            },
          )
        _ => return Err(-41)
      }
    } else {
      guard revision >= 0L &&
        key_bytes == key.length().to_int64() &&
        body_bytes >= 0L &&
        body_bytes <= cap.to_int64() &&
        key_bytes + body_bytes <= (received - offset).to_int64() else {
        return Err(-41)
      }
      let body_offset = offset + key_bytes.to_int()
      let end = body_offset + body_bytes.to_int()
      guard response[offset:body_offset].to_owned() == key else {
        return Err(-41)
      }
      let key = @utf8.decode(key) catch { _ => return Err(-41) }
      rows[ordinal] = Ok(
        Some({ key, revision, body: response[body_offset:end].to_owned(), }),
      )
      offset = end
    }
  }
  guard offset == received &&
    (count == keys.length() || rows[count - 1] is Err(_)) else {
    return Err(-41)
  }
  Ok(@host.BodyRows(rows))
}

///|
fn read_sdk_delivery_body_bundle(
  physical : Int32,
  batch : @host.ClientJournalPhysicalBodyBatch,
  request_bytes : Int32,
  oversized_code : (Int32) -> Int32,
  mode~ : JournalBodyRead = ExactRead,
) -> Result[FixedArray[Result[@host.ClientJournalPhysicalRow?, Int32]], Int32] {
  match
    read_journal_physical_body_batch(
      physical,
      batch,
      request_bytes,
      oversized_code,
      mode~,
    ) {
    Ok(BodyRows(rows)) => Ok(rows)
    Ok(ExactRowsChanged | BodyWindowUnfunded) => Err(-41)
    Ok(ResponseTooSmall(_)) => Err(-4)
    Err(code) => Err(code)
  }
}

///|
/// Transfer a selected row in a closed, already funded Publication Read.
fn read_saved_publication_point(
  physical : Int32,
  namespace_name : String,
  key : String,
) -> Result[@host.ClientJournalPhysicalRow?, Int32] {
  guard @local_run.local_sdk_ordered_body_window([(namespace_name, key, 262144)])
    is Some((targets, request_bytes, response_bytes)) else {
    return Err(-41)
  }
  read_sdk_delivery_body_bundle(
    physical,
    { targets, exact: [], max_response_bytes: response_bytes.to_int64(), },
    request_bytes,
    _ => -41,
  ).bind(rows => {
    match rows {
      [row] => row
      _ => Err(-41)
    }
  })
}

///|
fn read_saved_publication_group(
  physical : Int32,
  keys : Array[String],
) -> Result[FixedArray[Result[@host.ClientJournalPhysicalRow?, Int32]], Int32] {
  @local_run.read_local_sdk_saved_publication_window(keys, batch => {
    let mut request_bytes = 0
    for target in batch.targets {
      request_bytes += 12 +
        @utf8.encode(target.key.namespace_name).length() +
        @utf8.encode(target.key.key).length()
    }
    read_journal_physical_body_batch(
      physical,
      batch,
      request_bytes,
      _ => -31,
      mode=PublicationLookup,
    )
  }).map_err(saved_read_window_code)
}

///|
fn saved_read_window_code(
  issue : @local_run.LocalSavedReadWindowIssue[Int32],
) -> Int32 {
  match issue {
    @local_run.InvalidSavedReadTarget => -32
    @local_run.ExhaustedSavedReadWindow => -4
    @local_run.ChangedSavedReadWindow => -41
    @local_run.SavedReadPhysicalIssue(code) => code
  }
}

///|
/// The single read phase binds local row copies to this invocation. The first
/// Common read triggers the physical bundle, after the original binding checks.
/// The codec still uses its separately selected immutable schema.
fn[T] with_sdk_delivery_read_phase(
  value : Instance,
  output : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  first : @local_run.LocalSDKReadDeliveryPreparation,
  consume : ((String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32]) -> Result[
    T,
    Int32,
  ],
) -> Result[T, Int32] {
  with_sdk_ordered_body_bundle(
    value,
    output,
    context,
    @local_run.sdk_read_delivery_phase_rows(first),
    consume,
    schema_first=true,
  )
}

///|
fn[T] with_sdk_ordered_body_bundle(
  value : Instance,
  output : StoredPublicationCommitExport,
  context : OriginalSDKReadContext,
  expected : Array[(String, String, Int32)],
  consume : ((String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32]) -> Result[
    T,
    Int32,
  ],
  schema_first~ : Bool = false,
  oversized_code~ : (Int32) -> Int32 = _ => -41,
  mode~ : JournalBodyRead = ExactRead,
) -> Result[T, Int32] {
  guard context.current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) else {
    return Err(-32)
  }
  guard @local_run.local_sdk_ordered_body_window(expected)
    is Some((keys, request_bytes, response_capacity)) else {
    return Err(-4)
  }
  // Charge both the transfer slab and decoded row bodies, plus the fixed
  // request/response metadata before issuing the original physical read.
  let working = (2 * response_capacity + request_bytes + 4096).to_int64()
  with_sdk_export_transport_capacity(value, output, working, () => {
    let read = @local_run.local_sdk_ordered_body_reader(
      keys,
      () => {
        read_sdk_delivery_body_bundle(
          current.publication_ticket,
          {
            targets: keys,
            exact: [],
            max_response_bytes: response_capacity.to_int64(),
          },
          request_bytes,
          oversized_code,
          mode~,
        )
      },
      -41,
      leading=if schema_first {
        Some(
          (
            "result_schema",
            key => {
              sdk_run_journal_port(
                value,
                context.current,
                1,
                "result_schema",
                key,
                publication=true,
              )
            },
          ),
        )
      } else {
        None
      },
    )
    consume(read)
  })
}

///|
priv enum SavedDeliveryBatchUse {
  FirstDeliveryPayload
  SelectedDeliveryPayload
  TerminalDeliveryPayload
  TerminalDeliveryWrite(@local_run.LocalSDKPayloadEncoding)
  CodecDeliveryPayload((String, String, Int32))
}

///|
/// Only the first delivery accepts these two paid descriptor rows under the
/// predecessor mark. A changed or unlinked proof acquires the original group.
fn saved_first_payload_rows_in_write(
  payload : StoredPayloadRecord,
  predecessor : InstalledJournalRead?,
  expected : Array[(String, String, Int32)],
) -> Result[FixedArray[Result[@host.ClientJournalPhysicalRow?, Int32]]?, Int32] {
  guard predecessor is Some((reader, stamp, returned)) &&
    payload.saved_points is Some((payload_point, allocation_point)) &&
    expected
    is [
      (payload_table, payload_key, payload_extent),
      (allocation_table, allocation_key, allocation_extent),
    ] else {
    return Ok(None)
  }
  fn observe(
    point : @host.ClientJournalReadPoint,
    table : String,
    key : String,
    extent : Int32,
  ) -> Result[@host.ClientJournalPointFactLookup, Int32] {
    point.lookup(stamp, reader, returned, { namespace_name: table, key, }, actual => {
      if actual <= extent.to_int64() {
        Ok(())
      } else {
        Err(-41)
      }
    })
  }
  let sealed_row = match
    observe(payload_point, payload_table, payload_key, payload_extent) {
    Ok(@host.PointObserved(Some(row))) => row
    Ok(_) => return Ok(None)
    Err(code) => return Err(code)
  }
  match
    observe(
      allocation_point, allocation_table, allocation_key, allocation_extent,
    ) {
    Ok(@host.PointObserved(Some(row))) =>
      Ok(Some([Ok(Some(sealed_row)), Ok(Some(row))]))
    Ok(_) => Ok(None)
    Err(code) => Err(code)
  }
}

///|
/// The proposal already selected its keys. Authenticate the exact Run and
/// public index in the same physical read as the sealed payload and staged
/// delivery rows. Common consumes the latter only after the binding accepts
/// the sealed record and allocation. The charged copies end with this export.
fn[T] with_saved_sdk_delivery_body(
  value : Instance,
  output : StoredPublicationCommitExport,
  first : StoredPublicationCommitExport,
  run : Int32,
  configuration : Int32,
  targets : Array[(String, String, Int32)],
  batch_use : SavedDeliveryBatchUse,
  consume : (
    OriginalSDKReadContext,
    (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int32],
  ) -> Result[T, Int32],
  mode~ : JournalBodyRead = StagedDeliveryRead,
) -> Result[T, Int32] {
  let handle = match batch_use {
    FirstDeliveryPayload => {
      guard mode is BeforeDeliveryWrite &&
        targets.is_empty() &&
        first.sdk_payload_record is None &&
        saved_result_export_parent(value, first.publication)
        is Some((_, original)) &&
        original.reader_payload is Some(handle) else {
        return Err(-32)
      }
      handle
    }
    _ => {
      guard first.sdk_payload_record is Some((handle, _, _)) else {
        return Err(-32)
      }
      handle
    }
  }
  guard value.payload_records.get(handle) is Some(payload) else {
    return Err(-32)
  }
  let payload_rows = sdk_saved_payload_rows(payload)
  if payload_rows.length() != 2 {
    return Err(-32)
  }
  let expected = []
  if batch_use is CodecDeliveryPayload(target) {
    expected.push(target)
  }
  for row in payload_rows {
    expected.push(row)
  }
  for target in targets {
    expected.push(target)
  }
  guard @local_run.local_sdk_ordered_body_window(expected)
    is Some((keys, request_bytes, response_capacity)) else {
    return Err(-4)
  }
  let working = (2 * response_capacity + request_bytes + 4096).to_int64()
  with_sdk_export_transport_capacity(value, output, working, () => {
    let mut retained_rows = None
    let mut borrowed_delivery_source = false
    let mut window = (keys, request_bytes, response_capacity)
    let context = match
      saved_sdk_read_context(
        value,
        first,
        run,
        configuration,
        ContinueDelivery,
        staged_observation=Some((parent, saved, current) => {
          guard saved.reader_payload == Some(handle) &&
            payload.source is SavedResult(actual_parent, actual_saved) &&
            physical_equal(parent, actual_parent) &&
            physical_equal(saved, actual_saved) &&
            current.host_current is Some(ticket) &&
            value.host_currents.get(ticket) is Some(reader) else {
            return Err(-32)
          }
          let predecessor : Ref[InstalledJournalRead?] = Ref(None)
          match
            observe_saved_result_source_points(
              value,
              parent,
              current,
              saved,
              true,
              publication_predecessor=match batch_use {
                FirstDeliveryPayload | TerminalDeliveryWrite(_) =>
                  Some(predecessor)
                _ => None
              },
              borrow_delivery_source=match batch_use {
                TerminalDeliveryWrite(encoding) =>
                  Some((journal, publication) => {
                    borrowed_delivery_source = match (journal, publication) {
                      (Some(journal), Some(publication)) =>
                        encoding.matches_saved_read({ journal, publication, })
                      _ => false
                    }
                    borrowed_delivery_source
                  })
                _ => None
              },
            ) {
            Err(code) => return Err(code)
            Ok(false) => return Err(-41)
            Ok(true) => ()
          }
          let phase_current = saved_journal_phase_current(
            value, parent, current, ticket, reader,
          )
          match
            saved_first_payload_rows_in_write(
              payload,
              predecessor.val,
              expected,
            ) {
            Ok(Some(rows)) =>
              return phase_current().map(_ => {
                retained_rows = Some(rows)
                true
              })
            Ok(None) => ()
            Err(code) => return Err(code)
          }
          if borrowed_delivery_source {
            guard @local_run.local_sdk_ordered_body_window(targets)
              is Some(delivery) else {
              return Err(-4)
            }
            window = delivery
          }
          let (window_keys, window_request, window_response) = window
          match
            read_sdk_delivery_body_bundle(
              reader.publication_ticket,
              {
                targets: window_keys,
                max_response_bytes: window_response.to_int64(),
                exact: [],
              },
              window_request,
              ordinal => {
                if batch_use is CodecDeliveryPayload(_) && ordinal == 0 {
                  -32
                } else if (!borrowed_delivery_source && ordinal < 2) ||
                  mode is ExactRead {
                  -41
                } else {
                  -32
                }
              },
              mode~,
            ) {
            Ok(rows) =>
              phase_current().map(_ => {
                retained_rows = Some(rows)
                true
              })
            Err(code) => Err(code)
          }
        }),
      ) {
      Ok(context) => context
      Err(code) => return Err(code)
    }
    guard retained_rows is Some(rows) else { return Err(-41) }
    let (window_keys, _, _) = window
    let read = @local_run.local_sdk_ordered_body_reader(
      window_keys,
      () => Ok(rows),
      -41,
    )
    match batch_use {
      FirstDeliveryPayload | CodecDeliveryPayload(_) => ()
      TerminalDeliveryWrite(_) if borrowed_delivery_source => {
        let code = sdk_stamped_saved_payload_binding(
          value, first, context, configuration, handle,
        )
        if code != 0 {
          return Err(code)
        }
      }
      TerminalDeliveryPayload | TerminalDeliveryWrite(_) => {
        let code = sdk_payload_record_current(
          value,
          first,
          context,
          configuration,
          read_sealed=Some(read),
        )
        if code != 0 {
          return Err(code)
        }
      }
      SelectedDeliveryPayload => {
        guard first.sdk_payload_record is Some((seen, _, binding)) &&
          seen == handle else {
          return Err(-32)
        }
        match
          sdk_saved_payload_selected_binding(
            value,
            payload,
            context,
            configuration,
            binding,
            read_sealed=Some(read),
          ) {
          Err(code) => return Err(code)
          Ok(_) => ()
        }
      }
    }
    consume(context, read)
  })
}
