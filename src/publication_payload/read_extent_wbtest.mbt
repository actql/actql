///|
priv struct ExtentReader {
  mut reply : PayloadReadChunk
  calls : Array[(Int64, Int32)]
  hashed : Array[Bytes]
}

///|
impl PayloadReader for ExtentReader with fn read_payload(self, offset, window) {
  self.calls.push((offset.value(), window))
  self.reply
}

///|
impl PayloadReader for ExtentReader with fn hash_payload(self, bytes) {
  self.hashed.push(bytes)
}

///|
impl PayloadReader for ExtentReader with fn payload_digest(_self) {
  fail("reading a piece must not finalize the digest")
}

///|
test "an invalid physical reply never reaches the hash or advances the original read" {
  let cursor = PayloadReadCursor::new(PayloadByteCount::admit(4L).unwrap())
  let reader : ExtentReader = {
    reply: { bytes: b"ab", eof: false, },
    calls: [],
    hashed: [],
  }
  assert_eq(cursor.window(65536), Some(4))
  assert_eq(cursor.verify_next(reader, 4).unwrap().bytes, b"ab")
  for
    (bytes, eof, window) in [
      (b"cd", false, 1),
      (b"cde", false, 8),
      (b"", false, 2),
      (b"c", true, 2),
    ] {
    reader.reply = { bytes, eof, }
    assert_true(cursor.verify_next(reader, window) is Err(InvalidPayloadChunk))
    assert_eq(cursor.window(65536), Some(2))
    assert_eq(reader.hashed, [b"ab"])
  }
  reader.reply = { bytes: b"cd", eof: false, }
  assert_eq(cursor.verify_next(reader, 2).unwrap().bytes, b"cd")
  assert_eq(reader.calls, [(0L, 4), (2L, 1), (2L, 8), (2L, 2), (2L, 2), (2L, 2)])
  assert_eq(reader.hashed, [b"ab", b"cd"])
  assert_eq(cursor.window(65536), None)
}
