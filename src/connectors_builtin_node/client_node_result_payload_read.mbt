///|
#external
pub type NodeResultPayloadReader

///|
extern "js" fn NodeResultPayloadReader::read_bytes(
  self : Self,
  offset : Int64,
  window : Int32,
) -> Bytes = "(reader, offset, window) => reader.read(Number(offset), window)"

///|
extern "js" fn NodeResultPayloadReader::hash_bytes(
  self : Self,
  bytes : Bytes,
) -> Unit = "(reader, bytes) => reader.hash(bytes)"

///|
extern "js" fn NodeResultPayloadReader::finish_hash(self : Self) -> String = "reader => reader.digest()"

///|
extern "js" fn NodeResultPayloadReader::reserve(self : Self) -> Unit = "reader => reader.reserve()"

///|
extern "js" fn NodeResultPayloadReader::check_verification(self : Self) -> Unit = "reader => reader.check()"

///|
extern "js" fn NodeResultPayloadReader::finish_verification(
  self : Self,
) -> Unit = "reader => reader.finishVerification()"

///|
extern "js" fn NodeResultPayloadReader::assert_current(self : Self) -> Unit = "reader => reader.assertCurrent()"

///|
extern "js" fn NodeResultPayloadReader::window(self : Self) -> Int32 = "reader => reader.window()"

///|
extern "js" fn NodeResultPayloadReader::yield_verification(
  self : Self,
) -> @js_async.Promise[Unit] = "reader => reader.yieldVerification()"

///|
extern "js" fn NodeResultPayloadReader::deliver(
  self : Self,
  bytes : Bytes,
) -> @js_async.Promise[Unit] = "(reader, bytes) => reader.deliver(bytes)"

///|
extern "js" fn throw_node_result_payload_read(code : String) -> Unit = "code => { throw Object.assign(new Error(code), {code}); }"

///|
priv enum NodePayloadReadRefusal {
  InvalidResultReadOriginal
  InvalidResultReadWindow
  ResultReadChanged
  ResultReadOriginalChanged
}

///|
fn[T] refuse_node_result_payload_read(issue : NodePayloadReadRefusal) -> T {
  throw_node_result_payload_read(
    match issue {
      InvalidResultReadOriginal => "InvalidLocalFileContentOriginal"
      InvalidResultReadWindow => "InvalidLocalFileReadLimits"
      ResultReadChanged => "LocalFileChanged"
      ResultReadOriginalChanged => "LocalFileOriginalChanged"
    },
  )
  abort("Node payload read refusal did not throw")
}

///|
impl @payload.PayloadReader for NodeResultPayloadReader with fn read_payload(
  self,
  offset,
  window,
) {
  { bytes: self.read_bytes(offset.value(), window), eof: false, }
}

///|
impl @payload.PayloadReader for NodeResultPayloadReader with fn hash_payload(
  self,
  bytes,
) {
  self.hash_bytes(bytes)
}

///|
impl @payload.PayloadReader for NodeResultPayloadReader with fn payload_digest(
  self,
) {
  match @payload.PayloadDigest::admit(self.finish_hash()) {
    Some(digest) => digest
    None => refuse_node_result_payload_read(ResultReadOriginalChanged)
  }
}

///|
fn node_payload_window(
  reader : NodeResultPayloadReader,
  prior : Int32,
) -> Int32 {
  let window = reader.window()
  if window <= 0 || window > prior {
    refuse_node_result_payload_read(InvalidResultReadWindow)
  } else {
    window
  }
}

///|
/// Verify the complete file before delivery. The Host owns the same FD,
/// physical fences, hashing engine, capacity charging, and close.
#export_name("clientReadNodeResultPayload")
pub fn client_read_node_result_payload(
  reader : NodeResultPayloadReader,
  size : Int64,
  digest : String,
  delivery_window : Int32,
  variable_window : Bool,
) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    guard @payload.PayloadByteCount::admit(size) is Some(bytes) &&
      @payload.PayloadDigest::admit(digest) is Some(expected) else {
      return refuse_node_result_payload_read(InvalidResultReadOriginal)
    }
    let first_window = if variable_window {
      node_payload_window(reader, delivery_window)
    } else {
      65536
    }
    reader.reserve()
    let proof = @payload.PayloadReadCursor::new(bytes)
    while proof.window(first_window) is Some(window) {
      reader.check_verification()
      guard proof.verify_next(reader, window) is Ok(_) else {
        return refuse_node_result_payload_read(ResultReadChanged)
      }
      reader.yield_verification().wait()
    }
    reader.finish_verification()
    let actual = @payload.PayloadReader::payload_digest(reader)
    reader.assert_current()
    match @payload.verify_payload_digest(actual, expected) {
      Ok(_) => ()
      Err(_) =>
        return refuse_node_result_payload_read(ResultReadOriginalChanged)
    }
    if delivery_window != 0 {
      reader.reserve()
      let delivery = @payload.PayloadReadCursor::new(bytes)
      let mut previous = if variable_window {
        first_window
      } else {
        delivery_window
      }
      while delivery.window(previous) is Some(_) {
        reader.assert_current()
        if variable_window {
          previous = node_payload_window(reader, previous)
        }
        guard delivery.window(previous) is Some(window) &&
          delivery.next(reader, window) is Ok(chunk) else {
          return refuse_node_result_payload_read(ResultReadChanged)
        }
        reader.assert_current()
        reader.deliver(chunk.bytes).wait()
        reader.assert_current()
      }
    }
    actual.wire()
  })
}
