///|
fn credential_http_test_receipt(status : Int32) -> Receipt {
  {
    response: {
      accepted: status == 201,
      status,
      headers: [("etag", "response-a")],
      body: b"original",
    },
    use_cid: "original-use",
  }
}

///|
fn credential_http_test_return(
  use_cid : String,
  verb : Method,
  receipt : Receipt,
) -> Result[CredentialHttpReturn[Receipt], CredentialHttpReturnRefusal] {
  credential_http_return(
    use_cid,
    verb,
    receipt,
    observed_use_cid=receipt.use_cid,
    status=receipt.response.status,
  )
}

///|
test "post-response credential revocation denies disclosure after recording the original status" {
  let receipt = credential_http_test_receipt(201)
  let flow = credential_http_test_return(receipt.use_cid, Post, receipt).unwrap()
  let record = flow.record_original(true).unwrap()
  assert_true(
    record.use_cid == receipt.use_cid && record.outcome is Succeeded(201),
  )
  assert_eq(flow.check_return(Some(record)).unwrap(), "original-use")
  assert_true(flow.finish(false) is Err(ReturnDenied))
  assert_true(flow.finish(true) is Err(UnexpectedPhase))
}

///|
test "unconfirmed original response stays unrecorded and cannot be disclosed" {
  let receipt = credential_http_test_receipt(201)
  assert_true(
    credential_http_test_return("other-use", Post, receipt) is Err(ForeignUse),
  )
  let flow = credential_http_test_return(receipt.use_cid, Post, receipt).unwrap()
  assert_true(flow.record_original(false) is Err(OriginalNotConfirmed))
  assert_true(flow.record_original(true) is Err(UnexpectedPhase))
  assert_true(flow.finish(true) is Err(UnexpectedPhase))
}

///|
test "lost record acknowledgement needs an exact readback before credential response release" {
  let receipt = credential_http_test_receipt(429)
  let flow = credential_http_test_return(receipt.use_cid, Get, receipt).unwrap()
  let record = flow.record_original(true).unwrap()
  assert_true(record.outcome is Failed(429))
  assert_true(flow.check_return(None) is Err(RecordNotConfirmed))
  assert_true(flow.record_original(true) is Err(UnexpectedPhase))
  assert_true(flow.finish(true) is Err(UnexpectedPhase))
  assert_true(
    flow.check_return(Some({ ..record, use_cid: "other-use", }))
    is Err(RecordNotConfirmed),
  )
  assert_true(
    flow.check_return(Some({ ..record, outcome: Failed(403), }))
    is Err(RecordNotConfirmed),
  )
  assert_eq(flow.check_return(Some(record)).unwrap(), "original-use")
  let released = flow.finish(true).unwrap()
  assert_eq(released.use_cid, "original-use")
  assert_eq(released.response.status, 429)
  assert_eq(released.response.headers, [("etag", "response-a")])
  assert_eq(released.response.body, b"original")
  assert_true(flow.finish(true) is Err(UnexpectedPhase))
}

///|
test "credential use records a redirect without releasing the response" {
  let receipt = credential_http_test_receipt(307)
  let flow = credential_http_test_return(receipt.use_cid, Post, receipt).unwrap()
  let record = flow.record_original(true).unwrap()
  assert_true(record.outcome is Unknown(Some(307)))
  assert_eq(flow.check_return(Some(record)).unwrap(), "original-use")
  assert_true(flow.finish(true) is Err(RedirectRefused))
}
