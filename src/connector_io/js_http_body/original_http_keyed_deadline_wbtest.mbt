///|
extern "js" fn original_keyed_failure_fixture(
  boundary : String,
  reason : String,
  entered : () -> Unit,
  released : () -> Unit,
  stopped : () -> Unit,
) -> JsPrepareOriginalHttp =
  #| (boundary, code, entered, released, stopped) => async () => {
  #|   const original = Object.assign(new Error(code), {code});
  #|   if (boundary === 'prepare') throw original;
  #|   return {
  #|     async invoke() {
  #|       entered();
  #|       if (boundary === 'invoke') throw original;
  #|       return {status: 200, body: {getReader() {
  #|         let reads = 0;
  #|         return {
  #|           async read() {
  #|             if (reads++ === 0) return {done: false, value: Uint8Array.of(1, 2, 3)};
  #|             if (boundary === 'read') throw original;
  #|             return {done: true};
  #|           },
  #|           releaseLock() { released(); },
  #|         };
  #|       }}};
  #|     },
  #|     async cleanup() {
  #|       stopped();
  #|       if (boundary === 'cleanup') throw original;
  #|       return true;
  #|     },
  #|   };
  #| }

///|
async test "original keyed deadlines survive the JS promise boundary only for the physical attempt" {
  let request : @http.Request = {
    operation: "read",
    path: "/original",
    verb: Get,
    headers: [],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes: 16,
  }
  for
    (boundary, reason, recognizes, current) in [
      ("invoke", "OriginalKeyedSourceDeadline", true, true),
      ("read", "OriginalKeyedSourceDeadline", true, true),
      ("read", "UndiciOriginalCallTimeout", true, true),
      ("read", "UND_ERR_SOCKET", true, true),
      ("read", "OriginalKeyedSourceDeadline", false, true),
      ("prepare", "OriginalKeyedSourceDeadline", true, true),
      ("invoke", "OriginalKeyedSourceDeadline", true, false),
      ("cleanup", "OriginalKeyedSourceDeadline", true, true),
    ] {
    let enters = Ref(0)
    let releases = Ref(0)
    let stops = Ref(0)
    let prepare = original_keyed_failure_fixture(
      boundary,
      reason,
      () => enters.val += 1,
      () => releases.val += 1,
      () => stops.val += 1,
    )
    let observed = observe_guarded_js_original_http(
      request,
      "original-use",
      16,
      16,
      prepare,
      () => current,
      recognize_keyed_deadline=recognizes,
    )
    let entered = boundary != "prepare" && current
    assert_eq(observed.entered, entered)
    assert_eq(enters.val, if entered { 1 } else { 0 })
    assert_eq(stops.val, if boundary == "prepare" { 0 } else { 1 })
    assert_eq(
      releases.val,
      if entered && (boundary == "read" || boundary == "cleanup") {
        1
      } else {
        0
      },
    )
    let response = observed.observation
    assert_eq(response.stopped, boundary != "cleanup")
    assert_eq(response.cleanup_pending is Some(_), boundary == "cleanup")
    match (boundary, reason, recognizes, current) {
      ("invoke", _, _, false) =>
        assert_true(response.result is Err(InvalidOriginalHttpRequest))
      ("prepare", _, _, _) =>
        assert_true(response.result is Err(OriginalHttpTransport(_)))
      ("cleanup", _, _, _) =>
        assert_eq(response.result.unwrap().response.body, b"\x01\x02\x03")
      (_, "OriginalKeyedSourceDeadline", true, true) => {
        assert_true(response.result is Err(OriginalHttpKeyedDeadline))
        assert_eq(
          response.received_body_bytes,
          if boundary == "read" {
            3L
          } else {
            0L
          },
        )
      }
      _ =>
        assert_true(
          response.result
          is Err(OriginalHttpBody(BodyTransport(JsHttpBodyTransport(_)))),
        )
    }
  }
}
