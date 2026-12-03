///|
/// Portable owner of sink-confirmed delivery progress. Reading bytes from a
/// retained Result is not evidence that a sink accepted them. Environment
/// adapters offer one bounded chunk, perform the physical write, and then
/// report the exact confirmed prefix through this state machine.
#derive(Eq, Debug)
pub(all) enum DeliverySinkProgressIssue {
  DeliverySinkInvalidLimit
  DeliverySinkClosed
  DeliverySinkChunkOutstanding
  DeliverySinkNoOutstandingChunk
  DeliverySinkConfirmationMismatch
  DeliverySinkLimitExceeded
  DeliverySinkSourceIncomplete
  DeliverySinkHashFailure
}

///|
#derive(Eq, Debug)
pub(all) struct DeliverySinkSummary {
  confirmed_bytes : Int64
  delivered_sha256 : String
}

///|
pub(all) enum DeliverySinkFailureObservation {
  NoOffer
  OfferNotInvoked
  InvokedOfferFailed(Int32, Int32?)
}

///|
struct DeliverySinkProgress {
  max_bytes : Int64
  hash : @sha.Hasher
  mut confirmed_bytes : Int64
  mut state : DeliverySinkState
}

///|
priv enum DeliverySinkState {
  ReadyForChunk
  OfferedChunk(Bytes)
  OfferedFinalChunk(Bytes)
  ReadyForFinish
  FailedSink
  FinishedSink(String)
}

///|
pub fn prepare_delivery_sink_progress(
  max_bytes : Int64,
) -> Result[DeliverySinkProgress, DeliverySinkProgressIssue] {
  if max_bytes < 0L {
    return Err(DeliverySinkInvalidLimit)
  }
  Ok({
    max_bytes,
    hash: @sha.hasher(),
    confirmed_bytes: 0L,
    state: ReadyForChunk,
  })
}

///|
pub fn DeliverySinkProgress::offer(
  self : DeliverySinkProgress,
  bytes : Bytes,
  eof : Bool,
) -> Result[Unit, DeliverySinkProgressIssue] {
  self
  .prepare_next()
  .bind(_ => {
    if bytes.length().to_int64() > self.max_bytes - self.confirmed_bytes {
      return Err(DeliverySinkLimitExceeded)
    }
    self.state = if bytes.is_empty() {
      if eof {
        ReadyForFinish
      } else {
        ReadyForChunk
      }
    } else if eof {
      OfferedFinalChunk(bytes)
    } else {
      OfferedChunk(bytes)
    }
    Ok(())
  })
}

///|
pub fn DeliverySinkProgress::prepare_next(
  self : DeliverySinkProgress,
) -> Result[Unit, DeliverySinkProgressIssue] {
  match self.state {
    ReadyForChunk => Ok(())
    OfferedChunk(_) => Err(DeliverySinkChunkOutstanding)
    OfferedFinalChunk(_) | ReadyForFinish | FailedSink | FinishedSink(_) =>
      Err(DeliverySinkClosed)
  }
}

///|
fn DeliverySinkProgress::outstanding(
  self : DeliverySinkProgress,
) -> Result[(Bytes, DeliverySinkState), DeliverySinkProgressIssue] {
  match self.state {
    OfferedChunk(bytes) => Ok((bytes, ReadyForChunk))
    OfferedFinalChunk(bytes) => Ok((bytes, ReadyForFinish))
    ReadyForChunk | ReadyForFinish => Err(DeliverySinkNoOutstandingChunk)
    FailedSink | FinishedSink(_) => Err(DeliverySinkClosed)
  }
}

///|
pub fn DeliverySinkProgress::confirm_chunk(
  self : DeliverySinkProgress,
) -> Result[Int64, DeliverySinkProgressIssue] {
  self
  .outstanding()
  .bind(pair => {
    let (bytes, next) = pair
    @sha.update(self.hash, bytes) catch {
      @sha.ClosedHasher | @sha.MessageTooLong | @sha.InvalidAsciiRange =>
        return Err(DeliverySinkHashFailure)
    }
    self.confirmed_bytes += bytes.length().to_int64()
    self.state = next
    Ok(self.confirmed_bytes)
  })
}

///|
/// Observe cumulative progress for an independently proven empty output.
/// This acknowledges no bytes and changes no sink hash, EOF or status.
pub fn DeliverySinkProgress::observe_empty_output(
  self : DeliverySinkProgress,
) -> Result[Int64, DeliverySinkProgressIssue] {
  match self.state {
    ReadyForChunk | ReadyForFinish => Ok(self.confirmed_bytes)
    OfferedChunk(_) | OfferedFinalChunk(_) => Err(DeliverySinkChunkOutstanding)
    FailedSink | FinishedSink(_) => Err(DeliverySinkClosed)
  }
}

///|
/// Record the exact prefix confirmed by a failed physical write. The attempt
/// becomes terminal, so the unconfirmed suffix can never be reused as success.
pub fn DeliverySinkProgress::fail_chunk(
  self : DeliverySinkProgress,
  confirmed_prefix_bytes : Int32,
) -> Result[Int64, DeliverySinkProgressIssue] {
  self
  .outstanding()
  .bind(pair => {
    let (bytes, _) = pair
    if confirmed_prefix_bytes < 0 || confirmed_prefix_bytes > bytes.length() {
      return Err(DeliverySinkConfirmationMismatch)
    }
    if confirmed_prefix_bytes > 0 {
      @sha.update(self.hash, bytes[0:confirmed_prefix_bytes].to_owned()) catch {
        @sha.ClosedHasher | @sha.MessageTooLong | @sha.InvalidAsciiRange =>
          return Err(DeliverySinkHashFailure)
      }
      self.confirmed_bytes += confirmed_prefix_bytes.to_int64()
    }
    self.state = FailedSink
    Ok(self.confirmed_bytes)
  })
}

///|
pub fn DeliverySinkProgress::fail(
  self : DeliverySinkProgress,
) -> Result[Int64, DeliverySinkProgressIssue] {
  self
  .observe_empty_output()
  .map(confirmed => {
    self.state = FailedSink
    confirmed
  })
}

///|
/// Preserve only the bytes confirmed by the actual sink. An offered chunk
/// never passed to that sink has zero additional exposure.
pub fn DeliverySinkProgress::observe_failure(
  self : DeliverySinkProgress,
  observation : DeliverySinkFailureObservation,
) -> Result[(Int64, Int32?), DeliverySinkProgressIssue] {
  match observation {
    NoOffer => self.fail().map(confirmed => (confirmed, None))
    OfferNotInvoked => self.fail_chunk(0).map(confirmed => (confirmed, None))
    InvokedOfferFailed(prefix, maximum) => {
      let offered = self.outstanding().map(pair => pair.0.length()).unwrap_or(0)
      if prefix < 0 ||
        prefix > offered ||
        (maximum is Some(tail) && (tail < 0 || tail > offered - prefix)) {
        return Err(DeliverySinkConfirmationMismatch)
      }
      self.fail_chunk(prefix).map(confirmed => (confirmed, maximum))
    }
  }
}

///|
/// Stop after the physical reader has retired. Keep the confirmed prefix
/// and report the one outstanding offer's maximum exposure to the caller.
/// Those outstanding bytes are not a sink confirmation.
pub fn DeliverySinkProgress::stop_unaccepted_offer(
  self : DeliverySinkProgress,
) -> Result[(Int64, Int32?), DeliverySinkProgressIssue] {
  match self.state {
    OfferedChunk(bytes) | OfferedFinalChunk(bytes) =>
      self.fail_chunk(0).map(confirmed => (confirmed, Some(bytes.length())))
    ReadyForChunk | ReadyForFinish | FailedSink | FinishedSink(_) =>
      self.fail().map(confirmed => (confirmed, None))
  }
}

///|
/// Confirm the sink's explicit successful end operation. This call is
/// required even when an empty representation produced no write calls.
pub fn DeliverySinkProgress::confirm_finished(
  self : DeliverySinkProgress,
) -> Result[DeliverySinkSummary, DeliverySinkProgressIssue] {
  let delivered_sha256 = match self.state {
    FinishedSink(digest) => digest
    ReadyForFinish => {
      let digest = @sha.finish_hex(self.hash) catch {
        @sha.ClosedHasher | @sha.MessageTooLong | @sha.InvalidAsciiRange =>
          return Err(DeliverySinkHashFailure)
      }
      let digest = "sha256:" + digest
      self.state = FinishedSink(digest)
      digest
    }
    FailedSink => return Err(DeliverySinkClosed)
    ReadyForChunk | OfferedChunk(_) | OfferedFinalChunk(_) =>
      return Err(DeliverySinkSourceIncomplete)
  }
  Ok({ confirmed_bytes: self.confirmed_bytes, delivered_sha256, })
}

///|
pub fn DeliverySinkProgress::confirmed_bytes(
  self : DeliverySinkProgress,
) -> Int64 {
  self.confirmed_bytes
}
