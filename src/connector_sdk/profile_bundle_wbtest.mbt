///|
test "acquisition profile names borrow only the registered original" {
  let calls = Ref(0)
  let declaration : ProfileBundle[String, Unit, Unit] = {
    bundle: {
      name: "provider",
      acquisition: Some((_, _) => {
        calls.val += 1
        "original"
      }),
      fixed_compute: None,
      effect: None,
    },
    acquisition_profile: Some("provider.profile"),
  }
  let foreign = {
    ..declaration,
    bundle: { ..declaration.bundle, name: "other", },
  }
  assert_true(
    install_acquisition_profiles([declaration, foreign], 2, 100)
    is Err(DuplicateProfile),
  )
  assert_eq(calls.val, 0)
  let installed = install_acquisition_profiles([declaration], 1, 100).unwrap()
  assert_eq(installed.select("provider.profile"), Some("original"))
  assert_eq(installed.select("provider"), None)
  assert_eq(calls.val, 1)
}
