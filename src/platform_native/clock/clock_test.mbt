///|
test "clock reports normalized realtime and monotonic observations" {
  let realtime = @clock.read(false).unwrap()
  assert_true(realtime.nanoseconds >= 0 && realtime.nanoseconds < 1_000_000_000)
  assert_true(realtime.milliseconds() is Some(_))
  let first = @clock.read(true).unwrap()
  let second = @clock.read(true).unwrap()
  assert_true(first.nanoseconds >= 0 && first.nanoseconds < 1_000_000_000)
  assert_true(
    second.seconds > first.seconds ||
    (second.seconds == first.seconds && second.nanoseconds >= first.nanoseconds),
  )
}
