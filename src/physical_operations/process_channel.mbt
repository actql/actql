///|
/// Each side of a channel advances its own request and service call counters.
/// A failed frame preparation leaves the next number available.
struct ProcessRequestSequence {
  limit : Double
  mut issued : Double
}

///|
pub fn ProcessRequestSequence::new(limit : Double) -> ProcessRequestSequence {
  { limit, issued: 0.0, }
}

///|
pub fn ProcessRequestSequence::current(self : ProcessRequestSequence) -> Double {
  self.issued
}

///|
pub fn ProcessRequestSequence::next(self : ProcessRequestSequence) -> Double {
  let next = self.issued + 1.0
  if next > self.issued && next <= self.limit {
    next
  } else {
    0.0
  }
}

///|
pub fn ProcessRequestSequence::record(
  self : ProcessRequestSequence,
  number : Double,
) -> Bool {
  if number == 0.0 || number != self.next() {
    return false
  }
  self.issued = number
  true
}

///|
pub(all) enum ProcessFrameRead[Failure] {
  ProcessFrame(Bytes)
  ProcessEnd
  ProcessFrameTooLarge
  ProcessReadFailed(Failure)
}

///|
/// Read through the delimiter or EOF, retaining at most the admitted payload
/// length. The backend supplies original bytes and EOF from its channel.
pub fn[Failure] read_delimited_process_frame(
  next : () -> Result[Byte?, Failure],
  limit : Int32,
  delimiter : Byte,
) -> ProcessFrameRead[Failure] {
  let bytes : Array[Byte] = []
  for ;; {
    match next() {
      Err(error) => break ProcessReadFailed(error)
      Ok(None) =>
        break if bytes.is_empty() {
          ProcessEnd
        } else {
          ProcessFrame(Bytes::from_array(bytes))
        }
      Ok(Some(byte)) if byte == delimiter =>
        break ProcessFrame(Bytes::from_array(bytes))
      Ok(Some(_)) if bytes.length() >= limit => break ProcessFrameTooLarge
      Ok(Some(byte)) => bytes.push(byte)
    }
  }
}

///|
/// Cursor for a stream of four-byte length prefixes followed by payloads.
/// The backend owns the original buffers and supplies the observed lengths.
struct ProcessLengthFrames {
  limit : Int32
  mut header_bytes : Int32
  mut body_bytes : Int32
  mut body_length : Int32
  mut feeding : Bool
  mut closed : Bool
}

///|
pub fn ProcessLengthFrames::new(limit : Int32) -> ProcessLengthFrames {
  {
    limit,
    header_bytes: 0,
    body_bytes: 0,
    body_length: 0,
    feeding: false,
    closed: false,
  }
}

///|
pub fn ProcessLengthFrames::begin_feed(self : ProcessLengthFrames) -> Bool {
  if self.closed || self.feeding {
    return false
  }
  self.feeding = true
  true
}

///|
pub fn ProcessLengthFrames::finish_feed(
  self : ProcessLengthFrames,
  failed : Bool,
) -> Unit {
  self.feeding = false
  self.closed = self.closed || failed
}

///|
pub(all) enum ProcessLengthFrameIssue {
  ChannelReaderClosed
  ChannelFrameTooLarge
  ChannelFrameTruncated
}

///|
pub fn ProcessLengthFrames::end(
  self : ProcessLengthFrames,
) -> Result[Unit, ProcessLengthFrameIssue] {
  if self.closed {
    return Err(ChannelReaderClosed)
  }
  self.closed = true
  if self.header_bytes != 0 {
    Err(ChannelFrameTruncated)
  } else {
    Ok(())
  }
}

///|
pub fn ProcessLengthFrames::feed(
  self : ProcessLengthFrames,
  length : Int32,
  copy : (Bool, Int32, Int32, Int32) -> Unit,
  announced : () -> UInt32,
  admit : (Int32) -> Unit,
  allocate : (Int32) -> Unit,
  received : () -> Unit,
  decode : () -> Unit,
  deliver : () -> Unit,
) -> Result[Unit, ProcessLengthFrameIssue] {
  for offset = 0; offset < length; {
    let mut offset = offset
    if self.body_length == 0 {
      let count = (4 - self.header_bytes).min(length - offset)
      copy(true, self.header_bytes, offset, count)
      self.header_bytes += count
      offset += count
      if self.header_bytes < 4 {
        continue offset
      }
      let observed = announced()
      if observed == 0U || observed > self.limit.reinterpret_as_uint() {
        return Err(ChannelFrameTooLarge)
      }
      let length = observed.reinterpret_as_int()
      admit(length)
      if self.closed {
        return Err(ChannelReaderClosed)
      }
      allocate(length)
      self.body_length = length
    }
    let count = (self.body_length - self.body_bytes).min(length - offset)
    copy(false, self.body_bytes, offset, count)
    self.body_bytes += count
    offset += count
    if self.body_bytes == self.body_length {
      received()
      if self.closed {
        return Err(ChannelReaderClosed)
      }
      decode()
      self.header_bytes = 0
      self.body_bytes = 0
      self.body_length = 0
      deliver()
    }
    continue offset
  }
  Ok(())
}
