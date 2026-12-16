///|
/// A physical component owner can retain the one packaged Runtime that
/// assembled its members. The token has no reference to the Runtime.
pub type CommandComponentOwner

///|
/// Claim the new Runtime before it observes or binds any component member.
pub fn CommandComponentOwner::claim_runtime(
  self : CommandComponentOwner,
) -> Ref[Unit]? {
  guard command_component_runtime_slot(self) is Some(slot) && slot.val is None else {
    return None
  }
  let runtime = Ref(())
  slot.val = Some(runtime)
  Some(runtime)
}

///|
pub fn CommandComponentOwner::owns_runtime(
  self : CommandComponentOwner,
  runtime : Ref[Unit],
) -> Bool {
  command_component_runtime_slot(self) is Some(slot) &&
  slot.val is Some(original) &&
  physical_equal(original, runtime)
}
