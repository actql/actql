///|
extern "js" fn original_http_fixture(
  mode : String,
  on_send : () -> Unit,
) -> JsPrepareOriginalHttp =
  #|(mode, onSend) => async (method, path, names, values, body) => {
  #|  if (method !== 'POST' || path !== '/model' || names.join() !== 'content-type' ||
  #|      values.join() !== 'application/json' || body !== '{}') throw Error('another request');
  #|  let calls = 0, reads = 0, stops = 0, released = false;
  #|  return {
  #|    async invoke() {
  #|      onSend();
  #|      if (++calls !== 1) throw Error('second send');
  #|      if (mode === 'lost' || mode === 'lost-pending') throw Error('reply lost');
  #|      const headers = new Map([['retry-after', '1'], ['other', 'no']]);
  #|      if (mode === 'combined') {
  #|        headers.combined = true;
  #|        headers.set('retry-after', '1, 4');
  #|      } else headers.raw = name => name === 'retry-after' ? ['1', '4'] : [];
  #|      return {status: 429, headers,
  #|        body: {getReader: () => ({async read() {
  #|          if (++reads > 2) return {done: true};
  #|          return {done: false, value: new Uint8Array(reads === 1 ? [255, 128] : [0, 10])};
  #|        }, releaseLock() { released = true; }})}};
  #|    },
  #|    async cleanup() {
  #|      if (!mode.startsWith('lost') && mode !== 'refused' && !released) throw Error('reader not returned');
  #|      return ++stops > 1 || !mode.endsWith('pending');
  #|    },
  #|  };
  #|}

///|
async test "original Node response preserves the use and confirms the same transport stopped" {
  for mode in ["received", "oversized", "lost", "pending", "lost-pending"] {
    let request : @http.Request = {
      operation: "model",
      verb: Post,
      path: "/model",
      headers: [("content-type", "application/json")],
      response_headers: ["retry-after"],
      body: b"{}",
      max_request_bytes: 2,
      max_response_bytes: if mode == "oversized" {
        3
      } else {
        4
      },
    }
    let use_cid = "sha256:" + "a".repeat(64)
    let mut sends = 0
    let observed = observe_js_original_http(
      request,
      use_cid,
      2,
      3,
      original_http_fixture(mode, () => sends += 1),
    )
    assert_eq(
      observed.received_body_bytes,
      if mode.has_prefix("lost") {
        0L
      } else {
        4L
      },
    )
    assert_eq(observed.stopped, !mode.has_suffix("pending"))
    assert_eq(sends, 1)
    match mode {
      "received" | "pending" => {
        let receipt = observed.result.unwrap()
        assert_eq(receipt.use_cid, use_cid)
        assert_eq(receipt.response.status, 429)
        assert_eq(receipt.response.body, b"\xff\x80\x00\n")
        assert_eq(receipt.response.headers, [("retry-after", "1")])
      }
      "oversized" =>
        assert_true(
          observed.result is Err(OriginalHttpBody(@http.BodyByteLimit)),
        )
      _ => assert_true(observed.result is Err(OriginalHttpTransport(_)))
    }
    if mode.has_suffix("pending") {
      assert_true(observed.cleanup_pending.unwrap().stop())
      assert_eq(sends, 1)
    } else {
      assert_true(observed.cleanup_pending is None)
    }
  }
}

///|
async test "guarded Node HTTP reports zero entries on refusal and keeps the original header counts" {
  let request : @http.Request = {
    operation: "model",
    verb: Post,
    path: "/model",
    headers: [("content-type", "application/json")],
    response_headers: ["retry-after"],
    body: b"{}",
    max_request_bytes: 2,
    max_response_bytes: 4,
  }
  let names = @http.credential_response_header_names(["retry-after"]).unwrap()
  let use_cid = "sha256:" + "a".repeat(64)
  let sends = Ref(0)
  let refused = observe_guarded_js_original_http(
    request,
    use_cid,
    2,
    3,
    original_http_fixture("refused", () => sends.val += 1),
    () => false,
    counted_headers=Some(names),
  )
  assert_false(refused.entered)
  assert_true(refused.observation.stopped)
  assert_eq(sends.val, 0)
  let entered = observe_guarded_js_original_http(
    request,
    use_cid,
    2,
    3,
    original_http_fixture("received", () => sends.val += 1),
    () => true,
    counted_headers=Some(names),
  )
  assert_true(entered.entered)
  assert_eq(sends.val, 1)
  assert_eq(entered.observation.result.unwrap().use_cid, use_cid)
  let header = entered.response_headers[0]
  assert_eq(header.name, "retry-after")
  assert_eq(header.value, "1")
  assert_eq(header.occurrences, 2)
  let folded = observe_guarded_js_original_http(
    request,
    use_cid,
    2,
    3,
    original_http_fixture("combined", () => sends.val += 1),
    () => true,
    counted_headers=Some(names),
  )
  assert_true(folded.observation.result is Err(OriginalHttpTransport(_)))
  assert_true(folded.observation.stopped)
  assert_true(folded.observation.cleanup_pending is None)
  assert_true(folded.response_headers.is_empty())
  assert_eq(sends.val, 2)
}

///|
test "Workerd refuses unsupported physical obligations before transport" {
  assert_true(workerd_http_admission(false, false, false) is Ok(_))
  for
    (ca, address, connect) in [
      (true, false, false),
      (false, true, false),
      (false, false, true),
    ] {
    assert_true(
      workerd_http_admission(ca, address, connect)
      is Err(InvalidOriginalHttpRequest),
    )
  }
}
