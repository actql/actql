///|
async test "a declaration publication checks the same original after the connector returns" {
  let original = Ref(7)
  let owner : SourceDeclarationPublication[Ref[Int32]] = new_source_declaration_publication(
    "request",
  )
  let observations = Ref(0)
  let sent_original = Ref(false)
  let observed_original = Ref(false)
  let saved = owner.execute(
    () => Ok(("configured", original)),
    binding => {
      sent_original.val = physical_equal(binding, original) &&
        owner.require_current(() => (), observed => {
          physical_equal(observed, binding)
        })
        is Ok(_)
      Ok(42)
    },
    binding => {
      observations.val += 1
      observed_original.val = physical_equal(binding, original) &&
        owner.observe_profile("configured") is Ok(_)
      Ok(())
    },
    () => "closed",
  )
  assert_eq(saved, Ok(42))
  assert_true(sent_original.val)
  assert_true(observed_original.val)
  assert_eq(observations.val, 1)
  assert_true(owner.require_current(() => (), _ => true) is Err(Closed))
  assert_eq(owner.request_id(), "request")
  owner.retire()
  assert_true(owner.selection is None)
}

///|
async test "a changed profile keeps the original until cleanup and cannot become current again" {
  let owner : SourceDeclarationPublication[String] = new_source_declaration_publication(
    "request",
  )
  let original_only = Ref(false)
  let closed_after_change = Ref(false)
  let refused = owner.execute(
    () => Ok(("configured", "original")),
    _ => {
      original_only.val = owner.require_current(() => (), _ => false)
        is Err(ForeignBinding) &&
        owner.require_current(() => (), _ => true) is Ok(_)
      Ok(())
    },
    _ => {
      closed_after_change.val = owner.observe_profile("changed")
        is Err(ChangedProfile) &&
        owner.observe_profile("configured") is Err(Closed)
      Err("changed")
    },
    () => "closed",
  )
  assert_eq(refused, Err("changed"))
  assert_true(original_only.val)
  assert_true(closed_after_change.val)
  assert_true(
    owner.selection is Some(original) && original.binding == "original",
  )
  let repeated = owner.execute(
    () => Err("The original publication has stopped"),
    _ => Ok(()),
    _ => Ok(()),
    () => "closed",
  )
  assert_eq(repeated, Err("closed"))
  owner.retire()
  assert_true(owner.selection is None)
}
