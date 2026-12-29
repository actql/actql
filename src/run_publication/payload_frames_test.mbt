///|
test "durable Result row frames preserve rows across physical chunks" {
  let frames = @run_publication.prepare_durable_result_row_frames(
    128, 2, 64, 8, 32,
  ).unwrap()
  assert_eq(
    @run_publication.feed_durable_result_row_frames(frames, b"[{\"a\":"),
    Ok([]),
  )
  assert_eq(
    @run_publication.feed_durable_result_row_frames(
      frames, b"[1,{\"b\":\"]\"}]}",
    ),
    Ok(["{\"a\":[1,{\"b\":\"]\"}]}"]),
  )
  assert_eq(
    @run_publication.feed_durable_result_row_frames(frames, b",{\"a\":[]}]"),
    Ok(["{\"a\":[]}"]),
  )
  assert_eq(
    @run_publication.finish_durable_result_row_frames(frames),
    Ok({ bytes: 30, rows: 2, }),
  )
  assert_true(
    @run_publication.feed_durable_result_row_frames(frames, b"")
    is Err(DurableRowFrameClosed),
  )
}

///|
test "durable Result row frames accept an empty canonical payload" {
  let frames = @run_publication.prepare_durable_result_row_frames(2, 0, 1, 1, 2).unwrap()
  assert_eq(
    @run_publication.feed_durable_result_row_frames(frames, b"[]"),
    Ok([]),
  )
  assert_eq(
    @run_publication.finish_durable_result_row_frames(frames),
    Ok({ bytes: 2, rows: 0, }),
  )
}

///|
test "durable Result row frames reject structure and capacity violations" {
  let invalid = @run_publication.prepare_durable_result_row_frames(
    8, 1, 4, 1, 8,
  ).unwrap()
  assert_true(
    @run_publication.feed_durable_result_row_frames(invalid, b"{}")
    is Err(DurableRowFrameInvalidArray),
  )
  let row_limit = @run_publication.prepare_durable_result_row_frames(
    16, 0, 8, 1, 16,
  ).unwrap()
  assert_true(
    @run_publication.feed_durable_result_row_frames(row_limit, b"[{}]")
    is Err(DurableRowFrameRowLimit),
  )
  let row_size = @run_publication.prepare_durable_result_row_frames(
    16, 1, 1, 2, 16,
  ).unwrap()
  assert_true(
    @run_publication.feed_durable_result_row_frames(row_size, b"[{}]")
    is Err(DurableRowFrameRowSizeLimit),
  )
  let depth = @run_publication.prepare_durable_result_row_frames(
    16, 1, 8, 1, 16,
  ).unwrap()
  assert_true(
    @run_publication.feed_durable_result_row_frames(depth, b"[{\"a\":[]}]")
    is Err(DurableRowFrameDepthLimit),
  )
  let frame = @run_publication.prepare_durable_result_row_frames(16, 1, 8, 2, 2).unwrap()
  assert_true(
    @run_publication.feed_durable_result_row_frames(frame, b"[{}]")
    is Err(DurableRowFrameByteLimit),
  )
}

///|
test "saved Result row geometry keeps the original byte and depth refusals" {
  let material = b"[{\"a\":[0,1,2]}]"
  let row_bytes = material.length() - 2
  let exact = @run_publication.durable_result_row_limits(row_bytes, 2)
  let one_short = @run_publication.durable_result_row_limits(row_bytes - 1, 2)
  let too_shallow = @run_publication.durable_result_row_limits(row_bytes, 1)
  let frame = (geometry : @run_publication.CommittedPublicationLimits) => {
    @run_publication.prepare_durable_result_row_frames(
      material.length().to_int64(),
      1,
      geometry.wire_bytes,
      geometry.depth,
      material.length(),
    ).unwrap()
  }
  assert_eq(
    @run_publication.feed_durable_result_row_frames(frame(exact), material),
    Ok(["{\"a\":[0,1,2]}"]),
  )
  assert_true(
    @run_publication.feed_durable_result_row_frames(frame(one_short), material)
    is Err(DurableRowFrameRowSizeLimit),
  )
  assert_true(
    @run_publication.feed_durable_result_row_frames(
      frame(too_shallow),
      material,
    )
    is Err(DurableRowFrameDepthLimit),
  )
  assert_eq(@run_publication.durable_result_row_limits(16384, 64).nodes, 8192)
  assert_eq(@run_publication.durable_result_row_limits(16385, 64).nodes, 8193)
}

///|
test "durable Result row frames reject invalid UTF-8 and incomplete input" {
  let invalid = @run_publication.prepare_durable_result_row_frames(
    8, 1, 6, 2, 8,
  ).unwrap()
  assert_true(
    @run_publication.feed_durable_result_row_frames(
      invalid,
      Bytes::from_array([0x5B, 0x7B, 0x22, 0xC0, 0x22, 0x7D, 0x5D]),
    )
    is Err(DurableRowFrameInvalidUtf8),
  )
  let incomplete = @run_publication.prepare_durable_result_row_frames(
    8, 1, 6, 2, 8,
  ).unwrap()
  assert_eq(
    @run_publication.feed_durable_result_row_frames(incomplete, b"[{}"),
    Ok(["{}"]),
  )
  assert_true(
    @run_publication.finish_durable_result_row_frames(incomplete)
    is Err(DurableRowFrameIncomplete),
  )
}
