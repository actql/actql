///|
test "effective account reads exact bytes at the original capacity" {
  let account = @filesystem.read_effective_account_name(256).unwrap()
  assert_false(account.is_empty())
  let bytes = @utf8.encode(account).length()
  assert_eq(@filesystem.read_effective_account_name(bytes), Some(account))
  assert_eq(@filesystem.read_effective_account_name(bytes - 1), None)
}
