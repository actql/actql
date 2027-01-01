///|
test "only confirmed Lookup registration absence refuses a fresh Model submission" {
  let mut model_preparations = 0
  let prepare = (_, _) => {
    model_preparations += 1
    Err(NativeClientModelHttpIssue::ForeignOriginal)
  }
  let submit = (issue, approved) => {
    let outcome : Result[
      (NativeLocalInstalledPureInputs, Unit?),
      NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
    ] = prepare_native_local_pure_submission(
      Err(issue),
      prepare,
      cause => cause.preparation_refusal_problem(),
      approved~,
    )
    outcome
  }
  guard submit(KeyedSourceNotInstalled, false)
    is Err(ConfirmedInputRefusal(problem)) else {
    fail("expected a confirmed refusal before admission")
  }
  assert_eq(problem, ("ClientProgramUnsupported", "implementation_limit"))
  assert_true(
    submit(KeyedSourceNotInstalled, true)
    is Err(InputsRefused(KeyedSourceNotInstalled)),
  )
  assert_eq(model_preparations, 0)
  assert_true(
    submit(ModelSourceUnavailable(OperatorRoute), false)
    is Err(ModelPreparation(BeforeAdmission(ForeignOriginal))),
  )
  assert_eq(model_preparations, 1)
}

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
  ] = prepare_native_local_pure_submission(
    missing,
    (route, source) => {
      assert_true(route is OperatorRoute)
      assert_true(source is Err(ModelSourceUnavailable(OperatorRoute)))
      preparations += 1
      Ok(())
    },
    issue => issue.preparation_refusal_problem(),
    approved=false,
  )
  assert_true(
    success is Err(InputsRefused(ModelSourceUnavailable(OperatorRoute))),
  )
  assert_eq(preparations, 1)

  let refused : Result[
    (NativeLocalInstalledPureInputs, Unit?),
    NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
  ] = prepare_native_local_pure_submission(
    missing,
    (route, source) => {
      assert_true(route is OperatorRoute)
      assert_true(source is Err(ModelSourceUnavailable(OperatorRoute)))
      preparations += 1
      Err(NativeClientModelHttpIssue::ExecutionNotSelected)
    },
    issue => issue.preparation_refusal_problem(),
    approved=false,
  )
  assert_true(
    refused is Err(ModelPreparation(ConfirmedRefusal(ExecutionNotSelected, _))),
  )
  assert_eq(preparations, 2)

  let selected : NativeLocalInstalledPureInputs = Model(OperatorRoute, None)
  let interrupted : Result[
    (NativeLocalInstalledPureInputs, Unit?),
    NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
  ] = prepare_native_local_pure_submission(
    Ok(selected),
    (_, _) => Err(NativeClientModelHttpIssue::ForeignOriginal),
    issue => issue.preparation_refusal_problem(),
    approved=false,
  )
  assert_true(
    interrupted is Err(ModelPreparation(BeforeAdmission(ForeignOriginal))),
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
    issue => issue.preparation_refusal_problem(),
    approved=false,
  )
  assert_true(uninstalled is Err(InputsRefused(ModelUnavailable)))
  assert_eq(preparations, 2)
}

///|
test "Model preparation disposition does not vary with Source availability" {
  let inputs : Array[
    Result[NativeLocalInstalledPureInputs, NativeLocalInstalledPureInputsIssue],
  ] = [
    Ok(Model(OperatorRoute, None)),
    Err(ModelSourceUnavailable(OperatorRoute)),
  ]
  for input in inputs {
    let mut preparations = 0
    let prepare = (_, _) => {
      preparations += 1
      Err(NativeClientModelHttpIssue::ForeignOriginal)
    }
    let stopped : Result[
      (NativeLocalInstalledPureInputs, Unit?),
      NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
    ] = prepare_native_local_pure_submission(
      input,
      prepare,
      issue => issue.preparation_refusal_problem(),
      approved=false,
    )
    assert_true(
      stopped is Err(ModelPreparation(BeforeAdmission(ForeignOriginal))),
    )
    assert_eq(preparations, 1)

    let refuse = (_, _) => Err(NativeClientModelHttpIssue::ExecutionNotSelected)
    let fresh : Result[
      (NativeLocalInstalledPureInputs, Unit?),
      NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
    ] = prepare_native_local_pure_submission(
      input,
      refuse,
      issue => issue.preparation_refusal_problem(),
      approved=false,
    )
    assert_true(
      fresh
      is Err(
        ModelPreparation(
          ConfirmedRefusal(
            ExecutionNotSelected,
            ("ClientProgramUnsupported", _),
          ),
        ),
      ),
    )

    let approved : Result[
      (NativeLocalInstalledPureInputs, Unit?),
      NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
    ] = prepare_native_local_pure_submission(
      input,
      refuse,
      issue => issue.preparation_refusal_problem(),
      approved=true,
    )
    assert_true(
      approved is Err(ModelPreparation(BeforeAdmission(ExecutionNotSelected))),
    )
  }
}

///|
test "Model preparation refuses the same proven egress failure with or without STORE" {
  for
    issue in [
      NativeClientModelHttpIssue::Egress(UnknownClassification),
      Egress(ClassificationDenied),
      Egress(MissingObservation),
      RawPolicy(ForeignPolicy),
      ForeignOriginal,
    ] {
    let pure : Result[
      (NativeLocalInstalledPureInputs, Unit?),
      NativeLocalPurePreparationIssue[NativeClientModelHttpIssue],
    ] = prepare_native_local_pure_submission(
      Ok(Model(OperatorRoute, None)),
      (_, _) => Err(issue),
      issue => issue.preparation_refusal_problem(),
      approved=false,
    )
    let problem = match pure {
      Err(ModelPreparation(ConfirmedRefusal(_, problem))) => Some(problem)
      _ => None
    }
    let effect = NativeLocalEffectCompilationIssue::EffectModelPreparation(
      Selection(ModelHttpInstallation(issue)),
    )
    assert_eq(effect.submission_refusal(), problem)
    match issue {
      Egress(UnknownClassification) =>
        assert_eq(
          problem,
          Some(("ACTQL_E_EGRESS_PROVENANCE_UNKNOWN", "operation_failed")),
        )
      Egress(ClassificationDenied) =>
        assert_eq(
          problem,
          Some(("ACTQL_E_EGRESS_POLICY_DENIED", "operation_failed")),
        )
      RawPolicy(ForeignPolicy) =>
        assert_eq(
          problem,
          Some(("ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE", "operation_failed")),
        )
      _ => assert_eq(problem, None)
    }
  }
}

///|
test "Work preparation settles only definite capacity refusals" {
  let definite : Array[NativeClientMockModelIssue] = [
    Original(ConfigurationLimit),
    Transport(Original(OriginalResources(Read(Read(Resource(ExecutionLimit)))))),
  ]
  for issue in definite {
    assert_true(
      issue.unstarted_work_refusal() is Some(("ACTQL_E_EXECUTION_LIMIT", _)),
    )
  }
  let unresolved : Array[NativeClientMockModelIssue] = [
    ForeignOriginal,
    Original(TransactionUnknown),
    Original(Journal(AuthorizationDenied)),
    Transport(Original(OriginalResourceScopePending)),
    Transport(Original(OriginalResources(Read(Read(Resource(InvalidCharge)))))),
  ]
  for issue in unresolved {
    assert_true(issue.unstarted_work_refusal() is None)
  }
}
