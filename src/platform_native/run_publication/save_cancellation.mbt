///|
priv struct NativeSaveCancellation {
  observe : (() -> Result[Bool, @store.NativePublicationStoreIssue])?
  cadence : @publication_host.ClientSaveCancellationCadence
}

///|
fn NativeSaveCancellation::observe_now(
  self : Self,
) -> Result[Unit, NativePublicationOutputIssue] {
  guard self.observe is Some(observe) else { return Ok(()) }
  match observe() {
    Ok(false) => {
      self.cadence.observed()
      Ok(())
    }
    Ok(true) => Err(SaveCancelled)
    Err(issue) => Err(SaveCancellationObservation(issue))
  }
}

///|
fn NativeSaveCancellation::check(
  self : Self,
  bytes : Int32,
  advances : Int32,
  incomplete_work~ : Int32 = 0,
) -> Result[Unit, NativePublicationOutputIssue] {
  if self.observe is Some(_) &&
    self.cadence.record(bytes, advances, incomplete_work~) {
    self.observe_now()
  } else {
    Ok(())
  }
}

///|
fn cancel_writer_after_save_cancellation(
  writer : @store.PayloadWriter,
  issue : NativePublicationOutputIssue,
) -> NativePublicationOutputIssue {
  match writer.cancel() {
    Ok(_) => issue
    Err(cleanup) =>
      SaveCancellationCleanup(
        match issue {
          SaveCancellationObservation(original) => Some(original)
          _ => None
        },
        cleanup,
      )
  }
}

///|
fn append_mirrored_result_batch(
  output : @publication_host.PublicationOutputExport,
  writer : @store.NativeStagedResult,
  cancellation : NativeSaveCancellation,
) -> Result[Unit, NativePublicationOutputIssue] {
  guard output.take_mirrored_payload() is Some(bytes) else {
    return Err(InvalidOutputConfiguration)
  }
  append_staged_result_bytes(writer, cancellation, bytes)
}

///|
fn append_staged_result_bytes(
  writer : @store.NativeStagedResult,
  cancellation : NativeSaveCancellation,
  bytes : Bytes,
) -> Result[Unit, NativePublicationOutputIssue] {
  if cancellation.observe is None {
    return writer.append(bytes).map_err(issue => Store(issue))
  }
  let mut offset = 0
  while offset < bytes.length() {
    let count = Int32::min(
      bytes.length() - offset,
      cancellation.cadence.remaining_write_bytes(),
    )
    let chunk = if count == bytes.length() {
      bytes
    } else {
      bytes[offset:offset + count].to_owned()
    }
    if writer.append(chunk) is Err(issue) {
      return Err(Store(issue))
    }
    offset += count
    if cancellation.check(count, 0) is Err(issue) {
      return Err(issue)
    }
  }
  Ok(())
}

///|
fn seal_staged_result_cancellable(
  staged : @store.NativeStagedResult,
  request : @payload.PublicationPayloadRequest,
  digest : String,
  row_bytes : Int32,
  depth : Int32,
  cancellation : NativeSaveCancellation,
) -> Result[@store.NativePublicationPayloadInfo, NativePublicationOutputIssue] {
  let refusal : Ref[NativePublicationOutputIssue?] = Ref(None)
  let observe_bytes = cancellation.observe.map(_ => {
    let first = Ref(true)
    bytes => {
      // Observe once after sealing and entering the new reader. Subsequent
      // chunks use the same cancellation cadence as the save writer.
      let permitted = if first.val {
        first.val = false
        cancellation.observe_now()
      } else {
        cancellation.check(bytes, 0, incomplete_work=1)
      }
      permitted.map_err(issue => {
        refusal.val = Some(issue)
        @store.RecoveryRequired
      })
    }
  })
  staged
  .seal(request, digest, row_bytes, depth, observe_bytes?)
  .map_err(issue => {
    match (refusal.val, issue) {
      (Some(original), @store.RecoveryRequired) => original
      (
        Some(original),
        @store.OperationCleanup(Some(@store.RecoveryRequired), cleanup),
      ) =>
        SaveCancellationCleanup(
          match original {
            SaveCancellationObservation(observation) => Some(observation)
            _ => None
          },
          cleanup,
        )
      _ => Store(issue)
    }
  })
}

///|
// Stay at the same bounded file writer. An output batch may span multiple
// observation intervals, so split even a single large exported row. Count
// the previous chunk only after append_stream successfully wrote it.
fn[Issue] append_cancellable_result_stream(
  writer : @store.PayloadWriter,
  cancellation : NativeSaveCancellation,
  next : () -> Result[String?, Issue],
  finish : () -> Result[String, Issue],
  cancellation_issue : (NativePublicationOutputIssue) -> Issue,
) -> Result[Result[Unit, Issue], @store.NativePublicationStoreIssue] {
  guard cancellation.observe is Some(_) else {
    return writer.append_stream(
      () => next().map(chunk => chunk.map(text => @utf8.encode(text))),
      () => finish().map(text => @utf8.encode(text)),
    )
  }
  let mut pending = b""
  let mut offset = 0
  let mut written = 0
  let mut finished = false
  writer.append_stream(
    () => {
      if cancellation.check(written, 0) is Err(issue) {
        return Err(cancellation_issue(issue))
      }
      if offset == pending.length() {
        if finished {
          return Ok(None)
        }
        pending = match next() {
          Ok(Some(text)) => @utf8.encode(text)
          Ok(None) => {
            finished = true
            match finish() {
              Ok(text) => @utf8.encode(text)
              Err(issue) => return Err(issue)
            }
          }
          Err(issue) => return Err(issue)
        }
        offset = 0
      }
      written = Int32::min(
        cancellation.cadence.remaining_write_bytes(),
        pending.length() - offset,
      )
      let chunk = if offset == 0 && written == pending.length() {
        pending
      } else {
        pending[offset:offset + written].to_owned()
      }
      offset += written
      Ok(Some(chunk))
    },
    () => Ok(b""),
  )
}

///|
/// Check once after the final seal, before constructing a publication plan.
/// The Journal Write separately arbitrates a cancellation that wins later.
fn NativeRunPublicationService::check_publication_save_cancellation(
  self : Self,
) -> Result[Unit, NativeRunPublicationIssue] {
  guard self.save_cancellation is Some(observe) else { return Ok(()) }
  match observe() {
    Ok(false) => Ok(())
    Ok(true) => Err(SaveCancelled)
    Err(issue) => Err(Store(issue))
  }
}
