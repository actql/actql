///|
pub(all) struct ResultDeliveryRowAdmission {
  units : Double
  window : Double
}

///|
pub suberror ResultDeliveryRowsIssue {
  InvalidDeliveryWorkspace
  DeliveryRowSerialization(DeliverySerializationIssue)
}

///|
pub(all) struct ResultDeliveryRowIO {
  read : async (async (FixedArray[String]) -> Unit, (async (Int32) -> Double)?) -> Unit
  write : async (Bytes) -> Unit
  check_cancellation : () -> Unit raise
}

///|
pub(all) struct ResultDeliveryRowWorkspace {
  window : Double
  grow : (Int32) -> ResultDeliveryRowAdmission raise
  retain : async (
    FixedArray[String],
    (ResultDeliveryRowAdmission, Int32) -> Unit raise,
  ) -> Unit
}

///|
priv enum ResultDeliveryRowsPhase {
  DeliveryRowsOpening(Bytes)
  DeliveryRowsReading
  DeliveryRowsDraining
  DeliveryRowsClosed
}

///|
pub(all) enum ResultDeliveryRowOutput {
  DeliveryRowInput
  DeliveryRowBytes(Bytes)
  DeliveryRowFraming(Bytes)
}

///|
struct ResultDeliveryRows {
  mut phase : ResultDeliveryRowsPhase
  mut batch : ArrayView[String]?
  mut index : Int32
  mut encoded : Int64
}

///|
pub fn result_delivery_rows(prefix : Bytes) -> ResultDeliveryRows {
  { phase: DeliveryRowsOpening(prefix), batch: None, index: 0, encoded: 0L, }
}

///|
/// The physical producer supplies one already funded batch in response to
/// DeliveryRowInput. The driver releases the batch when its last row is taken.
pub fn ResultDeliveryRows::supply(
  self : Self,
  batch : ArrayView[String],
) -> Unit {
  self.batch = if batch.is_empty() { None } else { Some(batch) }
  self.index = 0
}

///|
pub fn ResultDeliveryRows::end_input(self : Self) -> Unit {
  self.phase = DeliveryRowsDraining
}

///|
pub fn ResultDeliveryRows::finished(self : Self) -> Bool {
  self.phase is DeliveryRowsClosed
}

///|
pub fn ResultDeliveryRows::row_count(self : Self) -> Int64 {
  self.encoded
}

///|
/// A pull reader and an async push sink use the same prefix, row and suffix
/// order. Finish is called only after the final batch and its source check.
pub fn[E] ResultDeliveryRows::drive_result_delivery_rows(
  self : Self,
  row : (String) -> Result[Bytes, E],
  finish : () -> Result[Bytes, E],
) -> Result[ResultDeliveryRowOutput, E] {
  if self.phase is DeliveryRowsOpening(prefix) {
    self.phase = DeliveryRowsReading
    return Ok(DeliveryRowFraming(prefix))
  }
  if self.batch is Some(batch) {
    let original = batch[self.index]
    self.index += 1
    if self.index == batch.length() {
      self.batch = None
    }
    return row(original).map(bytes => {
      self.encoded += 1L
      DeliveryRowBytes(bytes)
    })
  }
  if self.phase is DeliveryRowsDraining {
    return finish().map(bytes => {
      self.phase = DeliveryRowsClosed
      DeliveryRowFraming(bytes)
    })
  }
  Ok(DeliveryRowInput)
}

///|
/// Use the same physical frame and framing owner for one prepared IPC batch.
/// The row count is the actual prefix accepted by that message.
pub fn[E] ResultDeliveryRows::drive_result_delivery_batches(
  self : Self,
  encode : (ArrayView[String]) -> Result[(Bytes, Int32), E],
  finish : () -> Result[Bytes, E],
  invalid : E,
) -> Result[ResultDeliveryRowOutput, E] {
  if self.batch is Some(batch) {
    let offered = batch[self.index:]
    return encode(offered).bind(encoded => {
      let (bytes, count) = encoded
      if count < 1 || count > offered.length() || bytes.is_empty() {
        return Err(invalid)
      }
      self.index += count
      self.encoded += count.to_int64()
      if self.index == batch.length() {
        self.batch = None
      }
      Ok(DeliveryRowBytes(bytes))
    })
  }
  // With no retained input, use the same opening, EOF and finish transitions.
  self.drive_result_delivery_rows(_ => Err(invalid), finish)
}

///|
/// Growth returns any staged output before adding to the workspace holding.
pub async fn deliver_result_row_batches(
  io : ResultDeliveryRowIO,
  serializer : ResultDeliverySerializer,
  workspace : ResultDeliveryRowWorkspace?,
  limit : Double,
) -> Unit {
  deliver_result_row_chunks(
    io.read,
    (chunk, _) => (io.write)(chunk),
    io.check_cancellation,
    serializer,
    workspace,
    limit,
  )
}

///|
/// Deliver the encoded bytes and the number of whole rows each chunk ends.
/// Framing writes never add to the row count.
pub async fn deliver_result_row_chunks(
  read : async (async (FixedArray[String]) -> Unit, (async (Int32) -> Double)?) -> Unit,
  write : async (Bytes, Int64) -> Unit,
  check_cancellation : () -> Unit raise,
  serializer : ResultDeliverySerializer,
  workspace : ResultDeliveryRowWorkspace?,
  limit : Double,
) -> Unit {
  if workspace is Some(funding) &&
    !(funding.window >= 1.0 && funding.window <= limit) {
    raise InvalidDeliveryWorkspace
  }
  let rows = match begin_result_delivery_bytes(serializer) {
    Ok(prefix) => result_delivery_rows(prefix)
    Err(issue) => raise DeliveryRowSerialization(issue)
  }
  let encode = row => next_result_delivery_row_bytes(serializer, row)
  let finish = () => finish_result_delivery_bytes(serializer)
  let mut window = workspace.map(funding => funding.window).unwrap_or(limit)
  let mut units = 0.0
  let mut bytes = 0
  let mut count_rows = 0L
  let mut parts : Array[Bytes] = []
  defer {
    parts = []
  }
  fn retain(
    value : ResultDeliveryRowAdmission,
    needed : Int32,
  ) -> Double raise {
    if !(value.units >= needed.to_double() &&
      value.window >= 1.0 &&
      value.window <= window) {
      raise InvalidDeliveryWorkspace
    }
    units = value.units
    window = value.window
    units
  }
  async fn flush() {
    if bytes == 0 {
      return
    }
    let chunk = join_result_delivery_chunks(parts[:], bytes)
    let rows = count_rows
    parts = []
    bytes = 0
    count_rows = 0L
    write(chunk, rows)
  }
  async fn drain() {
    while true {
      match rows.drive_result_delivery_rows(encode, finish) {
        Err(issue) => raise DeliveryRowSerialization(issue)
        Ok(DeliveryRowInput) => break
        Ok(DeliveryRowFraming(chunk)) => {
          flush()
          write(chunk, 0L)
        }
        Ok(DeliveryRowBytes(chunk)) => {
          let count = chunk.length()
          if count == 0 {
            continue
          }
          if count.to_double() > window {
            flush()
            write(chunk, 1L)
          } else {
            if count.to_double() > window - bytes.to_double() {
              flush()
            }
            parts.push(chunk)
            bytes += count
            count_rows += 1L
          }
        }
      }
    }
  }
  drain()
  read(
    batch => {
      check_cancellation()
      if workspace is Some(funding) {
        let needed = batch
          .iter()
          .fold(init=0, (size, row) => Int32::max(size, row.length()))
        if needed.to_double() > units {
          flush()
          retain((funding.grow)(needed), needed) |> ignore
        }
        (funding.retain)(batch, (admission, needed) => {
          retain(admission, needed) |> ignore
        })
      }
      rows.supply(batch.exact_view())
      drain()
      if workspace is None {
        flush()
      }
    },
    workspace.map(funding => {
      async fn(needed) {
        flush()
        retain((funding.grow)(needed), needed)
      }
    }),
  )
  flush()
  rows.end_input()
  drain()
}
