///|
const SAVED_SOURCE_BUNDLE_UNMATCHED : Int = -1048576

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
fn read_sdk_delivery_body_bundle(
  physical : Int,
  keys : Array[(Bytes, Bytes, Int)],
  request_bytes : Int,
  response_capacity : Int,
  oversized_code : (Int) -> Int,
  saved_source? : (FixedArray[Byte], Bytes)? = None,
) -> Result[Array[Result[@host.ClientJournalPhysicalRow?, Int]], Int] {
  let request : FixedArray[Byte] = FixedArray::make(request_bytes, 0)
  let mut pos = 0
  for (table, key, cap) in keys {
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
  let output : FixedArray[Byte] = FixedArray::make(response_capacity, 0)
  let received = match saved_source {
    Some((facts, run)) =>
      physical_journal_match_saved_source(
        physical, 2, facts, run, request, request_bytes, output, response_capacity,
      )
    None =>
      physical_journal_read_body_bundle(
        physical,
        request,
        request_bytes,
        output,
        response_capacity,
        keys.length(),
      )
  }
  if received == 0 && saved_source is Some(_) {
    return Err(SAVED_SOURCE_BUNDLE_UNMATCHED)
  }
  if received < 0 {
    return Err(received)
  }
  if received > response_capacity {
    return Err(-41)
  }
  let response = output.unsafe_reinterpret_as_bytes()
  let rows : Array[Result[@host.ClientJournalPhysicalRow?, Int]] = []
  let mut offset = 0
  for ordinal, (_, key, cap) in keys {
    if received - offset < 24 || bundle_get_u32(response, offset) != ordinal {
      return Err(-41)
    }
    let row_status = bundle_get_u32(response, offset + 4)
    let key_bytes = bundle_get_u32(response, offset + 8)
    let body_bytes = bundle_get_u32(response, offset + 12)
    if (row_status < 0 || row_status > 3) ||
      key_bytes != key.length() ||
      body_bytes < 0 ||
      body_bytes > cap ||
      key_bytes + body_bytes > received - offset - 24 {
      return Err(-41)
    }
    let mut revision = 0L
    for index in 0..<8 {
      revision = revision |
        (response[offset + 16 + index].to_int().to_int64() << (8 * index))
    }
    let key_offset = offset + 24
    let body_offset = key_offset + key_bytes
    offset = body_offset + body_bytes
    if revision < 0L || response[key_offset:body_offset].to_owned() != key {
      return Err(-41)
    }
    if row_status != 1 {
      if revision != 0L || body_bytes != 0 {
        return Err(-41)
      }
      rows.push(
        match row_status {
          0 => Ok(None)
          3 => Err(oversized_code(ordinal))
          _ => Err(-41)
        },
      )
    } else {
      let key = @utf8.decode(key) catch { _ => return Err(-41) }
      rows.push(
        Ok(
          Some({ key, revision, body: response[body_offset:offset].to_owned(), }),
        ),
      )
    }
  }
  if offset != received {
    return Err(-41)
  }
  Ok(rows)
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
    let requests = []
    let mut request_bytes = 0
    for index in 0..<count {
      let key = @utf8.encode(keys[index])
      if key.length() != 71 {
        return Err(-32)
      }
      let table = b"publication_contract"
      request_bytes += 12 + table.length() + key.length()
      requests.push((table, key, 262144))
    }
    match
      read_sdk_delivery_body_bundle(
        physical,
        requests,
        request_bytes,
        capacity,
        _ => -31,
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
  sealed_rows? : Array[(String, String, Int)] = [],
) -> Result[T, Int] {
  let expected = sealed_rows.copy()
  for row in @local_run.sdk_read_delivery_phase_rows(first) {
    expected.push(row)
  }
  with_sdk_ordered_body_bundle(
    value,
    output,
    context,
    expected,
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
) -> Result[T, Int] {
  guard context.current.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) else {
    return Err(-32)
  }
  let keys = expected.map(row => {
    (@utf8.encode(row.0), @utf8.encode(row.1), row.2)
  })
  let mut request_bytes = 0
  let mut response_capacity = 0
  for (table, key, cap) in keys {
    request_bytes += 12 + table.length() + key.length()
    response_capacity += 24 + key.length() + cap
  }
  if request_bytes > 8192 || response_capacity > 524288 {
    return Err(-4)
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
        return sdk_run_journal_port(value, context.current, 1, table, key)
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
              current.physical,
              keys,
              request_bytes,
              response_capacity,
              oversized_code,
            ) {
            Ok(bundle) => bundle
            Err(code) => return Err(code)
          }
          rows = Some(bundle)
          bundle
        }
      }
      let row = bundle[ordinal]
      ordinal += 1
      row
    })
  })
}
