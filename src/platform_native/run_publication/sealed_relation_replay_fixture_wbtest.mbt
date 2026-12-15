///|
const SEALED_RELATION_CHUNK_BYTES = 65536

///|
/// Replay the original canonical rows to a provisional consumer. The Store
/// checks the physical digest and file generation. The independent Relation
/// hash checks the exact row order and bytes against the checked export.
/// The consumer may publish its output only after this function succeeds.
fn replay_sealed_relation(
  store : @store.Store,
  original : @store.NativePublicationPayloadInfo,
  cancellation : NativeSaveCancellation,
  emit : (Bytes) -> Result[Unit, NativePublicationOutputIssue],
) -> Result[Unit, NativePublicationOutputIssue] {
  if original.durable_codec_cid !=
    @execution.ordered_rows_canonical_contract_cid() {
    return Err(InvalidOutputConfiguration)
  }
  match cancellation.observe_now() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let reader = match
    store.open_payload_reader(
      original.material_generation_cid,
      expected_seal=original,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  let result = replay_sealed_relation_reader(
    reader, original, cancellation, emit,
  )
  match result {
    Ok(_) => Ok(())
    Err(issue) =>
      match reader.close() {
        Ok(_) => Err(issue)
        Err(cleanup) =>
          Err(
            match issue {
              SaveCancelled => SaveCancellationCleanup(None, cleanup)
              SaveCancellationObservation(original) =>
                SaveCancellationCleanup(Some(original), cleanup)
              Snapshot(original) => SnapshotCleanup(original, cleanup)
              Store(original) => StoreCleanup(original, cleanup)
              _ => StoreCleanup(@store.StateCollision, cleanup)
            },
          )
      }
  }
}

///|
fn replay_sealed_relation_reader(
  reader : @store.PayloadReader,
  original : @store.NativePublicationPayloadInfo,
  cancellation : NativeSaveCancellation,
  emit : (Bytes) -> Result[Unit, NativePublicationOutputIssue],
) -> Result[Unit, NativePublicationOutputIssue] {
  let logical = @sha.hasher()
  let mut bytes = 0L
  try {
    @sha.update(logical, b"{\"sort\":\"relation\",\"value\":")
    while true {
      let chunk = match reader.next(SEALED_RELATION_CHUNK_BYTES) {
        Ok(value) => value
        Err(issue) => return Err(Store(issue))
      }
      let count = chunk.bytes.length()
      if count.to_int64() > original.generation.size - bytes ||
        (count == 0 && !chunk.eof) {
        return Err(Store(@store.DigestMismatch))
      }
      bytes += count.to_int64()
      if count > 0 {
        @sha.update(logical, chunk.bytes)
        match cancellation.check(count, 0) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        match emit(chunk.bytes) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      }
      if chunk.eof {
        break
      }
    }
    @sha.update(logical, b"}")
    if bytes != original.generation.size ||
      "sha256:" + @sha.finish_hex(logical) != original.logical_relation_cid {
      return Err(Store(@store.DigestMismatch))
    }
  } catch {
    @sha.ClosedHasher | @sha.MessageTooLong | @sha.InvalidAsciiRange =>
      return Err(Snapshot(@publication.CaptureIssuanceEncoding))
  }
  reader
  .finish()
  .map_err(issue => NativePublicationOutputIssue::Store(issue))
  .bind(_ => cancellation.observe_now())
}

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
priv enum SealedResultReplayStep {
  ReplayProgress
  ReplayRow(String)
  ReplayComplete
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
) -> Result[SealedResultReplayStep, @publication.CapturedRunIssuanceIssue] {
  let original = self.original
  let fenced = original.store.capture_wire_replay_in_write()
  guard !self.closed && original.seal.val is Some(seal) else {
    return Err(@publication.CaptureIssuanceEncoding)
  }
  if self.offset < self.pending.length() {
    let row = self.pending[self.offset]
    self.offset += 1
    return Ok(ReplayRow(row))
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
        @local.sealed_capture_replay_chunk_bytes,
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
    return Ok(ReplayComplete)
  }
  guard reader.next(@local.sealed_capture_replay_chunk_bytes) is Ok(chunk) &&
    (fenced || original.cancellation.check(chunk.bytes.length(), 1) is Ok(_)) &&
    @publication.feed_durable_result_row_frames(frames, chunk.bytes) is Ok(rows) else {
    return Err(@publication.CaptureIssuanceEncoding)
  }
  self.pending = rows
  self.eof = chunk.eof
  Ok(ReplayProgress)
}
