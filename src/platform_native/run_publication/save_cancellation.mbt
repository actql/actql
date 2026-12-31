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
  writer : @store.NativeStagedResult,
  cancellation : NativeSaveCancellation,
) -> Result[Unit, NativePublicationOutputIssue] {
  let limit = () => {
    if cancellation.observe is Some(_) {
      cancellation.cadence.remaining_write_bytes()
    } else {
      2147483647
    }
  }
  match writer.append_exported(limit, count => cancellation.check(count, 0)) {
    Ok(Ok(true)) => Ok(())
    Ok(Ok(false)) => Err(InvalidOutputConfiguration)
    Ok(Err(issue)) => Err(issue)
    Err(issue) => Err(Store(issue))
  }
}

///|
fn seal_staged_result_cancellable(
  staged : @store.NativeStagedResult,
  request : @payload.PublicationPayloadRequest,
  depth : Int32,
  cancellation : NativeSaveCancellation,
) -> Result[@store.NativePublicationPayloadInfo, NativePublicationOutputIssue] {
  let info = match staged.seal(request, depth) {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  // The original Store operation has returned. Observe cancellation before
  // the terminal publication Write, while the sealed generation is private.
  cancellation.observe_now().map(_ => info)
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

///|
/// A confirmed replay observes the same commit. A fresh save checks the
/// current cancellation before entering its original publisher.
fn NativeRunPublicationService::observe_prepared_commit(
  self : Self,
  committed : NativeRunPublicationResult?,
) -> Result[NativeRunPublicationResult?, NativeRunPublicationIssue] {
  match committed {
    Some(_) => Ok(committed)
    None => self.check_publication_save_cancellation().map(_ => None)
  }
}
