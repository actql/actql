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
