///|
test "the known offer bounds acknowledgements and failed-write evidence" {
  assert_true(
    observe_delivery_sink_write(13, SinkWriteAcknowledged(13.0)) is Ok(_),
  )
  assert_true(
    observe_delivery_sink_write(13, SinkWriteMalformed(13.0))
    is Err(InvalidSinkAcknowledgement(13, 0)),
  )
  assert_true(
    observe_delivery_sink_write(13, SinkWriteAcknowledged(4.0))
    is Err(InvalidSinkAcknowledgement(4, 9)),
  )
  assert_true(
    observe_delivery_sink_write(13, SinkWriteAcknowledged(4.5))
    is Err(InvalidSinkAcknowledgement(0, 13)),
  )
  assert_true(
    observe_delivery_sink_write(13, SinkWriteRejected(4.0, None))
    is Err(ReportedSinkWriteFailure(4, None)),
  )
  assert_true(
    observe_delivery_sink_write(13, SinkWriteRejected(4.0, Some(9.0)))
    is Err(ReportedSinkWriteFailure(4, Some(9))),
  )
  assert_true(
    observe_delivery_sink_write(13, SinkWriteRejected(4.0, Some(10.0)))
    is Err(InvalidSinkAcknowledgement(0, 13)),
  )
}

///|
test "sink progress distinguishes offered and confirmed bytes" {
  let progress = prepare_delivery_sink_progress(6L).unwrap()
  let buffer : FixedArray[Byte] = [b'a', b'b', b'c']
  progress.offer(buffer.unsafe_reinterpret_as_bytes(), false).unwrap()
  assert_eq(progress.confirmed_bytes(), 0L)
  assert_true(progress.offer(b"def", true) is Err(DeliverySinkChunkOutstanding))
  buffer[0] = b'x'
  assert_eq(progress.confirm_chunk(), Ok(3L))
  progress.offer(b"def", true).unwrap()
  assert_eq(progress.confirm_chunk(), Ok(6L))
  let summary = progress.confirm_finished().unwrap()
  assert_eq(summary.confirmed_bytes, 6L)
  assert_eq(
    summary.delivered_sha256,
    "sha256:bef57ec7f53a6d40beb640a780a639c83bc29ac8a9816f1fc6c5c6dcd93c4721",
  )
  assert_eq(progress.confirm_finished(), Ok(summary))
  assert_eq(progress.stop_unaccepted_offer(), Ok((6L, None)))
}

///|
test "empty delivery requires explicit sink completion" {
  let progress = prepare_delivery_sink_progress(0L).unwrap()
  assert_true(progress.confirm_finished() is Err(DeliverySinkSourceIncomplete))
  progress.offer(b"", true).unwrap()
  let summary = progress.confirm_finished().unwrap()
  assert_eq(summary.confirmed_bytes, 0L)
  assert_eq(
    summary.delivered_sha256,
    "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
}

///|
test "partial sink failure cannot become a successful delivery" {
  let progress = prepare_delivery_sink_progress(8L).unwrap()
  progress.offer(b"abcdef", true).unwrap()
  assert_eq(progress.fail_chunk(2), Ok(2L))
  assert_true(progress.confirm_finished() is Err(DeliverySinkClosed))
  assert_true(progress.offer(b"gh", true) is Err(DeliverySinkClosed))
}

///|
test "an acknowledged write remains counted after a hash failure" {
  let progress = prepare_delivery_sink_progress(10L).unwrap()
  progress.offer(b"accepted", true).unwrap()
  ignore(@sha.finish_hex(progress.hash))
  assert_eq(progress.confirm_chunk(), Ok(8L))
  assert_eq(progress.confirm_finished(), Err(DeliverySinkHashFailure))
  assert_eq(progress.observe_failure(NoOffer), Ok((8L, None)))
  assert_eq(progress.confirm_finished(), Err(DeliverySinkClosed))
}

///|
test "delivery limit is enforced before a chunk is exposed" {
  let progress = prepare_delivery_sink_progress(3L).unwrap()
  assert_true(progress.offer(b"abcd", true) is Err(DeliverySinkLimitExceeded))
  assert_eq(progress.confirmed_bytes(), 0L)
}

///|
test "empty delivery output observation preserves progress and rejects outstanding bytes" {
  let sink = prepare_delivery_sink_progress(10L).unwrap()
  sink.offer(b"", false).unwrap() |> ignore
  assert_eq(sink.observe_empty_output(), Ok(0L))
  assert_eq(sink.confirm_chunk(), Err(DeliverySinkNoOutstandingChunk))
  sink.offer(b"a", false).unwrap() |> ignore
  assert_eq(sink.observe_empty_output(), Err(DeliverySinkChunkOutstanding))
  assert_eq(sink.confirm_chunk(), Ok(1L))
  sink.offer(b"", true).unwrap() |> ignore
  assert_eq(sink.observe_empty_output(), Ok(1L))
  let summary = sink.confirm_finished().unwrap()
  assert_eq(summary.confirmed_bytes, 1L)
  assert_eq(
    summary.delivered_sha256,
    "sha256:ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb",
  )
  assert_eq(sink.observe_empty_output(), Err(DeliverySinkClosed))
}

///|
test "empty delivery output observation cannot acknowledge a failed sink" {
  let sink = prepare_delivery_sink_progress(10L).unwrap()
  sink.offer(b"a", false).unwrap() |> ignore
  assert_eq(sink.fail_chunk(0), Ok(0L))
  assert_eq(sink.observe_empty_output(), Err(DeliverySinkClosed))
  assert_eq(sink.confirmed_bytes(), 0L)
}

///|
test "a receipt refusal leaves the shared terminal on the original successful transfer" {
  let calls : Array[String] = []
  let transferred : ResultDeliveryTerminal[Int64, String] = observe_result_delivery_transfer(
    Ok(13L),
  )
  let ready : ResultDeliveryTerminal[Int64, String] = transferred.drive_result_delivery_terminal(
    confirmed => {
      calls.push("finish")
      observe_result_delivery_sink_finish(confirmed, Ok(()))
    },
    _ => abort("receipt selected before sink finish"),
    _ => abort("interrupted a successful transfer"),
  )
  let confirmed_bytes = Ref(0L)
  let outcome : Result[Unit, String] = ready.drive_result_delivery_terminal(
    _ => abort("repeated sink finish"),
    confirmed => {
      confirmed_bytes.val = confirmed
      calls.push("receipt")
      Err("commit outcome unknown")
    },
    _ => abort("wrote an interruption after sink finish"),
  )
  assert_true(outcome is Err("commit outcome unknown"))
  assert_eq(confirmed_bytes.val, 13L)
  assert_eq(calls, ["finish", "receipt"])
}
