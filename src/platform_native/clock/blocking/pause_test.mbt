///|
test "blocking clock pauses once for a positive duration" {
  assert_false(@blocking.pause(0, () => false))
  assert_true(@blocking.pause(1, () => false))
}
