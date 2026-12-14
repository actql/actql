///|
test "staging adoption rejects only its own link before custody moves" {
  for
    (failure, expected) in [
      ("link", ["link"]),
      ("verify", ["link", "verify", "reject"]),
      ("remove", ["link", "verify", "remove", "reject"]),
      ("acknowledge", ["link", "verify", "remove", "acknowledge"]),
      ("", ["link", "verify", "remove", "acknowledge"]),
    ] {
    let observed : Array[String] = []
    let step = name => {
      observed.push(name)
      if name == failure {
        Err(name)
      } else {
        Ok(())
      }
    }
    let result = @file_seal.adopt_staging_name(
      () => step("link"),
      () => step("verify"),
      () => step("remove"),
      () => observed.push("reject"),
      () => step("acknowledge"),
    )
    assert_eq(observed, expected)
    if failure == "" {
      assert_eq(result, Ok(()))
    } else {
      assert_eq(result, Err(failure))
    }
  }
}
