///|
test "assignment usage counts compared pairs on success and incompatibility" {
  let number = @value_contract.primitive(NumberType, nullable=false)
  let text = @value_contract.primitive(StringType, nullable=false)
  assert_eq(@value_contract.assignable_usage(number, number, 1), (true, 1))
  assert_eq(@value_contract.assignable_usage(number, text, 1), (false, 1))
  let a = @value_contract.array_contract(number, nullable=false).unwrap()
  let b = @value_contract.array_contract(text, nullable=false).unwrap()
  assert_eq(@value_contract.assignable_usage(a, a, 2), (true, 2))
  assert_eq(@value_contract.assignable_usage(a, b, 2), (false, 2))
  let failed = try {
    ignore(@value_contract.assignable_usage(a, a, 1))
    false
  } catch {
    RelationLimit => true
    _ => false
  }
  assert_true(failed)
}
