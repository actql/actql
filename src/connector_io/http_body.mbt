///|
pub(all) enum HttpBodyReadIssue[Cause] {
  InvalidBodyReadBounds
  BodyByteLimit
  BodyReadLimit
  InvalidBodyRead
  BodyTransport(Cause)
}

///|
/// Counts only the decoded body octets actually delivered by this original
/// reader, including the byte that proves an overflow. It says nothing about
/// outbound bytes or the state of the remote operation.
pub(all) struct HttpBodyObservation[Cause] {
  received_body_bytes : Int64
  interrupted_body : Bytes?
  result : Result[Bytes, HttpBodyReadIssue[Cause]]
}

///|
/// One pull from an already opened physical response. None denotes actual end
/// of that reader. Cancellation, cleanup and authority remain with its owner.
pub type HttpBodyRead[Cause] = async (Int32) -> Result[Bytes?, Cause] noraise

///|
/// Capture an admitted finite HTTP body using the same bounded read law as the
/// credential transports. The caller funds the retained buffer, one physical
/// chunk and the final copy before entering this operation.
/// A fixed-chunk transport already owns each chunk's extent. Count that whole
/// chunk, including any bytes beyond the body limit, before refusing it.
pub async fn[Cause] observe_http_body(
  read : HttpBodyRead[Cause],
  max_body_bytes : Int32,
  quantum : Int32,
  max_reads : Int32,
  fixed_chunks~ : Bool = false,
  capture_interrupted~ : Bool = false,
) -> HttpBodyObservation[Cause] noraise {
  if max_body_bytes < 0 || quantum < 1 || max_reads < 1 {
    return {
      received_body_bytes: 0L,
      interrupted_body: None,
      result: Err(InvalidBodyReadBounds),
    }
  }
  let body = @buffer.Buffer(capacity=max_body_bytes)
  let limit = max_body_bytes.to_int64()
  let mut received = 0L
  for _ in 0..<max_reads {
    let next = if fixed_chunks {
      quantum
    } else {
      http_response_next_read_size(received, limit, quantum)
    }
    match read(next) {
      Ok(None) =>
        return {
          received_body_bytes: received,
          interrupted_body: None,
          result: Ok(body.to_bytes()),
        }
      Ok(Some(chunk)) => {
        received += chunk.length().to_int64()
        if chunk.is_empty() || chunk.length() > next {
          return {
            received_body_bytes: received,
            interrupted_body: None,
            result: Err(InvalidBodyRead),
          }
        }
        if !http_response_fits_limit(received, limit) {
          return {
            received_body_bytes: received,
            interrupted_body: None,
            result: Err(BodyByteLimit),
          }
        }
        body.write_bytesview(chunk[:])
      }
      Err(cause) =>
        return {
          received_body_bytes: received,
          interrupted_body: if capture_interrupted && received > 0L {
            Some(body.to_bytes())
          } else {
            None
          },
          result: Err(BodyTransport(cause)),
        }
    }
  }
  {
    received_body_bytes: received,
    interrupted_body: None,
    result: Err(BodyReadLimit),
  }
}
