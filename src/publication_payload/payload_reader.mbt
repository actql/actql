///|
pub(all) struct PayloadReadChunk {
  bytes : Bytes
  eof : Bool
}

///|
pub(all) enum PayloadReadIssue {
  InvalidPayloadChunk
  PayloadDigestMismatch
}

///|
/// A borrowed, admitted reader. Admission, current fences, and closing the
/// physical file belong to the Host. Hashing can use the Host's streaming SHA.
pub(open) trait PayloadReader {
  fn read_payload(Self, PayloadByteCount, Int32) -> PayloadReadChunk raise
  fn hash_payload(Self, Bytes) -> Unit raise
  fn payload_digest(Self) -> PayloadDigest raise
}

///|
pub struct PayloadReadCursor {
  size : PayloadByteCount
  mut offset : Int64
}

///|
pub fn PayloadReadCursor::new(size : PayloadByteCount) -> PayloadReadCursor {
  { size, offset: 0L, }
}

///|
/// Read-at transports stop at the admitted size. A sequential transport can
/// still issue its existing EOF probe through next.
pub fn PayloadReadCursor::window(self : Self, limit : Int32) -> Int32? {
  let remaining = self.size.value() - self.offset
  if remaining == 0L {
    None
  } else {
    Some(if remaining < limit.to_int64() { remaining.to_int() } else { limit })
  }
}

///|
pub fn[R : PayloadReader] PayloadReadCursor::next(
  self : Self,
  reader : R,
  window : Int32,
) -> Result[PayloadReadChunk, PayloadReadIssue] raise {
  let chunk = reader.read_payload(PayloadByteCount(self.offset), window)
  let length = chunk.bytes.length()
  if chunk.eof {
    if length != 0 {
      return Err(InvalidPayloadChunk)
    }
  } else if length == 0 ||
    length > window ||
    length.to_int64() > self.size.value() - self.offset {
    return Err(InvalidPayloadChunk)
  }
  self.offset += length.to_int64()
  Ok(chunk)
}

///|
pub fn[R : PayloadReader] PayloadReadCursor::verify_next(
  self : Self,
  reader : R,
  window : Int32,
) -> Result[PayloadReadChunk, PayloadReadIssue] raise {
  let chunk = self.next(reader, window)
  if chunk is Ok(value) {
    reader.hash_payload(value.bytes)
  }
  chunk
}

///|
pub fn verify_payload_digest(
  actual : PayloadDigest,
  expected : PayloadDigest,
) -> Result[Unit, PayloadReadIssue] {
  if actual.wire() == expected.wire() {
    Ok(())
  } else {
    Err(PayloadDigestMismatch)
  }
}
