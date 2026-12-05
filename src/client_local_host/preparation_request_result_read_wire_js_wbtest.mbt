///|
fn read_wire_test_scan(
  owner : ClientRequestPreparation[Array[Int32]],
  input : Array[Int32],
  wire : String,
) -> Result[(Int32, Int32), ClientRequestPreparationIssue] {
  fund_request_result_read_wire_rows(owner, input, [wire]).map(_ => {
    let read = owner.result_read.unwrap()
    (read.row_units, read.window)
  })
}

///|
test "READ actual long Text geometry retains the same one GiB parent before parse" {
  let input = [1]
  let policy = client_local_resource_policy()
  let limits = client_local_preparation_initial_limits(
    policy,
    retained_bytes=Some(1073741824L),
    execution_bytes=Some(1073741824L),
  ).unwrap()
  let owner = begin_request_preparation(
    request_parent_fixture(input, initial_limits=Some(limits)),
    input,
    policy,
  ).unwrap()
  let original = owner.capacity
  reserve_request_result_read(
    owner, input, 16834523, 65536, 64, 2147483646, 65536,
  ).unwrap()
  |> ignore
  begin_request_result_read_wire(owner, input, 16834525L, 1).unwrap()
  // Independent old quote: byte-as-node demand206*8MiB+32 exceeds one GiB.
  assert_true(206L * 8388608L + 32L > 1073741824L)
  assert_eq(
    grow_request_result_read_frame(owner, input, 8388608).unwrap(),
    (8388608, 65536),
  )
  let framed = @resources.ledger_usage(owner.ledger)
  assert_true(framed.reserved_retention_bytes < 500000000L)
  assert_true(physical_equal(owner.capacity, original))
  let wire = "{\"value\":\"" + "x\\\"[{},]".repeat(16384) + "\"}"
  let before = @resources.ledger_usage(owner.ledger)
  read_wire_test_scan(owner, input, wire).unwrap() |> ignore
  let after = @resources.ledger_usage(owner.ledger)
  // Quoted delimiters/escaped quotes do not create a byte-sized node forest.
  // Two actual Object/String nodes keep the unchanged160-byte forest tariff.
  assert_eq(
    after.reserved_retention_bytes - before.reserved_retention_bytes,
    320L,
  )
  assert_eq(
    after.reserved_execution_bytes - before.reserved_execution_bytes,
    320L,
  )
  assert_true(owner.result_read is Some(read) && read.wire_work is Some(_))
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "READ scans actual same-size altered geometry and preserves node and work refusals" {
  let input = [2]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read(owner, input, 512, 64, 8, 4, 64).unwrap()
  |> ignore
  begin_request_result_read_wire(owner, input, 1024L, 2).unwrap()
  grow_request_result_read_frame(owner, input, 256).unwrap() |> ignore
  read_wire_test_scan(owner, input, "\"" + "x".repeat(63) + "\"").unwrap()
  |> ignore
  assert_true(
    read_wire_test_scan(
      owner, input, "[0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0]",
    )
    is Err(Policy),
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  let second = [3]
  let exhausted = begin_request_preparation(
    request_parent_fixture(second),
    second,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read(exhausted, second, 64, 64, 8, 64, 64).unwrap()
  |> ignore
  begin_request_result_read_wire(exhausted, second, 1L, 1).unwrap()
  grow_request_result_read_frame(exhausted, second, 64).unwrap() |> ignore
  assert_true(
    read_wire_test_scan(exhausted, second, "{\"a\":1}")
    is Err(Work(@resources.WorkLimit)),
  )
  abort_request_preparation_after_cleanup(exhausted).unwrap()
  assert_eq(@resources.ledger_usage(exhausted.ledger).live_reservations, 0)
}

///|
test "READ funds a framed batch under its original work and reservation" {
  let input = [8]
  let checks = Ref(0)
  let owner = begin_request_preparation(
    request_parent_fixture(input, current=() => {
      checks.val += 1
      true
    }),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read(owner, input, 64, 64, 8, 8, 64).unwrap() |> ignore
  begin_request_result_read_wire(owner, input, 16L, 2, preserve_window=true).unwrap()
  let reservation = @resources.ledger_usage(owner.ledger)
  let before = checks.val
  let rows : FixedArray[String] = ["[]", "{\"n\":[0,1]}"]
  assert_true(
    fund_request_result_read_wire_rows(owner, [8], rows) is Err(ForeignOriginal),
  )
  fund_request_result_read_wire_rows(owner, input, rows).unwrap()
  assert_eq(checks.val, before)
  assert_eq(@resources.ledger_usage(owner.ledger), reservation)
  assert_true(
    fund_request_result_read_wire_rows(owner, input, rows)
    is Err(Work(@resources.WorkLimit)),
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "READ batch keeps its original input and growth gate through reader cleanup" {
  let input = [4]
  let current = Ref(true)
  let pending = Ref(false)
  let owner = begin_request_preparation(
    request_parent_fixture(input, current=() => current.val, pending=() => {
      pending.val
    }),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read(owner, input, 8192, 64, 8, 8192, 64).unwrap()
  |> ignore
  begin_request_result_read_wire(owner, input, 8192L, 1).unwrap()
  grow_request_result_read_frame(owner, input, 64).unwrap() |> ignore
  assert_true(
    fund_request_result_read_wire_rows(owner, [4], ["[]"])
    is Err(ForeignOriginal),
  )
  fund_request_result_read_wire_rows(owner, input, ["[]"]).unwrap()
  current.val = false
  assert_true(
    grow_request_result_read_frame(owner, input, 8192) is Err(Capacity(_)),
  )
  current.val = true
  pending.val = true
  assert_true(abort_request_preparation_after_cleanup(owner) is Err(_))
  assert_true(owner.phase == Retiring && owner.result_read is None)
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  pending.val = false
  // Preserve the unchanged imported-owner law: a changed callback does not
  // issue the original stop acknowledgement after an uncertain stop.
  assert_true(abort_request_preparation_after_cleanup(owner) is Err(Initial(_)))
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  assert_true(
    fund_request_result_read_wire_rows(owner, input, ["[]"]) is Err(WrongPhase),
  )
}

///|
test "READ actual structural demand still refuses one-byte-short before parse" {
  let input = [5]
  let policy = client_local_resource_policy()
  let limits = client_local_preparation_initial_limits(policy).unwrap()
  let owner = begin_request_preparation(
    request_parent_fixture(
      input,
      initial_limits=Some({
        ..limits,
        retained_bytes: 198887L,
        execution_bytes: 183184L,
      }),
    ),
    input,
    policy,
  ).unwrap()
  reserve_request_result_read(owner, input, 2048, 64, 8, 2048, 64).unwrap()
  |> ignore
  begin_request_result_read_wire(owner, input, 2048L, 1).unwrap()
  grow_request_result_read_frame(owner, input, 2048).unwrap() |> ignore
  let before = @resources.ledger_usage(owner.ledger)
  // 512 scalar items plus the array need513 actual nodes. Old raw buffers
  // and the still-live64-byte output window remain charged alongside them.
  let wire = "[" + "0,".repeat(511) + "0]"
  assert_true(
    read_wire_test_scan(owner, input, wire)
    is Err(Capacity(Resource(@resources.RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), before)
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "READ raw Unicode failure spends the same scan receipt and retires its cursor" {
  let input = [6]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read(owner, input, 64, 64, 8, 64, 64).unwrap()
  |> ignore
  begin_request_result_read_wire(owner, input, 64L, 1).unwrap()
  grow_request_result_read_frame(owner, input, 64).unwrap() |> ignore
  let malformed = "\"" + String::from_array([(0xd800).unsafe_to_char()]) + "\""
  assert_true(read_wire_test_scan(owner, input, malformed) is Err(Policy))
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "READ aggregate work is wide independently of its bounded row frame" {
  let input = [7]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  reserve_request_result_read(owner, input, 64, 64, 8, 64, 64).unwrap()
  |> ignore
  let before = @resources.ledger_usage(owner.ledger)
  assert_true(
    begin_request_result_read_wire(owner, input, 9223372036854775807L, 1)
    is Err(Policy),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), before)
  begin_request_result_read_wire(owner, input, 2147483648L, 1).unwrap()
  grow_request_result_read_frame(owner, input, 64).unwrap() |> ignore
  read_wire_test_scan(owner, input, "[]").unwrap() |> ignore
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "Canonical READ keeps paid constructor charges and returns subsequent scratch" {
  let input = [79]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let first = @resources.ledger_usage(owner.ledger)
  reserve_request_result_read_metadata(owner, input, 128).unwrap()
  let observed = @resources.ledger_usage(owner.ledger)
  assert_true(
    observed.reserved_execution_bytes > first.reserved_execution_bytes,
  )
  finish_request_result_metadata(owner, input, retain=true).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger), observed)
  let window = reserve_request_result_read(owner, input, 65536, 64, 8, 64, 64).unwrap()
  begin_request_result_read_wire(owner, input, 64L, 1, preserve_window=true).unwrap()
  reserve_request_result_read_metadata(owner, input, 32).unwrap()
  finish_request_result_metadata(owner, input, retain=true).unwrap()
  let base = @resources.ledger_usage(owner.ledger)
  reserve_request_result_read_metadata(owner, input, 64).unwrap()
  assert_true(
    @resources.ledger_usage(owner.ledger).reserved_execution_bytes >
    base.reserved_execution_bytes,
  )
  finish_request_result_metadata(owner, input).unwrap()
  let returned = @resources.ledger_usage(owner.ledger)
  assert_eq(returned.reserved_retention_bytes, base.reserved_retention_bytes)
  assert_eq(returned.reserved_execution_bytes, base.reserved_execution_bytes)
  assert_eq(
    grow_request_result_read_frame(owner, input, 64).unwrap(),
    (64, window),
  )
  assert_eq(
    read_wire_test_scan(owner, input, "{\"n\":1}").unwrap(),
    (64, window),
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "Journal row construction holds each quote on its original Request until return" {
  let input = [1]
  let policy = client_local_resource_policy()
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    policy,
  ).unwrap()
  let start = @resources.ledger_usage(owner.ledger)
  assert_true(
    reserve_request_journal_row_construction(owner, [1], 100, 16, 2)
    is Err(ForeignOriginal),
  )
  assert_true(
    reserve_request_journal_row_construction(owner, input, 100, 0, 2)
    is Err(Policy),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), start)
  reserve_request_journal_row_construction(owner, input, 100, 16, 2).unwrap()
  let first = @resources.ledger_usage(owner.ledger)
  let amount = first.reserved_execution_bytes - start.reserved_execution_bytes
  assert_true(amount > 100L)
  reserve_request_journal_row_construction(owner, input, 100, 16, 2).unwrap()
  let second = @resources.ledger_usage(owner.ledger)
  assert_eq(
    second.reserved_execution_bytes - first.reserved_execution_bytes,
    amount,
  )
  assert_eq(
    second.reserved_retention_bytes - first.reserved_retention_bytes,
    amount,
  )
  finish_request_result_metadata(owner, input).unwrap()
  let returned = @resources.ledger_usage(owner.ledger)
  assert_eq(returned.reserved_execution_bytes, start.reserved_execution_bytes)
  assert_eq(returned.reserved_retention_bytes, start.reserved_retention_bytes)
  assert_eq(returned.live_reservations, start.live_reservations)
  abort_request_preparation_after_cleanup(owner).unwrap()
}
