///|
/// An exact wire pass over the same sealed Capture, with a bounded output
/// window. Consumers may make their writes visible only after verified EOF.
struct PublicationContractWireReplay {
  writer : @encode.Writer
  emit : @json.CanonicalEmit
  digest : String
  usage : (Int32, Int32, Int32)
  mut emitted : Int32
  mut done : Bool
  mut closed : Bool
}

///|
pub fn start_publication_contract_wire_replay(
  contract : PublicationContract,
) -> PublicationContractWireReplay? {
  guard contract.replay_wire_digest is Some(digest) &&
    contract.wire_usage is Some((bytes, nodes, depth)) else {
    return None
  }
  try {
    let writer = @encode.buffered_hashing_writer(bytes, nodes, depth, 65536)
    Some({
      writer,
      emit: @json.start_emit(contract.value, writer),
      digest,
      usage: (bytes, nodes, depth),
      emitted: 0,
      done: false,
      closed: false,
    })
  } catch {
    _ => None
  }
}

///|
pub fn PublicationContractWireReplay::next(
  self : PublicationContractWireReplay,
) -> Result[String?, PublicationContractIssue] {
  if self.closed {
    return Err(Encoding)
  }
  try {
    if self.done {
      let (digest, bytes, nodes, depth) = @encode.finish_hash_metrics(
        self.writer,
      )
      self.closed = true
      if digest != self.digest || (bytes, nodes, depth) != self.usage {
        return Err(IdentityMismatch)
      }
      return Ok(None)
    }
    while true {
      self.done = @json.advance_emit(self.emit)
      let (bytes, _, _) = @encode.writer_progress(self.writer)
      if self.done || bytes - self.emitted >= 32768 {
        self.emitted = bytes
        return Ok(Some(@encode.drain_hash_output(self.writer)))
      }
    } nobreak {
      Err(Encoding)
    }
  } catch {
    _ => {
      self.cancel()
      Err(Encoding)
    }
  }
}

///|
pub fn PublicationContractWireReplay::cancel(
  self : PublicationContractWireReplay,
) -> Unit {
  if !self.closed {
    self.closed = true
    @json.cancel_emit(self.emit)
    @encode.cancel_writer(self.writer)
  }
}
