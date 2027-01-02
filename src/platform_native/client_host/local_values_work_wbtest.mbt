///|
fn open_native_client_local_values_work(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  ordered_body : String?,
  finalization_quantum : Int32,
  max_finalization_rounds : Int32,
  current : () -> Bool,
  ledger~ : @resources.Ledger? = None,
  original_access~ : NativeLocalValuesOriginalAccess? = None,
  requirements~ : @local.ClientLocalRequirements? = None,
  managed~ : @local.ClientInstalledManagedRun? = None,
  decision_store~ : @publication_store.Store? = None,
  scheduled_model~ : @local.LocalScheduledModelDriver? = None,
) -> Result[NativeClientValuesWork, NativeClientValuesWorkFailure] {
  let requirements = match requirements {
    Some(original) => original
    None => {
      // Quote from the installed assets so refusal fixtures can still pass
      // malformed bodies to the work entry and test its check order.
      let assets = @host.client_local_product_assets()
      @local.prepare_source_free_local_requirements(
        prepared,
        installed_contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
      ).unwrap()
    }
  }
  let backing = match ledger {
    Some(original) => original
    None => @resources.create_ledger(requirements.maximum_limits()).unwrap()
  }
  prepare_native_client_local_values_work(
    journal,
    request,
    prepared,
    compiled,
    definition,
    installed_contracts,
    values_body,
    fragment_body,
    ordered_body,
    finalization_quantum,
    max_finalization_rounds,
    current,
    backing~,
    content=None,
    original_access~,
    requirements~,
    managed~,
    decision_store~,
    scheduled_model~,
  ).bind(prepared => {
    prepared.finish(@local.drive_local_task_execution_scope(prepared.tasks))
  })
}

///|
// The typed input must come from the real bundled contract admission. Early
// refusal cases retain invalid values below so reaching configuration still
// cannot turn their denial/foreign/unresolved/claimed-start oracles into a pass.
fn native_values_work_test_installed_contracts() -> @local.ClientInstalledSequenceContracts {
  let assets = @host.client_local_product_assets()
  @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
}

///|
// Matching Native definitions are separate from public CLI process acceptance.
test "Native Local Values profile accepts source-free original preparation" {
  let (_, prepared, _, _) = journal_test_run(
    "values-profile", "values-profile-run",
  )
  assert_true(native_client_local_values_profile_supported(prepared))
  assert_false(@resident.resident_source_compute_shape_supported(prepared))
}

///|
test "Native Local Values preserves the original demanded arithmetic failure" {
  let database = epoch_test_database("values-arithmetic-failure")
  defer database.close_checked().unwrap()
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let prepared = @host.prepare_effect_free_client_program(
    (
      #|{"version":"actql/0.1","id":"values-arithmetic","stages":[{"id":"main","inputs":{},"steps":[{"as":"input","values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":0}]}},{"from":"input","derive":{"quotient":"1 / id"},"as":"derived"}],"results":{"rows":{"from":"derived","fields":["quotient"]}}}],"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
    ),
    Json,
    preparation_environment_original().unwrap(),
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let (request, _, compiled, definition) = journal_test_prepared_run(
    prepared, "values-arithmetic-request", "values-arithmetic-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let assets = @host.client_local_product_assets()
  let failure = open_native_client_local_values_work(
    journal,
    request,
    prepared,
    compiled,
    definition,
    native_values_work_test_installed_contracts(),
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    16,
    1000,
    () => true,
  ).unwrap_err()
  assert_true(
    failure.issue
    is Execution(
      Driver(
        Configuration(
          Execution(
            Rows(_, Evaluation(0, _, { kind: Scalar(ArithmeticFailure), .. })),
          ),
        ),
      ),
    ),
  )
  assert_true(failure.close())
  assert_eq(
    original_values_terminal_failure(failure.issue).diagnostic(),
    (None, Some("evaluation.arithmetic_failure")),
  )
  assert_false(journal.claim_physical_start(request, true).unwrap())
}

///|
test "definitive scalar value refusals retain the started Values Run" {
  for
    (name, sql) in [
      ("cast", "SELECT CAST('bad' AS BOOLEAN) AS flag"),
      ("negative-offset", "SELECT [1][OFFSET(-1)] AS flag"),
      ("fractional-safe-offset", "SELECT [1][SAFE_OFFSET(0.5)] AS flag"),
    ] {
    let database = epoch_test_database("values-scalar-domain-" + name)
    defer database.close_checked().unwrap()
    initialize_native_client_run_journal(database).unwrap()
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let environment = preparation_environment_original().unwrap()
    let context = @frontend.bind_query_context(
      [],
      @environment.cid(@checked.checking_environment_wire(environment)),
    ).unwrap()
    let lowered = @frontend.lower(sql, Sql, Some(context)).unwrap()
    let prepared = @host.prepare_parsed_effect_free_client_program(
      lowered.program.unwrap(),
      environment,
      None,
      @host.client_standard_program_preparation_limits(),
    ).unwrap()
    let (request, _, compiled, definition) = journal_test_prepared_run(
      prepared,
      "values-scalar-domain-request-" + name,
      "values-scalar-domain-run-" + name,
    )
    journal.bind_run(request, prepared, compiled, definition, true).unwrap()
    |> ignore
    let assets = @host.client_local_product_assets()
    let failure = open_native_client_local_values_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      native_values_work_test_installed_contracts(),
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      16,
      1000,
      () => true,
    ).unwrap_err()
    assert_true(
      failure.issue
      is Execution(
        Driver(
          Configuration(
            Execution(
              Rows(_, Evaluation(_, _, { kind: Scalar(InvalidOperand), .. })),
            ),
          ),
        ),
      ),
    )
    guard failure.failed_start is Some(FirstValuesStart(start)) else {
      fail("The scalar value refusal must retain the original Start")
    }
    assert_eq(
      start.definition_cid,
      @publication.publication_contract_identity(definition),
    )
    assert_eq(
      original_values_terminal_failure(failure.issue).diagnostic(),
      (None, Some("evaluation.invalid_operand")),
    )
    assert_true(failure.close())
    assert_false(journal.claim_physical_start(request, true).unwrap())
  }
}

///|
test "Values terminal retains the common Graph rejection and leaves InputSet unclassified" {
  let duplicate_node : NativeClientValuesWorkIssue = Execution(
    Driver(Configuration(@connector.GraphDuplicateNodeKey)),
  )
  let duplicate_edge : NativeClientValuesWorkIssue = Execution(
    Driver(Configuration(@connector.GraphDuplicateEdgeKey)),
  )
  let unclassified : NativeClientValuesWorkIssue = Execution(
    Driver(Configuration(@connector.Execution(@execution.InputSet))),
  )
  assert_eq(
    original_values_terminal_failure(duplicate_node).diagnostic(),
    (None, Some("compute.graph_duplicate_node_key")),
  )
  assert_eq(
    original_values_terminal_failure(duplicate_edge).diagnostic(),
    (None, Some("compute.graph_duplicate_edge_key")),
  )
  assert_eq(
    original_values_terminal_failure(unclassified).diagnostic(),
    (None, None),
  )
  for
    reason in (
      [InvalidExecution, Completion(ForeignInputs), Execution(ForeignToken)] :
      Array[@execution.BoundedProviderFailure]) {
    let retained = @connector.Execution(@execution.BoundedProvider(1, reason))
    assert_true(retained.is_data_rejection())
    let execution : @local.LocalValuesExecutionIssue = Driver(
      Configuration(retained),
    )
    assert_eq(
      original_values_terminal_failure(Execution(execution)).diagnostic(),
      (None, None),
    )
    assert_true(
      file_effect_terminal_failure(
        NativeLocalDirectFileEffectIssue::Execution(execution),
      )
      is None,
    )
    assert_eq(
      native_local_effect_execution_diagnostic(execution),
      (
        "EffectHostDriver",
        "EffectHostDriver:Configuration:Execution:" + reason.diagnostic_name(),
      ),
    )
  }
}

///|
test "a Model refusal before send has a Run diagnostic without provider output" {
  let cases : Array[(NativeClientValuesWorkIssue, String, String)] = [
    (
      Execution(ModelActivationRefused),
      "ACTQL_E_UNPUBLISHED_RUN",
      "The Host refused Model activation",
    ),
    (
      Execution(ModelDispatchRefused(@local.CredentialUnavailable)),
      "ACTQL_E_CREDENTIAL_UNAVAILABLE",
      "The configured Model credential is unavailable",
    ),
    (
      Execution(ModelDispatchRefused(@local.AuthorizationRefused)),
      "ACTQL_E_DISPATCH_AUTHORIZATION_REFUSED",
      "The Host refused Model dispatch",
    ),
    (
      Execution(ModelDispatchRefused(@local.PreparationUnavailable)),
      "ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE",
      "The Model transport could not be prepared",
    ),
  ]
  for (issue, expected, message) in cases {
    let (failure_code, failure_message) = original_values_terminal_failure(
      issue,
    ).diagnostic()
    assert_eq(failure_message, Some(message))
    let run_id = "sha256:" + "a".repeat(64)
    let wire = @publication.issue_effect_free_unpublished_run_state_wire(
      run_id,
      "2026-12-25T00:00:00.000Z",
      ["answer"],
      true,
      false,
      65536,
      8192,
      64,
      observed_terminal_outcome=Some(@publication.Failed),
      failure_code~,
      failure_message~,
    ).unwrap()
    assert_true(wire.contains("\"status\":\"failed\""))
    assert_true(wire.contains("\"result_available\":false"))
    assert_true(wire.contains("\"code\":\"" + expected + "\""))
    assert_true(wire.contains("\"message\":\"" + message + "\""))
    let observation = @publication.prepare_run_state_observation(
      wire,
      run_id,
      0L,
      65536,
      8192,
      64,
      control=Some({
        revision: 5,
        cancellation_requested: false,
        physically_unstarted: false,
        pre_dispatch_failure_confirmed: false,
        physical_close_confirmed: true,
      }),
    ).unwrap()
    assert_true(observation.owner_observation(0L).physical_stop_confirmed)
  }
}

///|
test "Values terminal preserves the original memory and Capture work diagnostics" {
  let configured : NativeClientValuesWorkIssue = Execution(
    Driver(CaptureWorkRefusal(4, 100000, 7, SourceFreeInstallation)),
  )
  let acquired : NativeClientValuesWorkIssue = Execution(
    Driver(CaptureWorkRefusal(4, 100000, 7, Unspecified)),
  )
  let (work_code, work_message) = original_values_terminal_failure(configured).diagnostic()
  assert_eq(work_code, None)
  assert_true(
    work_message
    .unwrap()
    .contains(
      "requested_delta=>=8; remaining=7; policy=100000; unit=work_units; setting=native.run.source_free.max_work",
    ),
  )
  assert_eq(
    original_values_terminal_failure(acquired).diagnostic(),
    (None, None),
  )
  let refused : NativeClientValuesWorkIssue = Execution(
    Driver(
      ExecutionCapacityRefusal(
        @resources.ExecutionLimit,
        1372L,
        1152L,
        50331648L,
      ),
    ),
  )
  let (code, message) = original_values_terminal_failure(refused).diagnostic()
  assert_eq(code, Some("ACTQL_E_EXECUTION_LIMIT"))
  assert_true(
    message
    .unwrap()
    .contains(
      "dimension=execution_bytes; requested_delta=1372; remaining=1152; policy=50331648; unit=logical_bytes; setting=native.run.request_memory.execution_bytes",
    ),
  )
}

///|
test "Values terminal identifies confirmed physical quota refusals" {
  for
    (resource, cause) in [
      (@resources.PlanningLimit, "planning_limit"),
      (@resources.AttemptLimit, "attempt_limit"),
      (@resources.HoldingLimit, "holding_limit"),
      (@resources.TransferLimit, "transfer_limit"),
    ] {
    for
      issue in [
        @local_driver.LocalDispatchIssue::Execution(Physical(resource)),
        ExecutionCapacityRefusal(resource, 2L, 1L, 1L),
      ] {
      assert_eq(
        original_values_terminal_failure(Execution(Driver(issue))).diagnostic(),
        (
          Some("ACTQL_E_EXECUTION_LIMIT"),
          Some("Run ended before publication: cause=resource." + cause + "."),
        ),
      )
    }
  }
  assert_eq(
    original_values_terminal_failure(
      Execution(Driver(Execution(Physical(@resources.ForeignOwner)))),
    ).diagnostic(),
    (None, None),
  )
  let result_capacity : NativeOriginalValuesPublicationPreparationIssue = Prepare(
    Publication(Prepare(Output(0, Store(Database(CapacityExceeded))))),
  )
  let failure = original_publication_capacity_failure(
    Preparation(result_capacity),
  )
  assert_true(failure is Some(ResultStoreCapacityExceeded))
  assert_eq(
    failure.unwrap().diagnostic(),
    (None, Some("Result publication exceeded the Store capacity.")),
  )
  assert_true(
    original_publication_capacity_failure(
      Preparation(
        Prepare(Publication(Prepare(Output(0, Store(CleanupPending))))),
      ),
    )
    is None,
  )
}

///|
test "Pure Result publication keeps the original refusal across Values and acquired inputs" {
  let compare = (
    primary : @native_publication.NativeCapturedRunPublicationPrimaryIssue,
    message : String,
  ) => {
    let cases : Array[
      @native_publication.NativeCapturedRunPublicationPreparationIssue,
    ] = [
      Prepare(primary),
      PrepareCleanup(primary, [
        { result: 0, issue: CleanupPending, return_writer: Some(() => false), },
      ]),
    ]
    for captured in cases {
      let issues : Array[NativeLocalValuesExecutionPublicationIssue] = [
        Preparation(Prepare(Publication(captured))),
        SourceSave(Prepare(CapturedPublication(captured))),
        TerminalContent(TerminalContentPublication(captured)),
        SourceWork(ModelContent(TerminalContentPublication(captured))),
      ]
      for issue in issues {
        let failure = original_publication_capacity_failure(issue)
        assert_eq(issue.pending_writer(), captured is PrepareCleanup(_, _))
        if captured is Prepare(_) {
          guard failure is Some(ValuesCapacityExceeded(actual)) else {
            fail("missing capacity refusal")
          }
          assert_eq(actual, message)
        } else {
          assert_true(failure is None)
        }
      }
    }
  }
  for
    (dimension, name) in [
      (@resources.RetentionLimit, "retained_bytes"),
      (@resources.ExecutionLimit, "execution_bytes"),
    ] {
    let capacity_issue : @local.ClientClosedValuesPreparationIssue = PublicationCapacityExceeded({
        dimension,
        requested: 31L,
        available: 30L,
        limit: 100L,
      },
    )
    let capacity_message = "Publication capacity exceeded: \{name} limit (requested 31 additional bytes, 30 bytes available, limit 100 bytes)"
    compare(Output(0, Preparation(capacity_issue)), capacity_message)
    compare(Assembly(Preparation(capacity_issue)), capacity_message)
    let setup : Array[NativeLocalValuesExecutionPublicationIssue] = [
      Preparation(Prepare(Preparation(capacity_issue))),
      SourceSave(Prepare(Work(Preparation(capacity_issue)))),
      SourceSave(Prepare(Work(LocalExport(Preparation(capacity_issue))))),
    ]
    for issue in setup {
      guard original_publication_capacity_failure(issue)
        is Some(ValuesCapacityExceeded(message)) else {
        fail("missing publication constructor refusal")
      }
      assert_eq(message, capacity_message)
    }
  }
  compare(
    Output(0, ResultByteLimit({ requested: 31, available: 30, limit: 100, })),
    "Result publication exceeded its byte limit of 100; requested 31 with 30 available.",
  )
  let capture : Array[NativeLocalValuesExecutionPublicationIssue] = [
    Preparation(Prepare(Work(Export(Export(Output(Admission(CaptureLimit))))))),
    SourceSave(
      Prepare(Work(LocalExport(Export(Output(Admission(CaptureLimit)))))),
    ),
  ]
  for issue in capture {
    assert_true(
      original_publication_capacity_failure(issue)
      is Some(
        ValuesCapacityExceeded(
          "Result publication exceeded the captured output capacity.",
        ),
      ),
    )
  }
  let cancelled : Array[NativeLocalValuesExecutionPublicationIssue] = [
    Preparation(Prepare(Publication(Prepare(Output(0, SaveCancelled))))),
    SourceSave(Prepare(CapturedPublication(Prepare(Output(0, SaveCancelled))))),
  ]
  for issue in cancelled {
    assert_true(issue.cancelled_save())
    assert_true(original_publication_capacity_failure(issue) is None)
  }
  let unknown : Array[NativeLocalValuesExecutionPublicationIssue] = [
    Preparation(
      Prepare(Publication(Prepare(Assembly(Preparation(ForeignOriginal))))),
    ),
    SourceSave(
      Prepare(
        CapturedPublication(Prepare(Assembly(Preparation(ForeignOriginal)))),
      ),
    ),
    Commit(Store(Database(CapacityExceeded))),
    CancelledTerminal(Journal(AuthorizationDenied)),
  ]
  for issue in unknown {
    assert_true(original_publication_capacity_failure(issue) is None)
  }
}

///|
test "File Result capacity closes only a confirmed preparation refusal" {
  assert_true(
    original_publication_capacity_failure(
      SourceWork(InstalledRun(Resource(Resource(ExecutionLimit)))),
    )
    is Some(ValuesCapacityExceeded(_)),
  )
  assert_true(
    original_publication_capacity_failure(
      SourceWork(InstalledRun(Resource(Resource(ForeignOwner)))),
    )
    is None,
  )
  for
    dimension in (
      [@resources.ExecutionLimit, @resources.RetentionLimit] :
      Array[@resources.LedgerIssue]) {
    assert_true(
      original_publication_capacity_failure(
        TerminalContent(TerminalContentPlan(Ledger(dimension))),
      )
      is Some(ValuesCapacityExceeded(_)),
    )
    assert_eq(
      original_publication_capacity_failure(
        SourceWork(
          ModelContent(TerminalContentPlan(Resource(Resource(dimension)))),
        ),
      ).map(failure => failure.diagnostic()),
      original_publication_capacity_failure(
        TerminalContent(TerminalContentPlan(Ledger(dimension))),
      ).map(failure => failure.diagnostic()),
    )
  }
  for
    issue in (
      [
        TerminalContentPlan(Ledger(ForeignOwner)),
        TerminalContentPlan(CleanupPending),
        TerminalContentCurrent,
      ] : Array[NativeTerminalContentIssue]) {
    assert_true(
      original_publication_capacity_failure(TerminalContent(issue)) is None,
    )
  }
  let capacity : @native_publication.NativeCapturedRunPublicationPrimaryIssue = Output(
    0,
    Store(Database(CapacityExceeded)),
  )
  assert_true(
    original_publication_capacity_failure(
      SourceSave(Prepare(CapturedPublication(Prepare(capacity)))),
    )
    is Some(ResultStoreCapacityExceeded),
  )
  assert_true(
    original_publication_capacity_failure(
      Preparation(Prepare(Publication(Prepare(capacity)))),
    )
    is Some(ResultStoreCapacityExceeded),
  )
  assert_true(
    original_publication_capacity_failure(
      SourceSave(
        Prepare(
          CapturedPublication(
            PrepareCleanup(capacity, [
              {
                result: 0,
                issue: CleanupPending,
                return_writer: Some(() => false),
              },
            ]),
          ),
        ),
      ),
    )
    is None,
  )
  assert_true(
    original_publication_capacity_failure(
      Preparation(
        Prepare(
          Publication(Prepare(Output(0, Store(Filesystem(CapacityExceeded))))),
        ),
      ),
    )
    is Some(ResultStoreCapacityExceeded),
  )
  assert_true(
    original_publication_capacity_failure(
      Preparation(
        Prepare(
          Publication(
            Prepare(
              Output(
                0,
                Store(OperationCleanup(None, Filesystem(CapacityExceeded))),
              ),
            ),
          ),
        ),
      ),
    )
    is None,
  )
  assert_true(original_publication_capacity_failure(CancelUnconfirmed) is None)
  assert_true(
    original_publication_capacity_failure(Commit(CommitFenceUnavailable))
    is None,
  )
}

///|
test "Native Local Values returns the original failed start at the scalar work boundary" {
  // VALUES is the largest operation for this fixture. Preparing its output
  // validates both "values_0" IDs, compares them, scans the "id" field, and
  // seals the port. Then VALUES charges the name, six transitions per
  // scalar row, and the final output. Handoffs belong to the other operations.
  let output_preparation = 3 * ("values_0".length() + 1) +
    ("id".length() + 1) +
    1
  let exact_work = output_preparation + 1 + 3 * 6 + 1
  for max_work in [exact_work - 1, exact_work] {
    let database = epoch_test_database("values-input-limit-\{max_work}")
    defer database.close_checked().unwrap()
    initialize_native_client_run_journal(database).unwrap()
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let prepared = @host.prepare_effect_free_client_program(
      (
        #|{"version":"actql/0.1","id":"values-input-limit","stages":[{"id":"source","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":3},{"id":1},{"id":2}]},"as":"seed"},{"filter":"true","as":"kept"},{"select":["id"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"source","result":"out"}}}}
      ),
      Json,
      preparation_environment_original().unwrap(),
      None,
      @host.client_standard_program_preparation_limits(),
    ).unwrap()
    let (request, _, compiled, definition) = journal_test_prepared_run(
      prepared, "values-input-limit-request", "values-input-limit-run",
    )
    journal.bind_run(request, prepared, compiled, definition, true).unwrap()
    |> ignore
    let assets = @host.client_local_product_assets()
    let installed = native_values_work_test_installed_contracts()
    let requirements = @local.prepare_source_free_runtime_requirements_result(
      prepared,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      source_free_max_work=Some(max_work),
    ).unwrap()
    let opened = open_native_client_local_values_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      16,
      1000,
      () => true,
      requirements=Some(requirements),
    )
    if max_work == exact_work {
      let work = opened.unwrap()
      assert_true(work.close())
      guard journal.lookup(request, true) is Ok(Retained(record)) else {
        fail("Original Run lost")
      }
      assert_true(record.physical_start_claimed)
      continue
    }
    let failure = opened.unwrap_err()
    assert_true(
      failure.issue is Execution(Driver(Configuration(Execution(InputLimit)))),
    )
    guard failure.failed_start is Some(FirstValuesStart(start)) else {
      fail("the input limit must retain the original Start")
    }
    assert_eq(
      start.definition_cid,
      @publication.publication_contract_identity(definition),
    )
    assert_true(failure.close())
    assert_eq(
      original_values_terminal_failure(failure.issue).diagnostic(),
      (None, Some("sequence.input_limit")),
    )
    assert_false(journal.claim_physical_start(request, true).unwrap())
  }
}

///|
test "Native Local Values work rejects current denial before binding any Run" {
  let database = epoch_test_database("values-denied-before-bind")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "values-denied", "values-denied-run",
  )
  let failure = open_native_client_local_values_work(
    journal,
    request,
    prepared,
    compiled,
    definition,
    native_values_work_test_installed_contracts(),
    "{}",
    None,
    None,
    16,
    1000,
    () => false,
  ).unwrap_err()
  assert_true(
    native_client_values_work_failure_issue(failure) is AuthorizationDenied,
  )
  assert_true(journal.lookup(request, true) is Ok(UnresolvedHistory))
  assert_true(failure.close())
  assert_true(failure.close())
  database.close_checked().unwrap()
}

///|
test "Native Local Values work rejects foreign original Run before configuration or start" {
  let database = epoch_test_database("values-foreign-original")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "values-original", "values-original-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  let (_, _, _, foreign) = journal_test_run("values-original", "other-run")
  let failure = open_native_client_local_values_work(
    journal,
    request,
    prepared,
    compiled,
    foreign,
    native_values_work_test_installed_contracts(),
    "{}",
    None,
    None,
    16,
    1000,
    () => true,
  ).unwrap_err()
  assert_true(
    native_client_values_work_failure_issue(failure) is Journal(ForeignRun),
  )
  guard journal.lookup(request, true) is Ok(Retained(record)) else {
    fail("Original Run lost")
  }
  assert_eq(
    @publication.publication_contract_identity(record.definition),
    @publication.publication_contract_identity(definition),
  )
  assert_false(record.physical_start_claimed)
  assert_true(failure.close())
  database.close_checked().unwrap()
}

///|
test "Native Local Values work never fills unresolved original Run history" {
  let database = epoch_test_database("values-unresolved-original")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "values-unresolved", "values-unresolved-run",
  )
  let failure = open_native_client_local_values_work(
    journal,
    request,
    prepared,
    compiled,
    definition,
    native_values_work_test_installed_contracts(),
    "{}",
    None,
    None,
    16,
    1000,
    () => true,
  ).unwrap_err()
  assert_true(
    native_client_values_work_failure_issue(failure)
    is Start(NeedsOriginalReconciliation),
  )
  assert_true(journal.lookup(request, true) is Ok(UnresolvedHistory))
  assert_true(failure.close())
  database.close_checked().unwrap()
}

///|
test "Native Local Values work never repeats a previously claimed physical start" {
  let database = epoch_test_database("values-claimed-original")
  initialize_native_client_run_journal(database).unwrap()
  let journal = open_native_client_run_journal(database, 8).unwrap()
  let (request, prepared, compiled, definition) = journal_test_run(
    "values-claimed", "values-claimed-run",
  )
  journal.bind_run(request, prepared, compiled, definition, true).unwrap()
  |> ignore
  claim_native_client_retained_work_first_start(journal, request, () => true).unwrap()
  |> ignore
  let failure = open_native_client_local_values_work(
    journal,
    request,
    prepared,
    compiled,
    definition,
    native_values_work_test_installed_contracts(),
    "{}",
    None,
    None,
    16,
    1000,
    () => true,
  ).unwrap_err()
  assert_true(
    native_client_values_work_failure_issue(failure)
    is Start(NeedsOriginalReconciliation),
  )
  assert_true(failure.close())
  guard journal.lookup(request, true) is Ok(Retained(record)) else {
    fail("Original start lost")
  }
  assert_true(record.physical_start_claimed)
  assert_false(journal.claim_physical_start(request, true).unwrap())
  database.close_checked().unwrap()
}

///|
test "Native Local Values uses current submit authority without borrowing Source read" {
  for (submit, expected) in [(true, true), (false, false)] {
    let (host, release) = local_source_authority_fixture(
      "values-authority-" + submit.to_string(),
      submit,
      false,
    )
    defer release()
    let crypto = epoch_test_crypto()
    let scope = host.authority_scope_cid("operator", "cli", crypto).unwrap()
    let (request, _, _, _) = journal_test_run(
      "values-account",
      "values-account-run",
      scope~,
    )
    assert_eq(
      native_local_policy_authority(
        host,
        crypto,
        "operator",
        "cli",
        request,
        None,
      )
      is Ok(_),
      expected,
    )
    host.close().unwrap()
    assert_true(
      native_local_policy_authority(
        host,
        crypto,
        "operator",
        "cli",
        request,
        None,
      )
      is Err(_),
    )
  }
}

///|
test "Native Local Values retains the supplied Ledger and never replaces an exhausted one" {
  // Ledger limits below are nominal Resource test fixtures, not physical Native
  // funding or an installed command profile. The Journal is the real fixture.
  let assets = @host.client_local_product_assets()
  let installed = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  for supplied in [false, true] {
    let suffix = supplied.to_string()
    let database = epoch_test_database("values-supplied-ledger-" + suffix)
    initialize_native_client_run_journal(database).unwrap()
    let journal = open_native_client_run_journal(database, 8).unwrap()
    let (request, prepared, compiled, definition) = journal_test_run(
      "values-supplied-" + suffix,
      "values-supplied-run-" + suffix,
    )
    journal.bind_run(request, prepared, compiled, definition, true).unwrap()
    |> ignore
    let quoted = @local.prepare_source_free_local_requirements(
        prepared,
        installed,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
      )
      .unwrap()
      .maximum_limits()
    let limits = if supplied {
      quoted
    } else {
      {
        planning_work: 0,
        attempts: 0,
        holdings: 0,
        transfer_bytes: 0L,
        retained_bytes: 0L,
        execution_bytes: 0L,
      }
    }
    let ledger = @resources.create_ledger(limits).unwrap()
    let before = @resources.ledger_usage(ledger)
    let work = open_native_client_local_values_work(
      journal,
      request,
      prepared,
      compiled,
      definition,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      16,
      1000,
      () => true,
      ledger=Some(ledger),
    )
    if supplied {
      let work = work.unwrap()
      assert_true(
        physical_equal(@strategy.captured_dag_ledger(work.run), ledger),
      )
      assert_true(work.close())
      guard journal.lookup(request, true) is Ok(Retained(record)) else {
        fail("Original Run lost")
      }
      assert_true(record.physical_start_claimed)
    } else {
      let failure = work.unwrap_err()
      assert_true(
        native_client_values_work_failure_issue(failure) is Configuration,
      )
      assert_eq(@resources.ledger_usage(ledger), before)
      guard journal.lookup(request, true) is Ok(Retained(record)) else {
        fail("Original Run lost")
      }
      assert_false(record.physical_start_claimed)
      assert_true(failure.close())
    }
    database.close_checked().unwrap()
  }
}

///|
test "Values confirms typed JOIN, array and Model item limits while preserving uncertain ownership failures" {
  let open_issue = original_managed_model_open_issue(
    Model(@infer.Input(@local.Mapping(@execution.ItemLimit))),
  )
  assert_true(
    model_fixed_compute_issue(open_issue) is @connector.ModelItemLimit,
  )
  let unrelated = original_managed_model_open_issue(
    Model(@infer.Input(@local.UnsupportedProgram)),
  )
  assert_true(
    model_fixed_compute_issue(unrelated) is @connector.ComputeUnsupported,
  )
  assert_true(
    original_managed_model_open_issue(ForeignOriginal) is @infer.InvalidAdvance,
  )
  for
    cause in [
      @connector.Execution(
        @execution.Rows(0, JoinInputRowsLimit(actual=1001, limit=1000)),
      ),
      @connector.Execution(
        @execution.Rows(0, AggregateArrayItemsLimit(actual=1001L, limit=1000L)),
      ),
      @connector.ModelItemLimit,
      @connector.ModelRetentionLimit,
      @connector.ModelExecutionLimit,
    ] {
    for
      driver in [
        @local_driver.LocalDispatchIssue::Configuration(cause),
        Execution(@strategy.Compute(cause)),
      ] {
      let terminal = original_values_terminal_failure(Execution(Driver(driver)))
      assert_true(terminal is ValuesCapacityExceeded(_))
      assert_eq(terminal.diagnostic().0, Some("ACTQL_E_EXECUTION_LIMIT"))
    }
  }
  assert_true(
    original_values_terminal_failure(Execution(Fenced))
    is UnclassifiedValuesFailure,
  )
  assert_true(
    original_values_terminal_failure(
      Execution(Driver(Configuration(ComputeUnsupported))),
    )
    is UnclassifiedValuesFailure,
  )
  for
    driver in [
      @local_driver.LocalDispatchIssue::Configuration(
        Execution(Rows(0, OwnerMismatch)),
      ),
      Execution(@strategy.Compute(Execution(Rows(0, OwnerMismatch)))),
    ] {
    assert_true(
      original_values_terminal_failure(Execution(Driver(driver)))
      is UnclassifiedValuesFailure,
    )
  }
}
