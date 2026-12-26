///|
test "channel sequences advance only on exact admission in their own direction" {
  let requests = @physical_operations.ProcessRequestSequence::new(2.0)
  let calls = @physical_operations.ProcessRequestSequence::new(1.0)
  assert_false(requests.record(0.0))
  assert_false(requests.record(1.5))
  assert_false(requests.record(2.0))
  assert_eq(requests.next(), 1.0)
  assert_eq(requests.current(), 0.0)
  assert_true(requests.record(1.0))
  assert_false(requests.record(1.0))
  assert_true(calls.record(1.0))
  assert_eq(calls.next(), 0.0)
  assert_false(calls.record(0.0))
  assert_false(calls.record(2.0))
  assert_true(requests.record(2.0))
  assert_eq(requests.current(), 2.0)
  assert_eq(calls.current(), 1.0)
  assert_false(requests.record(3.0))
  assert_eq(requests.next(), 0.0)
}

///|
test "a stop request or wait failure cannot settle the child" {
  let child : @physical_operations.ProcessLifetime[Int32] = @physical_operations.ProcessLifetime::new()
  assert_true(child.begin_stop())
  assert_false(child.begin_stop())
  assert_true(child.observed_exit() is None)
  let checks = Ref(0)
  let observed = child.wait(
    () => {
      checks.val += 1
      match checks.val {
        1 => Err("EINTR")
        2 => Ok(None)
        _ => Err("ECHILD")
      }
    },
    error => error == "EINTR",
  )
  assert_true(observed is Ok(None))
  assert_eq(checks.val, 2)
  let refused = child.wait(() => Err("ECHILD"), _ => false)
  assert_true(refused is Err("ECHILD"))
  assert_true(child.observed_exit() is None)
  assert_true(child.acknowledge_exit(9))
  assert_false(child.acknowledge_exit(15))
  assert_true(child.wait(() => Err("ECHILD"), _ => false) is Ok(Some(9)))
}

///|
test "delimited pipe input preserves empty frames, EOF and exact byte limits" {
  let empty : @physical_operations.ProcessFrameRead[String] = @physical_operations.read_delimited_process_frame(
    () => Ok(Some(b'\n')),
    1,
    b'\n',
  )
  assert_true(empty is ProcessFrame(bytes) && bytes.is_empty())
  let ended : @physical_operations.ProcessFrameRead[String] = @physical_operations.read_delimited_process_frame(
    () => Ok(None),
    1,
    b'\n',
  )
  assert_true(ended is ProcessEnd)
  let source = [Some(b'a'), Some(b'\n')].iter()
  let complete : @physical_operations.ProcessFrameRead[String] = @physical_operations.read_delimited_process_frame(
    () => Ok(source.next().bind(value => value)),
    1,
    b'\n',
  )
  assert_true(complete is ProcessFrame(bytes) && bytes == b"a")
  let oversized : @physical_operations.ProcessFrameRead[String] = @physical_operations.read_delimited_process_frame(
    () => Ok(Some(b'a')),
    1,
    b'\n',
  )
  assert_true(oversized is ProcessFrameTooLarge)
}
