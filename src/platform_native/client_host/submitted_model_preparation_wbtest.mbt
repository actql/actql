///|
test "The checked Model outcome precedes an unavailable physical Source without admitting the Source" {
  let missing : Result[
    NativeLocalInstalledPureInputs,
    NativeLocalInstalledPureInputsIssue,
  ] = Err(ModelSourceUnavailable(OperatorRoute))
  let mut preparations = 0
  let success : Result[
    (NativeLocalInstalledPureInputs, Unit?),
    NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
  ] = prepare_native_local_pure_submission(missing, (route, source) => {
    assert_true(route is OperatorRoute)
    assert_true(source is Err(ModelSourceUnavailable(OperatorRoute)))
    preparations += 1
    Ok(())
  })
  assert_true(
    success is Err(InputsRefused(ModelSourceUnavailable(OperatorRoute))),
  )
  assert_eq(preparations, 1)

  let refused : Result[
    (NativeLocalInstalledPureInputs, Unit?),
    NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
  ] = prepare_native_local_pure_submission(missing, (route, source) => {
    assert_true(route is OperatorRoute)
    assert_true(source is Err(ModelSourceUnavailable(OperatorRoute)))
    preparations += 1
    Err(NativeClientModelHttpIssue::ExecutionNotSelected)
  })
  assert_true(
    refused is Err(ModelPreparationFailed(ExecutionNotSelected, None)),
  )
  assert_eq(preparations, 2)

  let selected : NativeLocalInstalledPureInputs = Model(OperatorRoute, None)
  let interrupted : Result[
    (NativeLocalInstalledPureInputs, Unit?),
    NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
  ] = prepare_native_local_pure_submission(Ok(selected), (_, _) => {
    Err(NativeClientModelHttpIssue::ForeignOriginal)
  })
  assert_true(
    interrupted
    is Err(
      ModelPreparationFailed(ForeignOriginal, Some(Model(OperatorRoute, None))),
    ),
  )

  let uninstalled : Result[
    (NativeLocalInstalledPureInputs, Unit?),
    NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
  ] = prepare_native_local_pure_submission(
    Err(NativeLocalInstalledPureInputsIssue::ModelUnavailable),
    (_, _) => {
      preparations += 1
      Ok(())
    },
  )
  assert_true(uninstalled is Err(InputsRefused(ModelUnavailable)))
  assert_eq(preparations, 2)
}
