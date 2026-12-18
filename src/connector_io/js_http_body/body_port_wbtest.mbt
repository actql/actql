///|
extern "js" fn http_body_js_reader(mode : String) -> JsHttpBodyReader =
  #|mode => {
  #|  let reads = 0;
  #|  return { async read(maximum) {
  #|    if (maximum < 1 || maximum > 2) throw new Error("wrong pull size");
  #|    if (++reads === 1) return new Uint8Array([255, 128]);
  #|    if (mode === "failed") throw new Error("lost");
  #|    if (mode === "invalid") return undefined;
  #|    return null;
  #|  }};
  #|}

///|
async test "JS physical HTTP body distinguishes EOF, rejected read, and a missing observation" {
  for mode in ["ok", "failed", "invalid"] {
    let observed = @http.observe_http_body(
      http_body_js_reader(mode).http_body_read(),
      2,
      2,
      2,
    )
    assert_eq(observed.received_body_bytes, 2L)
    match mode {
      "ok" => assert_true(observed.result is Ok(b"\xff\x80"))
      "failed" =>
        assert_true(
          observed.result is Err(@http.BodyTransport(JsHttpBodyTransport(_))),
        )
      _ =>
        assert_true(
          observed.result is Err(@http.BodyTransport(JsHttpBodyInvalidChunk)),
        )
    }
  }
}
