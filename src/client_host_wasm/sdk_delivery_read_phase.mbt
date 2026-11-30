///|
const JOURNAL_BODY_RESPONSE_TOO_SMALL : Int = -1048576

///|
priv enum JournalBodyRead {
  ExactRead
  PublicationLookup
  BeforeDeliveryWrite
  StagedDeliveryRead
}

///|
fn JournalBodyRead::wire(self : JournalBodyRead) -> Int {
  match self {
    ExactRead => 0
    PublicationLookup => 1
    BeforeDeliveryWrite => 2
    StagedDeliveryRead => 3
  }
}

///|
fn bundle_put_u32(buffer : FixedArray[Byte], offset : Int, word : Int) -> Unit {
  for index in 0..<4 {
    buffer[offset + index] = (word >> (8 * index)).to_byte()
  }
}

///|
fn bundle_get_u32(buffer : Bytes, offset : Int) -> Int {
  let mut word = 0
  for index in 0..<4 {
    word = word | (buffer[offset + index].to_int() << (8 * index))
  }
  word
}

///|
fn read_journal_physical_body_batch(
  physical : Int,
  batch : @host.ClientJournalPhysicalBodyBatch,
  request_bytes : Int,
  oversized_code : (Int) -> Int,
  mode? : JournalBodyRead = ExactRead,
) -> Result[@host.ClientJournalPhysicalBodyBatchResult[Int], Int] {
  guard batch.targets.length() > 0 &&
    batch.targets.length() <= 10 &&
    batch.max_response_bytes >= 16L &&
    batch.max_response_bytes <= 524288L &&
    request_bytes > 0 &&
    request_bytes <= 8192 else {
    return Err(-4)
  }
  let response_capacity = batch.max_response_bytes.to_int()
  let keys : Array[(Bytes, Bytes, Int)] = []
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
    mode.wire(),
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
  let rows : Array[Result[@host.ClientJournalPhysicalRow?, Int]] = []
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
        0 => rows.push(Ok(None))
        2 | 3 if ordinal == count - 1 =>
          rows.push(Err(if code == 3 { oversized_code(ordinal) } else { -41 }))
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
      rows.push(
        Ok(Some({ key, revision, body: response[body_offset:end].to_owned(), })),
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
  physical : Int,
  batch : @host.ClientJournalPhysicalBodyBatch,
  request_bytes : Int,
  oversized_code : (Int) -> Int,
  mode? : JournalBodyRead = ExactRead,
) -> Result[Array[Result[@host.ClientJournalPhysicalRow?, Int]], Int] {
  match
    read_journal_physical_body_batch(
      physical,
      batch,
      request_bytes,
      oversized_code,
      mode~,
    ) {
    Ok(BodyRows(rows)) => Ok(rows)
    Ok(ExactRowsChanged) => Err(-41)
    Ok(ResponseTooSmall(required)) if mode is PublicationLookup &&
      required <= 10L * 524288L + 24576L =>
      Err(JOURNAL_BODY_RESPONSE_TOO_SMALL - required.to_int())
    Ok(ResponseTooSmall(_)) => Err(-4)
    Err(code) => Err(code)
  }
}

///|
/// Transfer one bounded prefix of a dependency phase on the same physical
/// reader. An insufficient window supplies geometry only, so no body is
/// repeated when selecting a smaller page or providing the required capacity.
fn read_saved_publication_group(
  physical : Int,
  keys : Array[String],
) -> Result[Array[Result[@host.ClientJournalPhysicalRow?, Int]], Int] {
  guard !keys.is_empty() && keys.length() <= 8 else { return Err(-4) }
  let mut count = keys.length()
  let mut capacity = 65536
  while count > 0 {
    let requests : Array[@host.ClientJournalPhysicalBodyTarget] = []
    let mut request_bytes = 0
    for index in 0..<count {
      let key = @utf8.encode(keys[index])
      if key.length() != 71 {
        return Err(-32)
      }
      let table = b"publication_contract"
      request_bytes += 12 + table.length() + key.length()
      requests.push({
        key: { namespace_name: "publication_contract", key: keys[index], },
        max_body_bytes: 262144L,
      })
    }
    match
      read_sdk_delivery_body_bundle(
        physical,
        {
          targets: requests,
          exact: [],
          max_response_bytes: capacity.to_int64(),
        },
        request_bytes,
        _ => -31,
        mode=PublicationLookup,
      ) {
      Err(code) if code < -1048576 => {
        let required = -1048576 - code
        if required <= capacity {
          return Err(-41)
        }
        if required <= 524288 {
          capacity = required
        } else {
          count = count / 2
          capacity = 65536
        }
      }
      outcome => return outcome
    }
  }
  Err(-4)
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
  consume : ((String, String) -> Result[@host.ClientJournalPhysicalRow?, Int]) -> Result[
    T,
    Int,
  ],
) -> Result[T, Int] {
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
  expected : Array[(String, String, Int)],
  consume : ((String, String) -> Result[@host.ClientJournalPhysicalRow?, Int]) -> Result[
    T,
    Int,
  ],
  schema_first? : Bool = false,
  oversized_code? : (Int) -> Int = _ => -41,
  mode? : JournalBodyRead = ExactRead,
) -> Result[T, Int] {
  guard context.current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) else {
    return Err(-32)
  }
  let (keys, request_bytes, response_capacity) = match
    sdk_body_bundle_geometry(expected) {
    Err(code) => return Err(code)
    Ok(geometry) => geometry
  }
  // Charge both the transfer slab and decoded row bodies, plus the fixed
  // request/response metadata before issuing the original physical read.
  let working = (2 * response_capacity + request_bytes + 4096).to_int64()
  with_sdk_export_transport_capacity(value, output, working, () => {
    let mut rows : Array[Result[@host.ClientJournalPhysicalRow?, Int]]? = None
    let mut ordinal = 0
    consume((table, key) => {
      if schema_first &&
        table == "result_schema" &&
        ordinal == 0 &&
        rows is None {
        return sdk_run_journal_port(
          value,
          context.current,
          1,
          table,
          key,
          publication=true,
        )
      }
      guard ordinal < expected.length() &&
        expected[ordinal].0 == table &&
        expected[ordinal].1 == key else {
        return Err(-41)
      }
      let bundle = match rows {
        Some(bundle) => bundle
        None => {
          let bundle = match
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
            ) {
            Ok(bundle) => bundle
            Err(code) => return Err(code)
          }
          rows = Some(bundle)
          bundle
        }
      }
      guard ordinal < bundle.length() else { return Err(-41) }
      let row = bundle[ordinal]
      ordinal += 1
      row
    })
  })
}

///|
fn sdk_body_bundle_geometry(
  expected : Array[(String, String, Int)],
) -> Result[(Array[@host.ClientJournalPhysicalBodyTarget], Int, Int), Int] {
  let keys : Array[@host.ClientJournalPhysicalBodyTarget] = []
  let mut request_bytes = 0
  let (control, slot) = @host.client_journal_physical_body_response_layout()
  let mut response_capacity = control.to_int()
  for (namespace_name, key, cap) in expected {
    let table_bytes = @utf8.encode(namespace_name).length()
    let key_bytes = @utf8.encode(key).length()
    guard cap >= 0 && cap <= 524288 else { return Err(-4) }
    request_bytes += 12 + table_bytes + key_bytes
    response_capacity += slot.to_int() + key_bytes + cap
    keys.push({ key: { namespace_name, key, }, max_body_bytes: cap.to_int64(), })
  }
  if request_bytes > 8192 || response_capacity > 524288 {
    return Err(-4)
  }
  Ok((keys, request_bytes, response_capacity))
}

///|
priv enum SavedDeliveryBatchUse {
  FirstDeliveryPayload
  SelectedDeliveryPayload
  TerminalDeliveryPayload
  CodecDeliveryPayload((String, String, Int))
}

///|
/// Only the first delivery accepts these two paid descriptor rows under the
/// predecessor mark. A changed or unlinked proof acquires the original group.
fn saved_first_payload_rows_in_write(
  payload : StoredPayloadRecord,
  predecessor : InstalledJournalRead?,
  expected : Array[(String, String, Int)],
) -> Result[Array[Result[@host.ClientJournalPhysicalRow?, Int]]?, Int] {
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
    extent : Int,
  ) -> Result[@host.ClientJournalPointFactLookup, Int] {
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
  run : Int,
  configuration : Int,
  targets : Array[(String, String, Int)],
  batch_use : SavedDeliveryBatchUse,
  consume : (
    OriginalSDKReadContext,
    (String, String) -> Result[@host.ClientJournalPhysicalRow?, Int],
  ) -> Result[T, Int],
  mode? : JournalBodyRead = StagedDeliveryRead,
) -> Result[T, Int] {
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
  let (keys, request_bytes, response_capacity) = match
    sdk_body_bundle_geometry(expected) {
    Err(code) => return Err(code)
    Ok(geometry) => geometry
  }
  let working = (2 * response_capacity + request_bytes + 4096).to_int64()
  with_sdk_export_transport_capacity(value, output, working, () => {
    let mut retained_rows = None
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
              publication_predecessor=if batch_use is FirstDeliveryPayload {
                Some(predecessor)
              } else {
                None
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
          match
            read_sdk_delivery_body_bundle(
              reader.publication_ticket,
              {
                targets: keys,
                max_response_bytes: response_capacity.to_int64(),
                exact: [],
              },
              request_bytes,
              ordinal => {
                if batch_use is CodecDeliveryPayload(_) && ordinal == 0 {
                  -32
                } else if ordinal < 2 || mode is ExactRead {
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
    let mut ordinal = 0
    let read = (table, key) => {
      guard ordinal < expected.length() &&
        expected[ordinal].0 == table &&
        expected[ordinal].1 == key else {
        return Err(-41)
      }
      guard ordinal < rows.length() else { return Err(-41) }
      let row = rows[ordinal]
      ordinal += 1
      row
    }
    match batch_use {
      FirstDeliveryPayload | CodecDeliveryPayload(_) => ()
      TerminalDeliveryPayload => {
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
