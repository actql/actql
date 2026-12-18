///|
async test "bounded HTTP body observes exact bytes and end of the original reader" {
  let requested : Array[Int32] = []
  let observations = [Some(b"ab"), Some(b"c"), None]
  let read : HttpBodyRead[Unit] = bound => {
    requested.push(bound)
    Ok(observations[requested.length() - 1])
  }
  let response = observe_http_body(read, 3, 2, 3)
  assert_eq(requested, [2, 2, 1])
  assert_eq(response.received_body_bytes, 3L)
  assert_true(response.result is Ok(b"abc"))
}

///|
async test "bounded HTTP body counts overflow and distinguishes a lost reply from clean end" {
  for failed in [true, false] {
    let requested : Array[Int32] = []
    let read : HttpBodyRead[String] = bound => {
      requested.push(bound)
      if requested.length() == 1 {
        Ok(Some(b"ab"))
      } else if failed {
        Err("stream ended without a reply")
      } else {
        Ok(Some(b"cd"))
      }
    }
    let response = observe_http_body(read, 3, 2, 3)
    assert_eq(requested, [2, 2])
    if failed {
      assert_eq(response.received_body_bytes, 2L)
      assert_true(
        response.result is Err(BodyTransport("stream ended without a reply")),
      )
    } else {
      assert_eq(response.received_body_bytes, 4L)
      assert_true(response.result is Err(BodyByteLimit))
    }
  }
}

///|
async test "HTTP body rejects zero progress and keeps the funded read limit" {
  let read : HttpBodyRead[Unit] = _ => Ok(Some(b""))
  assert_true(observe_http_body(read, 10, 2, 10).result is Err(InvalidBodyRead))
  let read : HttpBodyRead[Unit] = _ => Ok(Some(b"c"))
  let response = observe_http_body(read, 10, 2, 2)
  assert_eq(response.received_body_bytes, 2L)
  assert_true(response.result is Err(BodyReadLimit))
}
