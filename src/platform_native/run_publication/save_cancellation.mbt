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
fn append_staged_result_text(
  writer : @store.NativeStagedResult,
  cancellation : NativeSaveCancellation,
  text : String,
) -> Result[Unit, NativePublicationOutputIssue] {
  let bytes = @utf8.encode(text)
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
