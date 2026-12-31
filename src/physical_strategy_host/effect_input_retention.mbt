///|
/// Final non-callback custody fence for one original Effect input. Physical
/// availability and current authority remain separate checks; this does not
/// allocate, acquire a new pin or revive a released consumer.
pub fn captured_effect_input_retained(
  inputs : CapturedEffectInputs,
  member_index : Int32,
  input : CapturedEffectInput,
) -> Bool {
  guard inputs.live &&
    inputs.pins.live &&
    inputs.members.get(member_index) is Some(MemberResult(original)) else {
    return false
  }
  physical_equal(original, input) &&
  captured_any_result_borrow_retained(original.borrow)
}
