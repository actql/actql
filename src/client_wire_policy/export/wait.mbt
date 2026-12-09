///|
#external
type WireValue

///|
extern "js" fn nullable_wire_text(
  input : WireValue,
  check : (String) -> Bool,
) -> Bool = "(input, check) => input === null || (typeof input === 'string' && check(input))"

///|
extern "js" fn nullable_wire_number(
  input : WireValue,
  check : (Double) -> Bool,
) -> Bool = "(input, check) => input === null || (typeof input === 'number' && check(input))"

///|
#export_name("validWaitWireFields")
pub fn valid_wait_wire_fields(until : WireValue, since : WireValue) -> Bool {
  nullable_wire_text(until, @policy.valid_wait_condition_text) &&
  nullable_wire_number(since, @policy.valid_wait_revision)
}
