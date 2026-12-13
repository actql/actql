///|
fn record_seal_steps(
  calls : Array[String],
  failure : String,
) -> @file_seal.FileSealSteps[String] {
  let step = name => {
    calls.push(name)
    if name == failure {
      Err(failure)
    } else {
      Ok(())
    }
  }
  {
    sync_staging: () => step("sync staging"),
    check_staging_generation: () => step("check staging"),
    close_staging: () => step("close staging"),
    link_final_exclusive: () => step("link final"),
    check_final_generation: () => step("check final"),
    remove_owned_staging: () => step("remove staging"),
    sync_parent: () => step("sync parent"),
    recheck_final_generation: () => step("recheck final"),
  }
}

///|
let fresh_seal : @file_seal.FileSealProgress = {
  staging_open: true,
  staging_present: true,
  final_present: false,
}

///|
test "seal confirms the generation before staging removal and again after parent sync" {
  let calls : Array[String] = []
  let result = @file_seal.seal_admitted_file(
    fresh_seal,
    () => "staging unavailable",
    record_seal_steps(calls, ""),
  )
  assert_true(result is Ok(_))
  assert_eq(calls, [
    "sync staging", "check staging", "close staging", "link final", "check final",
    "remove staging", "sync parent", "recheck final",
  ])
}

///|
test "every seal failure stops at its original step" {
  let order = [
    "sync staging", "check staging", "close staging", "link final", "check final",
    "remove staging", "sync parent", "recheck final",
  ]
  for index, failure in order {
    let calls : Array[String] = []
    let result = @file_seal.seal_admitted_file(
      fresh_seal,
      () => "staging unavailable",
      record_seal_steps(calls, failure),
    )
    assert_eq(result, Err(failure))
    assert_eq(calls, order[:index + 1].to_owned())
  }
}

///|
test "seal resumes after a link or parent sync failure using the retained progress" {
  let calls : Array[String] = []
  let closed = { ..fresh_seal, staging_open: false, }
  let result = @file_seal.seal_admitted_file(
    closed,
    () => "staging unavailable",
    record_seal_steps(calls, "link final"),
  )
  assert_eq(result, Err("link final"))
  assert_eq(calls, ["link final"])

  calls.clear()
  let linked = { ..closed, final_present: true, }
  let result = @file_seal.seal_admitted_file(
    linked,
    () => "staging unavailable",
    record_seal_steps(calls, "sync parent"),
  )
  assert_eq(result, Err("sync parent"))
  assert_eq(calls, ["check final", "remove staging", "sync parent"])

  calls.clear()
  let staging_removed = { ..linked, staging_present: false, }
  let result = @file_seal.seal_admitted_file(
    staging_removed,
    () => "staging unavailable",
    record_seal_steps(calls, ""),
  )
  assert_true(result is Ok(_))
  assert_eq(calls, ["check final", "sync parent", "recheck final"])
}

///|
test "seal refuses to link when neither staging nor an acknowledged final name remains" {
  let calls : Array[String] = []
  let progress = { ..fresh_seal, staging_open: false, staging_present: false, }
  let result = @file_seal.seal_admitted_file(
    progress,
    () => "staging unavailable",
    record_seal_steps(calls, ""),
  )
  assert_eq(result, Err("staging unavailable"))
  assert_eq(calls, [])
}
