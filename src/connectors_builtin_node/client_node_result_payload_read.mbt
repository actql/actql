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
priv struct NodeResultPayloadProof {
  reader : NodeResultPayloadReader
  hash : @node_crypto.Sha256Hasher
}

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
extern "js" fn NodeResultPayloadReader::copy_captured(
  self : Self,
  offset : Int64,
  bytes : Bytes,
) -> Unit = "(reader, offset, bytes) => reader.copyCaptured(Number(offset), bytes)"

///|
extern "js" fn NodeResultPayloadReader::deliver(
  self : Self,
  bytes : Bytes,
) -> @js_async.Promise[Unit] = "(reader, bytes) => reader.deliver(bytes)"

///|
priv suberror NodeResultPayloadReadFailure {
  InvalidResultReadOriginal
  InvalidResultReadWindow
  ResultReadChanged
  ResultReadOriginalChanged
  ResultReadHostFailure(@node_journal.HostError)
}

///|
fn[T] node_result_payload_io(
  action : () -> T,
) -> T raise NodeResultPayloadReadFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise ResultReadHostFailure(cause)
  }
}

///|
extern "js" fn await_node_result_payload_port(
  action : () -> @js_async.Promise[Unit],
  accepted : (Unit) -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, accepted, refused) => Promise.resolve().then(action).then(accepted, refused)

///|
async fn wait_node_result_payload_port(
  action : () -> @js_async.Promise[Unit],
) -> Unit {
  let result = @node_journal.await_host(
    (accepted, refused) => {
      await_node_result_payload_port(action, accepted, refused)
    },
    cause => ResultReadHostFailure(cause),
    ResultReadChanged,
  )
  match result {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}

///|
type NodeResultPayloadReadOutcome = Result[String, @node_journal.HostError]

///|
extern "js" fn settle_node_result_payload_read(
  work : @js_async.Promise[NodeResultPayloadReadOutcome],
  finish : (NodeResultPayloadReadOutcome) -> String,
) -> @js_async.Promise[String] = "(work, finish) => work.then(finish)"

///|
extern "js" fn throw_node_result_payload_string_error(
  cause : @node_journal.HostError,
) -> String = "cause => { throw cause; }"

///|
fn node_result_payload_read_issue(issue : Error) -> @node_journal.HostError {
  match issue {
    ResultReadHostFailure(cause) => cause
    InvalidResultReadOriginal =>
      node_publication_coded_error("InvalidLocalFileContentOriginal")
    InvalidResultReadWindow =>
      node_publication_coded_error("InvalidLocalFileReadLimits")
    ResultReadOriginalChanged =>
      node_publication_coded_error("LocalFileOriginalChanged")
    _ => node_publication_coded_error("LocalFileChanged")
  }
}

///|
impl @payload.PayloadReader for NodeResultPayloadProof with fn read_payload(
  self,
  offset,
  window,
) {
  {
    bytes: node_result_payload_io(() => {
      self.reader.read_bytes(offset.value(), window)
    }),
    eof: false,
  }
}

///|
impl @payload.PayloadReader for NodeResultPayloadProof with fn hash_payload(
  self,
  bytes,
) {
  node_result_payload_io(() => self.hash.update(bytes))
}

///|
impl @payload.PayloadReader for NodeResultPayloadProof with fn payload_digest(
  self,
) {
  let digest = node_result_payload_io(() => self.hash.finish())
  match @payload.PayloadDigest::admit("sha256:" + @sha.hex_bytes(digest)) {
    Some(digest) => digest
    None => raise ResultReadOriginalChanged
  }
}

///|
fn node_payload_window(
  reader : NodeResultPayloadReader,
  prior : Int32,
) -> Int32 raise NodeResultPayloadReadFailure {
  let window = node_result_payload_io(() => reader.window())
  if window <= 0 || window > prior {
    raise InvalidResultReadWindow
  } else {
    window
  }
}

///|
fn node_result_payload_outcome(
  outcome : NodeResultPayloadReadOutcome,
) -> String {
  match outcome {
    Ok(actual) => actual
    Err(cause) => throw_node_result_payload_string_error(cause)
  }
}

///|
/// Hash a Local File's admitted contents and optionally copy the original
/// bytes into the caller's allocated buffer in their original order.
#export_name("clientMeasureNodeRootFile")
pub fn client_measure_node_root_file(
  reader : NodeResultPayloadReader,
  size : Int64,
  collect : Bool,
) -> @js_async.Promise[String] {
  let work = @js_async.Promise::from_async(() => {
    Ok(measure_node_root_file(reader, size, collect)) catch {
      issue => Err(node_result_payload_read_issue(issue))
    }
  })
  settle_node_result_payload_read(work, node_result_payload_outcome)
}

///|
async fn measure_node_root_file(
  reader : NodeResultPayloadReader,
  size : Int64,
  collect : Bool,
) -> String {
  guard @payload.PayloadByteCount::admit(size) is Some(bytes) else {
    raise InvalidResultReadOriginal
  }
  let original : NodeResultPayloadProof = {
    reader,
    hash: node_result_payload_io(() => @node_crypto.sha256_hasher()),
  }
  hash_node_result_payload(original, bytes, 65536, collect).wire()
}

///|
async fn hash_node_result_payload(
  original : NodeResultPayloadProof,
  bytes : @payload.PayloadByteCount,
  first_window : Int32,
  collect : Bool,
) -> @payload.PayloadDigest {
  let reader = original.reader
  let proof = @payload.PayloadReadCursor::new(bytes)
  let mut copied = 0L
  while proof.window(first_window) is Some(window) {
    node_result_payload_io(() => reader.check_verification())
    guard proof.verify_next(original, window) is Ok(chunk) else {
      raise ResultReadChanged
    }
    if collect {
      node_result_payload_io(() => reader.copy_captured(copied, chunk.bytes))
      copied += chunk.bytes.length().to_int64()
    }
    wait_node_result_payload_port(() => reader.yield_verification())
  }
  node_result_payload_io(() => reader.finish_verification())
  @payload.PayloadReader::payload_digest(original)
}

///|
/// Verify the complete file before delivery. The Host owns the same FD,
/// physical fences, capacity charging, and close.
#export_name("clientReadNodeResultPayload")
pub fn client_read_node_result_payload(
  reader : NodeResultPayloadReader,
  size : Int64,
  digest : String,
  delivery_window : Int32,
  variable_window : Bool,
) -> @js_async.Promise[String] {
  // JS refusals remain values inside the MoonBit coroutine, including after
  // a read or sink has yielded. Only the outer JS reaction rejects.
  let work = @js_async.Promise::from_async(() => {
    Ok(
      read_node_result_payload(
        reader, size, digest, delivery_window, variable_window,
      ),
    ) catch {
      issue => Err(node_result_payload_read_issue(issue))
    }
  })
  settle_node_result_payload_read(work, node_result_payload_outcome)
}

///|
async fn read_node_result_payload(
  reader : NodeResultPayloadReader,
  size : Int64,
  digest : String,
  delivery_window : Int32,
  variable_window : Bool,
) -> String {
  guard @payload.PayloadByteCount::admit(size) is Some(bytes) &&
    @payload.PayloadDigest::admit(digest) is Some(expected) else {
    raise InvalidResultReadOriginal
  }
  let original : NodeResultPayloadProof = {
    reader,
    hash: node_result_payload_io(() => @node_crypto.sha256_hasher()),
  }
  let first_window = if variable_window {
    node_payload_window(reader, delivery_window)
  } else {
    65536
  }
  node_result_payload_io(() => reader.reserve())
  let actual = hash_node_result_payload(original, bytes, first_window, false)
  node_result_payload_io(() => reader.assert_current())
  match @payload.verify_payload_digest(actual, expected) {
    Ok(_) => ()
    Err(_) => raise ResultReadOriginalChanged
  }
  if delivery_window != 0 {
    node_result_payload_io(() => reader.reserve())
    let delivery = @payload.PayloadReadCursor::new(bytes)
    let mut previous = if variable_window {
      first_window
    } else {
      delivery_window
    }
    while delivery.window(previous) is Some(_) {
      node_result_payload_io(() => reader.assert_current())
      if variable_window {
        previous = node_payload_window(reader, previous)
      }
      guard delivery.window(previous) is Some(window) &&
        delivery.next(original, window) is Ok(chunk) else {
        raise ResultReadChanged
      }
      node_result_payload_io(() => reader.assert_current())
      wait_node_result_payload_port(() => reader.deliver(chunk.bytes))
      node_result_payload_io(() => reader.assert_current())
    }
  }
  actual.wire()
}
