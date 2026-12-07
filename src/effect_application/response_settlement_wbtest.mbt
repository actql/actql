///|
test "Effect confirmation reads evidence only from a provider response" {
  assert_false(
    effect_response_needs_confirmation(TerminalResponse, () => {
      abort("terminal evidence was inspected")
    }),
  )
  assert_false(
    effect_response_needs_confirmation(ProviderResponse, () => false),
  )
  assert_true(effect_response_needs_confirmation(ProviderResponse, () => true))
}

///|
test "Effect recovery commits a recorded outcome before considering a new projection" {
  let never_commit = () => abort("missing outcome was committed")
  let project = () => Ok("original response")
  let absent : Result[EffectRecoveredProjection[String], String] = recover_effect_response_projection(
    false,
    () => abort("outcome read without confirmation"),
    never_commit,
    project,
  )
  assert_true(absent is Ok(Reprojected("original response")))
  let missing : Result[EffectRecoveredProjection[String], String] = recover_effect_response_projection(
    true,
    () => false,
    never_commit,
    project,
  )
  assert_true(missing is Ok(Reprojected("original response")))
  let never_project = () => abort("recorded outcome was projected again")
  let commits = Ref(0)
  let retained : Result[EffectRecoveredProjection[String], String] = recover_effect_response_projection(
    true,
    () => true,
    () => {
      commits.val += 1
      Ok(())
    },
    never_project,
  )
  assert_true(retained is Ok(RetainedOutcome))
  assert_eq(commits.val, 1)
  let failed : Result[EffectRecoveredProjection[String], String] = recover_effect_response_projection(
    true,
    () => true,
    () => Err("original commit failure"),
    never_project,
  )
  assert_true(failed is Err("original commit failure"))
}

///|
test "unverified Effect response does not read or settle an outcome" {
  let state = () => abort("unverified provider outcome")
  let record = () => abort("unverified outcome recorded")
  let commit = () => abort("unverified outcome committed")
  let result : Result[(Unit, Unit)?, EffectResponseSettlementIssue[Unit]] = settle_effect_response(
    ProviderResponse,
    state,
    record,
    commit,
  )
  assert_true(result is Ok(None))
}

///|
test "terminal Effect response records a receipt before committing its transition" {
  let calls : Array[String] = []
  let record = () => {
    calls.push("record")
    Ok("receipt")
  }
  let commit = () => {
    calls.push("commit")
    Ok("transition")
  }
  let result : Result[(String, String)?, EffectResponseSettlementIssue[String]] = settle_effect_response(
    TerminalResponse,
    () => Some(Applied),
    record,
    commit,
  )
  assert_true(result is Ok(Some(("receipt", "transition"))))
  assert_eq(calls, ["record", "commit"])
}

///|
test "invalid or failed Effect outcome recording cannot commit a transition" {
  let commit = () => abort("outcome committed without a receipt")
  let invalid : Result[(Unit, Unit)?, EffectResponseSettlementIssue[String]] = settle_effect_response(
    TerminalResponse,
    () => Some(Unknown),
    () => abort("invalid outcome was recorded"),
    commit,
  )
  assert_true(invalid is Err(InvalidOutcome))
  let refused : Result[(Unit, Unit)?, EffectResponseSettlementIssue[String]] = settle_effect_response(
    TerminalResponse,
    () => Some(Failed),
    () => Err("original store failure"),
    commit,
  )
  assert_true(refused is Err(Store("original store failure")))
}
