///|
test "effective account rejects invalid capacity and out of range reader counts" {
  assert_eq(
    @filesystem.read_effective_account_name(0, _ => {
      abort("invalid capacity called the physical reader")
    }),
    None,
  )
  assert_eq(@filesystem.read_effective_account_name(1, _ => 2), None)
  assert_eq(@filesystem.read_effective_account_name(1, _ => 0), None)
  assert_eq(@filesystem.read_effective_account_name(1, _ => -1), None)
}
