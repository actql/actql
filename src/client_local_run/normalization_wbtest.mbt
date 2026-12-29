///|
test "Local normalization retains original admission compilation and material owner" {
  let input = prepared(@input.Program(program))
  let original = plan(input, "normalization-run")
  let issued = issue_local_run_normalization(original).unwrap()
  let evidence = local_run_normalization_evidence(original, issued).unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(evidence),
    "sha256:e245b445e5014e5764dab4bf1b9ddc3b3abdf821ddf75950f9bee9df29007164",
  )
  let other = plan(prepared(@input.Program(program)), "normalization-run")
  assert_eq(local_run_definition_cid(other), local_run_definition_cid(original))
  assert_true(
    local_run_normalization_evidence(other, issued) is Err(ForeignPlan),
  )
  // Equal identity does not substitute another original compilation owner.
  let mismatched : LocalRunPlan = {
    ..original,
    compilation: other.compilation,
  }
  assert_true(
    issue_local_run_normalization(mismatched) is Err(Binding(ForeignRun)),
  )
}
