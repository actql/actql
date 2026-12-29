///|
/// A presentation of the same stdout JSONL stream. Keep the incomplete UTF-8
/// frame across chunk boundaries and publish only after the final row.
priv struct LocalTableDisplay {
  owner : LocalCommandPreparationOriginal
  limit : Int32
  partial : Array[Byte]
  rows : Array[@publication.ResultMaterialRow]
  mut shape : (@publication.ResultMaterialSchema, Int64)?
  mut failure : String?
  finish_exposure : Ref[Int32?]
}

///|
fn LocalTableDisplay::new(
  owner : LocalCommandPreparationOriginal,
  limit : Int32,
) -> LocalTableDisplay {
  {
    owner,
    limit,
    partial: [],
    rows: [],
    shape: None,
    failure: None,
    finish_exposure: Ref(None),
  }
}

///|
fn LocalTableDisplay::fund(
  self : Self,
  units : @execution.PreparationRepresentationUnits,
) -> Bool {
  let amount = @execution.preparation_representation_cost(units)
  guard amount is Some(bytes) else {
    self.failure = Some("LocalCommandPreparationLayoutUnavailable")
    return false
  }
  let owner = self.owner
  guard owner.journal_read_open &&
    !owner.closing &&
    !owner.closed &&
    owner.primary is None &&
    owner.read_failure is None &&
    owner.journal is Some(journal) &&
    owner.read is Some(read) else {
    self.failure = Some("LocalReadOriginalCustodyUnavailable")
    return false
  }
  try {
    command_preparation_result(
      journal
      .retain_original_read_frame(read, bytes)
      .map_err(issue => CommandRead(issue)),
      stage=Some("table display"),
    )
    true
  } catch {
    ClientStop(reason) => {
      self.failure = Some(reason)
      false
    }
  }
}

///|
fn LocalTableDisplay::accept(
  self : Self,
  bytes : Bytes,
) -> @local_result.NativeResultSinkWrite {
  let n = bytes.length().to_int64()
  // Charge the admitted bytes once for framing, checked cells and display
  // text. Padding is funded from the measured widths at finish.
  if !self.fund(local_host_metadata_units(3L * n, 4L * n, 3L * n, 3L * n)) {
    return SinkChunkFailed(0, 0)
  }
  guard self.shape is Some((schema, expected)) else {
    return SinkChunkFailed(0, 0)
  }
  for byte in bytes {
    if byte != 0x0a {
      self.partial.push(byte)
      continue
    }
    let wire = @utf8.decode(Bytes::from_array(self.partial)) catch {
      _ => return SinkChunkFailed(0, 0)
    }
    guard self.rows.length().to_int64() < expected &&
      @publication.admit_result_material_row(schema, wire) is Ok(row) else {
      return SinkChunkFailed(0, 0)
    }
    self.rows.push(row)
    self.partial.clear()
  }
  SinkChunkConfirmed
}

///|
fn LocalTableDisplay::finish(self : Self) -> Bool {
  guard self.shape is Some((schema, expected)) &&
    self.partial.is_empty() &&
    self.rows.length().to_int64() == expected else {
    return false
  }
  match
    @publication.render_result_material_table(
      schema,
      self.rows,
      self.rows.length(),
      self.limit,
      reserve_output=bytes => {
        self.fund({
          ..local_host_metadata_units(1L, 1L, 0L, bytes),
          owned_wire_bytes: bytes,
        })
      },
    ) {
    Err(_) => {
      if self.failure is None {
        self.failure = Some("LocalReadCapacityExceeded")
      }
      false
    }
    Ok(text) => {
      let bytes = @utf8.encode(text)
      match write_native_result_stdout(bytes) {
        SinkChunkConfirmed => {
          if flush_stdout_ffi() {
            return true
          }
          self.finish_exposure.val = Some(bytes.length())
        }
        SinkChunkFailed(_, possible) =>
          self.finish_exposure.val = Some(possible)
      }
      self.failure = Some("LocalResultTableOutputUnknown")
      false
    }
  }
}
