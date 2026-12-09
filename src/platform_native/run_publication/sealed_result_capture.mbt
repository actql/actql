///|
const CAPTURE_REPLAY_CHUNK_BYTES = 65536

///|
priv struct SealedResultCapture {
  store : @store.Store
  seal : Ref[@store.NativePublicationPayloadInfo?]
  cancellation : NativeSaveCancellation
  row_bytes : Int32
  depth : Int32
}

///|
priv struct SealedResultCaptureReader {
  original : SealedResultCapture
  mut reader : @store.PayloadReader?
  mut frames : @publication.DurableResultRowFrames?
  mut pending : Array[String]
  mut offset : Int32
  mut eof : Bool
  mut closed : Bool
}

///|
/// A pass owns only its current extent reader and framing state. Starting a
/// later pass returns to the same seal, never to the execution's row table.
fn SealedResultCapture::open(
  self : SealedResultCapture,
) -> SealedResultCaptureReader {
  {
    original: self,
    reader: None,
    frames: None,
    pending: [],
    offset: 0,
    eof: false,
    closed: false,
  }
}

///|
fn SealedResultCapture::replay(
  self : SealedResultCapture,
) -> @publication.CapturedResultReplay {
  let reader = self.open()
  let reopen = if self.store.supports_capture_wire_replay() {
    Some(() => self.replay())
  } else {
    None
  }
  @publication.captured_result_replay(
    () => reader.poll(),
    () => reader.close(),
    reopen~,
  )
}

///|
/// Every value is bounded by its observed maximum in the exact checked
/// export. Six ASCII bytes per UTF-16 unit bound JSON field-name escapes.
fn sealed_capture_row_bound(
  output : @publication_host.PublicationOutputExport,
  fields : Array[String],
  bytes : Int64,
) -> Int32? {
  guard output.fixed_measurement() is Ok(measured) &&
    measured.column_max_value_bytes.length() == fields.length() else {
    return None
  }
  let mut bound = 2L
  for index, field in fields {
    bound += 4L +
      field.length().to_int64() * 6L +
      measured.column_max_value_bytes[index].to_int64()
    if bound >= bytes {
      return Some(bytes.to_int())
    }
  }
  Some(bound.to_int())
}

///|
fn SealedResultCaptureReader::close(self : SealedResultCaptureReader) -> Unit {
  if self.closed {
    return
  }
  self.closed = true
  if self.reader is Some(reader) {
    ignore(reader.close())
  }
  if self.frames is Some(frames) {
    @publication.cancel_durable_result_row_frames(frames)
  }
  self.reader = None
  self.frames = None
  self.pending = []
}

///|
fn SealedResultCaptureReader::poll(
  self : SealedResultCaptureReader,
) -> Result[
  @publication.CapturedResultReplayStep,
  @publication.CapturedRunIssuanceIssue,
] {
  let original = self.original
  let fenced = original.store.capture_wire_replay_in_write()
  guard !self.closed && original.seal.val is Some(seal) else {
    return Err(@publication.CaptureIssuanceEncoding)
  }
  if self.offset < self.pending.length() {
    let row = self.pending[self.offset]
    self.offset += 1
    return Ok(@publication.ReplayRow(row))
  }
  self.pending = []
  self.offset = 0
  if self.reader is None {
    guard (fenced || original.cancellation.observe_now() is Ok(_)) &&
      seal.durable_codec_cid == @execution.ordered_rows_canonical_contract_cid() &&
      @publication.prepare_durable_result_row_frames(
        seal.generation.size,
        seal.row_count,
        original.row_bytes,
        original.depth,
        CAPTURE_REPLAY_CHUNK_BYTES,
      )
      is Ok(frames) &&
      original.store.open_payload_reader(
        seal.material_generation_cid,
        expected_seal=seal,
      )
      is Ok(reader) else {
      return Err(@publication.CaptureIssuanceEncoding)
    }
    self.frames = Some(frames)
    self.reader = Some(reader)
  }
  let reader = self.reader.unwrap()
  let frames = self.frames.unwrap()
  if self.eof {
    guard @publication.finish_durable_result_row_frames(frames) is Ok(summary) &&
      summary.rows == seal.row_count &&
      summary.bytes == seal.generation.size &&
      (fenced || original.cancellation.observe_now() is Ok(_)) &&
      reader.finish() is Ok(_) else {
      return Err(@publication.CaptureIssuanceEncoding)
    }
    self.reader = None
    self.frames = None
    self.closed = true
    return Ok(@publication.ReplayComplete)
  }
  guard reader.next(CAPTURE_REPLAY_CHUNK_BYTES) is Ok(chunk) &&
    (fenced || original.cancellation.check(chunk.bytes.length(), 1) is Ok(_)) &&
    @publication.feed_durable_result_row_frames(frames, chunk.bytes) is Ok(rows) else {
    return Err(@publication.CaptureIssuanceEncoding)
  }
  self.pending = rows
  self.eof = chunk.eof
  Ok(@publication.ReplayProgress)
}
