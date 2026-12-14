///|
test "effect read stops before retrying the original physical release" {
  let lifetime = @checkpoint_runtime.EffectReadLifetime::open()
  let original = Ref(7)
  let gate = @checkpoint_runtime.EffectReadGate::hold(original)
  assert_true(lifetime.is_live())
  assert_true(
    gate.open_original() is Some(handle) && physical_equal(handle, original),
  )

  lifetime.stop()
  let attempts = Ref(0)
  let seen : Array[(Bool, Bool, Bool)] = []
  let release = (handle, retry) => {
    seen.push((lifetime.is_live(), physical_equal(handle, original), retry))
    attempts.val += 1
    match attempts.val {
      1 => Ok(false)
      2 => Err("physical close refused")
      _ => Ok(true)
    }
  }
  assert_eq(gate.release(release), Ok(false))
  assert_true(gate.open_original() is None)
  assert_true(
    gate.original() is Some(handle) && physical_equal(handle, original),
  )
  assert_eq(gate.release(release), Err("physical close refused"))
  assert_true(
    gate.original() is Some(handle) && physical_equal(handle, original),
  )
  assert_eq(gate.release(release), Ok(true))
  assert_true(gate.original() is None)
  assert_eq(gate.release(release), Ok(true))
  assert_eq(attempts.val, 3)
  assert_eq(seen, [
    (false, true, false),
    (false, true, true),
    (false, true, true),
  ])
}
