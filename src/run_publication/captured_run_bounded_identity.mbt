///|
fn capture_key_wire(
  name : String,
  limit : Int32,
) -> Bytes raise @encode.EncodeFailure {
  let writer = @encode.writer(limit, 1, 1)
  @encode.string_value(writer, name)
  @utf8.encode(@encode.finish(writer))
}

///|
// Only the structural schema is applied to the projection. The original
// array members are admitted and emitted to every relevant digest separately.
fn[E] read_stored_capture_shape(
  ranges : StoredCaptureRanges,
  window : Int32,
  max_bytes : Int32,
  max_depth : Int32,
  read : (Int64, Int32) -> Result[Bytes, E],
) -> Result[@json.CanonicalValue, StoredPublicationReadIssue[E]] {
  guard ranges.context is Some(context) && ranges.results is Some(results) else {
    return Err(References)
  }
  let output = Buffer(capacity=Int32::min(window, max_bytes))
  fn append(bytes : Bytes) -> Bool {
    guard bytes.length() <= max_bytes - output.length() else { return false }
    output.write_bytesview(bytes[:])
    true
  }
  fn write_key(name : String) -> Bool {
    let key = capture_key_wire(name, max_bytes) catch { _ => return false }
    append(key) && append(b":")
  }
  fn originals(
    fields : Array[(String, StoredCaptureRange)],
  ) -> Result[Unit, StoredPublicationReadIssue[E]] {
    for (name, range) in fields {
      guard write_key(name) else { return Err(Bounds) }
      let mut offset = range.start
      while offset < range.end {
        let count = Int64::min(window.to_int64(), range.end - offset).to_int()
        let bytes = match read(offset, count) {
          Ok(bytes) if bytes.length() == count => bytes
          Ok(_) => return Err(References)
          Err(issue) => return Err(Read(issue))
        }
        guard append(bytes) else { return Err(Bounds) }
        offset += count.to_int64()
      }
      guard append(b",") else { return Err(Bounds) }
    }
    Ok(())
  }
  guard append(b"{") else { return Err(Bounds) }
  if originals(ranges.envelope) is Err(issue) {
    return Err(issue)
  }
  guard append(b"\"effect_context\":{") else { return Err(Bounds) }
  if originals(context) is Err(issue) {
    return Err(issue)
  }
  guard append(b"\"result_values\":{") else { return Err(Bounds) }
  for index, (name, _) in results {
    guard (index == 0 || append(b",")) && write_key(name) && append(b"[]") else {
      return Err(Bounds)
    }
  }
  guard append(b"}}}") else { return Err(Bounds) }
  let wire = @utf8.decode(output.to_bytes()) catch {
    _ => return Err(References)
  }
  parse_contract_wire(wire, max_bytes, max_bytes, max_depth, data_keys=true).map_err(issue => {
      Contract(issue)
    },
  )
}

///|
struct StoredCaptureIdentity {
  identity : String
  receipt : @json.CanonicalValue
  context : @json.CanonicalValue
  retained_nodes : Int32
  retained_text : Int32
}

///|
pub fn StoredCaptureIdentity::retained_geometry(self : Self) -> (Int32, Int32) {
  (self.retained_nodes, self.retained_text)
}

///|
pub fn[E] admit_stored_capture_windows(
  expected : String,
  extent : Int64,
  window : Int32,
  max_bytes : Int32,
  max_results : Int32,
  max_depth : Int32,
  read : (Int64, Int32) -> Result[Bytes, E],
  fund : (EffectPreviewIdentityConstructionInventory) -> Bool,
) -> Result[StoredCaptureIdentity, StoredPublicationReadIssue[E]] {
  guard extent > 0L &&
    extent <= max_bytes.to_int64() &&
    max_depth > 4 &&
    window > 0 else {
    return Err(Bounds)
  }
  let controls = (max_results + 40).to_int64()
  let base = EffectPreviewIdentityConstructionInventory::{
    record_headers: controls,
    reference_slots: 6L * controls + max_depth.to_int64(),
    scalar_words: 5L * controls,
    owned_utf16_units: window.to_int64(),
    owned_wire_bytes: 4L * window.to_int64(),
  }
  guard fund(base) else { return Err(Bounds) }
  let ranges = match
    observe_stored_capture_ranges(
      extent,
      window,
      max_depth,
      max_results,
      Int32::min(window, max_bytes),
      read,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard ranges.context is Some(context) && ranges.results is Some(results) else {
    return Err(References)
  }
  let mut shape_bytes = 40L
  for fields in [ranges.envelope, context] {
    for (name, value) in fields {
      shape_bytes += 6L * name.length().to_int64() +
        4L +
        value.end -
        value.start
    }
  }
  let mut row_bytes = 1L
  for (name, value) in results {
    shape_bytes += 6L * name.length().to_int64() + 6L
    row_bytes = Int64::max(row_bytes, value.item_bytes)
  }
  let shape_bytes = Int64::min(shape_bytes, max_bytes.to_int64()).to_int()
  let row_bytes = Int64::min(row_bytes * 6L, max_bytes.to_int64()).to_int()
  guard protocol_wire_codec_construction_inventory(
      shape_bytes, shape_bytes, max_depth,
    )
    is Some(metadata) &&
    protocol_wire_codec_construction_inventory(row_bytes, row_bytes, max_depth)
    is Some(row) &&
    fund({
      record_headers: base.record_headers +
      metadata.record_headers +
      row.record_headers +
      window.to_int64(),
      reference_slots: base.reference_slots +
      metadata.reference_slots +
      row.reference_slots +
      window.to_int64(),
      scalar_words: base.scalar_words +
      metadata.scalar_words +
      row.scalar_words +
      row_bytes.to_int64(),
      owned_utf16_units: base.owned_utf16_units +
      metadata.owned_utf16_units +
      row.owned_utf16_units,
      owned_wire_bytes: base.owned_wire_bytes +
      metadata.owned_wire_bytes +
      row.owned_wire_bytes,
    }) else {
    return Err(Bounds)
  }
  read_stored_capture_shape(ranges, window, shape_bytes, max_depth, read).bind(shape => {
    inspect_stored_capture_identity(
      ranges,
      shape,
      expected,
      window,
      shape_bytes,
      max_depth,
      read,
      row_bytes~,
    )
  })
}

///|
/// Admit the original envelope and both canonical identities without
/// materializing the Result rows. This result is not a PublicationContract:
/// its context is usable for evidence checks, not for issuing or storing wire.
fn[E] inspect_stored_capture_identity(
  ranges : StoredCaptureRanges,
  shape : @json.CanonicalValue,
  expected : String,
  window : Int32,
  max_bytes : Int32,
  max_depth : Int32,
  read : (Int64, Int32) -> Result[Bytes, E],
  row_bytes~ : Int32 = max_bytes,
) -> Result[StoredCaptureIdentity, StoredPublicationReadIssue[E]] {
  let spec = contract_spec("captured_run").unwrap()
  if validate_bounded_contract(
      spec, shape, true, max_bytes, max_bytes, max_depth,
    )
    is Err(issue) {
    return Err(Contract(issue))
  }
  guard evidence_string(shape, "captured_run_cid") == Some(expected) &&
    evidence_object(shape, "receipt") is Ok(receipt) &&
    evidence_object(shape, "effect_context") is Ok(context) &&
    evidence_string(context, "effect_context_cid") is Some(effect_context_cid) &&
    evidence_object(context, "result_fields") is Ok(fields) &&
    evidence_object(context, "result_artifacts") is Ok(artifacts) &&
    ranges.results is Some(results) &&
    @json.object_field_count(fields) == Some(results.length()) &&
    @json.object_field_count(artifacts) == Some(results.length()) else {
    return Err(References)
  }
  let capture_hash = @sha.hasher()
  let context_hash = @sha.hasher()
  fn outer(bytes : Bytes) -> Unit raise @sha.HashFailure {
    @sha.update(capture_hash, bytes)
  }
  fn both(bytes : Bytes) -> Unit raise @sha.HashFailure {
    outer(bytes)
    @sha.update(context_hash, bytes)
  }
  fn canonical(
    value : @json.CanonicalValue,
  ) -> Bytes raise @encode.EncodeFailure {
    @utf8.encode(@json.stringify_value(value, max_bytes, max_bytes, max_depth))
  }
  try {
    outer(b"{")
    let mut wrote_outer = false
    for (name, value) in @json.object_fields(shape).unwrap() {
      if name == "captured_run_cid" {
        continue
      }
      if wrote_outer {
        outer(b",")
      }
      wrote_outer = true
      outer(capture_key_wire(name, max_bytes))
      outer(b":")
      if name != "effect_context" {
        outer(canonical(value))
        continue
      }
      both(b"{")
      let mut wrote_outer_context = false
      let mut wrote_context = false
      for (key, field) in @json.object_fields(context).unwrap() {
        if wrote_outer_context {
          outer(b",")
        }
        wrote_outer_context = true
        let key_wire = capture_key_wire(key, max_bytes)
        outer(key_wire)
        outer(b":")
        if key == "effect_context_cid" {
          outer(canonical(field))
          continue
        }
        if wrote_context {
          @sha.update(context_hash, b",")
        }
        wrote_context = true
        @sha.update(context_hash, key_wire)
        @sha.update(context_hash, b":")
        if key != "result_values" {
          both(canonical(field))
          continue
        }
        both(b"{")
        let sorted = results.copy()
        sorted.sort_by((left, right) => {
          @canonical.compare_utf16(left.0, right.0)
        })
        for index, (result, range) in sorted {
          guard @json.object_field(fields, result) is Some(field_wire) &&
            evidence_string_array(field_wire) is Some(row_fields) &&
            @json.object_field(artifacts, result) is Some(artifact) &&
            @json.object_field(artifact, "actual_row_count")
            is Some(@json.Number(raw_count)) &&
            @scalar.read_safe_integer(raw_count) is Some(row_count) &&
            evidence_string(artifact, "logical_result_cid") is Some(logical) else {
            return Err(References)
          }
          if index != 0 {
            both(b",")
          }
          both(capture_key_wire(result, max_bytes))
          both(b":")
          let mut offset = range.start
          let original = inspect_stored_captured_rows(
            row_fields,
            range.end - range.start,
            row_count,
            row_bytes,
            window,
            max_depth - 4,
            () => {
              if offset == range.end {
                return Ok(None)
              }
              let count = Int64::min(window.to_int64(), range.end - offset).to_int()
              read(offset, count).map(bytes => {
                offset += count.to_int64()
                Some(bytes)
              })
            },
            both,
          )
          match original {
            Ok(identity) if identity == logical => ()
            Ok(_) => return Err(References)
            Err(issue) => return Err(issue)
          }
        }
        both(b"}")
      }
      both(b"}")
    }
    outer(b"}")
    guard "sha256:" + @sha.finish_hex(context_hash) == effect_context_cid &&
      "sha256:" + @sha.finish_hex(capture_hash) == expected else {
      return Err(References)
    }
    let retained = @json.representation_extent(
      shape, max_bytes, max_depth, max_bytes,
    )
    Ok({
      identity: expected,
      receipt,
      context,
      retained_nodes: retained.nodes.to_int(),
      retained_text: retained.text_utf16_units.to_int(),
    })
  } catch {
    _ => Err(Bounds)
  }
}
