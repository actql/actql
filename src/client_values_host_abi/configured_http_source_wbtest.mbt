///|
extern "js" fn fragmented_source_body(
  overflow : Bool,
  disconnect : Bool,
  disconnect_at_limit : Bool,
  on_read : () -> Unit,
  on_release : () -> Unit,
) -> @js_http.JsPrepareOriginalHttp =
  #| (overflow, disconnect, disconnectAtLimit, onRead, onRelease) => async () => {
  #|   const chunks = disconnectAtLimit ? [[1, 2], [3, 4]] : [[1, 2], [3, 4, 5, 6], [7, 8, 9]];
  #|   if (overflow && !disconnectAtLimit) chunks.push([10]);
  #|   let next = 0;
  #|   let released = false;
  #|   return {
  #|     async invoke() {
  #|       return {status: 200, body: {getReader: () => ({
  #|         async read() {
  #|           onRead();
  #|           if (disconnect && next === 1) throw Error('original stream disconnected');
  #|           if (disconnectAtLimit && next === chunks.length) throw Error('stream ended at the limit');
  #|           if (next === chunks.length) return {done: true};
  #|           return {done: false, value: Uint8Array.from(chunks[next++])};
  #|         },
  #|         releaseLock() { released = true; onRelease(); },
  #|       })}};
  #|     },
  #|     async cleanup() { return released; },
  #|   };
  #| }

///|
async test "configured Source HTTP accepts short fragments at its exact body bound" {
  let body_limit = 9
  let request : @connector_io.Request = {
    operation: "read",
    path: "/resource",
    verb: Get,
    headers: [],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes: body_limit,
  }
  for
    (overflow, disconnect, disconnect_at_limit) in [
      (false, false, false),
      (true, false, false),
      (false, true, false),
      (true, false, true),
    ] {
    let reads = Ref(0)
    let releases = Ref(0)
    let limit = if disconnect_at_limit { 3 } else { body_limit }
    let observed = @js_http.observe_guarded_js_original_http(
      { ..request, max_response_bytes: limit, },
      "original-use",
      limit,
      configured_http_source_body_reads(limit),
      fragmented_source_body(
        overflow,
        disconnect,
        disconnect_at_limit,
        () => reads.val += 1,
        () => releases.val += 1,
      ),
      () => true,
      capture_interrupted=disconnect_at_limit,
    )
    assert_true(observed.entered)
    assert_eq(reads.val, if disconnect || disconnect_at_limit { 2 } else { 4 })
    assert_eq(releases.val, 1)
    assert_true(observed.observation.stopped)
    if disconnect {
      assert_eq(observed.observation.received_body_bytes, 2L)
      assert_true(
        observed.observation.result
        is Err(OriginalHttpBody(BodyTransport(JsHttpBodyTransport(_)))),
      )
      assert_true(observed.interrupted_response is None)
    } else if overflow {
      assert_eq(
        observed.observation.received_body_bytes,
        if disconnect_at_limit {
          4L
        } else {
          10L
        },
      )
      assert_true(
        observed.observation.result is Err(OriginalHttpBody(BodyByteLimit)),
      )
      assert_true(observed.interrupted_response is None)
    } else {
      assert_eq(observed.observation.received_body_bytes, 9L)
      let receipt = observed.observation.result.unwrap()
      assert_eq(receipt.use_cid, "original-use")
      assert_eq(receipt.response.body, b"\x01\x02\x03\x04\x05\x06\x07\x08\x09")
    }
  }
}

///|
extern "js" fn configured_source_rejecting_body(
  code : String,
  released : () -> Unit,
) -> @js_http.JsPrepareOriginalHttp =
  #| (code, released) => async () => ({
  #|   async invoke() {
  #|     return {status: 200, body: {getReader: () => ({
  #|       async read() { throw Object.assign(new Error(code), {code}); },
  #|       releaseLock() { released(); },
  #|     })}};
  #|   },
  #|   async cleanup() { return true; },
  #| })

///|
async test "configured Source preserves its original transport size refusal under Promise rejection" {
  let request : @connector_io.Request = {
    operation: "read",
    path: "/resource",
    verb: Get,
    headers: [],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes: 4096,
  }
  for
    (code, limited) in [
      ("UND_ERR_RES_EXCEEDED_MAX_SIZE", true),
      ("UND_ERR_RES_CONTENT_LENGTH_MISMATCH", false),
    ] {
    let releases = Ref(0)
    let observed = @js_http.observe_guarded_js_original_http(
      request,
      "original-use",
      4096,
      2,
      configured_source_rejecting_body(code, () => releases.val += 1),
      () => true,
      recognize_response_limit=true,
    )
    if limited {
      assert_true(
        observed.observation.result is Err(OriginalHttpBody(BodyByteLimit)),
      )
    } else {
      assert_true(
        observed.observation.result is Err(OriginalHttpBody(BodyTransport(_))),
      )
    }
    assert_true(observed.observation.stopped)
    assert_true(observed.interrupted_response is None)
    assert_eq(releases.val, 1)
  }
}

///|
extern "js" fn refused_source_credential(
  close : () -> Bool,
) -> JsInstalledSourceCredentialResolution =
  #| close => ({kind:'refused', close: async () => close()})

///|
async test "a refused Source resolver stays owned until its original close confirms" {
  let calls = Ref(0)
  let pending = Ref(
    Some(
      refused_source_credential(() => {
        calls.val += 1
        calls.val == 2
      }),
    ),
  )
  assert_false(return_failed_source_credential(pending))
  assert_true(pending.val is Some(_))
  assert_true(return_failed_source_credential(pending))
  assert_true(pending.val is None)
  assert_true(return_failed_source_credential(pending))
  assert_eq(calls.val, 2)
}
