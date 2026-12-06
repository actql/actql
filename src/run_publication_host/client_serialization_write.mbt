///|
pub(all) enum ClientSerializationWriteIssue[Cause] {
  Row(ClientSerializationInputIssue)
  Encoding(@publication.ContentSerializationIssue)
  Write(Cause)
  WorkExhausted
  Cancelled
  Execution(Error)
}

///|
let client_content_write_chunk_bytes = 16384

///|
/// The sink borrows one byte view through its acknowledgement. Encoding
/// charges the original allowance even when a poll or physical write fails.
pub async fn[Cause] write_client_serialization_input(
  input : ClientSerializationInput,
  max_work : Int32,
  cancelled : () -> Bool,
  write : async (BytesView) -> Result[Unit, Cause] noraise,
) -> (
  Result[
    @publication.ContentByteCompletion,
    ClientSerializationWriteIssue[Cause],
  ],
  Int32,
) noraise {
  let mut work = 0
  let result : Result[
    @publication.ContentByteCompletion,
    ClientSerializationWriteIssue[Cause],
  ] = @async.handle_cancellation(() => {
    if cancelled() {
      return Err(Cancelled)
    }
    let (_, maximum) = @publication.content_byte_generation_limits(
      input.encoder,
    )
    let buffer : FixedArray[Byte] = FixedArray::make(
      Int32::max(1, Int32::min(client_content_write_chunk_bytes, maximum)),
      0,
    )
    let backing = buffer.unsafe_reinterpret_as_bytes()
    let pieces : Array[Bytes] = []
    let mut used = 0
    let mut until_yield = 4096
    for row in -1..<input.rows {
      if row >= 0 &&
        start_client_serialization_input_row(input, row) is Err(issue) {
        return Err(Row(issue))
      }
      while true {
        let allowance = Int32::min(32, max_work - work)
        if allowance <= 0 {
          return Err(WorkExhausted)
        }
        pieces.clear()
        let (advance, consumed) = @publication.advance_content_byte_pieces(
          input.encoder,
          allowance,
          piece => pieces.push(piece),
        )
        work += consumed
        until_yield -= consumed
        let ready = match advance {
          Ok(ready) => ready
          Err(issue) => return Err(Encoding(issue))
        }
        for piece in pieces {
          for offset = 0; offset < piece.length(); {
            let length = Int32::min(
              buffer.length() - used,
              piece.length() - offset,
            )
            buffer.blit_from_bytes(used, piece, offset, length)
            used += length
            if used == buffer.length() {
              if cancelled() || @async.is_being_cancelled() {
                return Err(Cancelled)
              }
              if write(backing[:used]) is Err(cause) {
                return Err(Write(cause))
              }
              used = 0
            }
            continue offset + length
          }
        }
        if until_yield <= 0 {
          @async.sleep(0)
          if cancelled() || @async.is_being_cancelled() {
            return Err(Cancelled)
          }
          until_yield = 4096
        }
        if ready {
          break
        }
      }
    }
    if cancelled() || @async.is_being_cancelled() {
      return Err(Cancelled)
    }
    if used > 0 && write(backing[:used]) is Err(cause) {
      return Err(Write(cause))
    }
    if cancelled() || @async.is_being_cancelled() {
      return Err(Cancelled)
    }
    @publication.finish_content_bytes(input.encoder).map_err(issue => {
      Encoding(issue)
    })
  }).unwrap_or(Err(Cancelled)) catch {
    cause => Err(Execution(cause))
  }
  if result is Err(_) {
    @publication.cancel_content_byte_encoder(input.encoder)
  }
  (result, work)
}
