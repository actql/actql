///|
#cfg(target="js")
fn open_conformance_journal(
  path : String,
  opening : NativeLocalAdoptionRootOpening,
  root : @filesystem.Root,
  connection : String,
  resource : String,
  additional~ : Array[String] = [],
  principal~ : String = "operator",
  read_outcome~ : String = "allow",
  configuration_files~ : Array[String] = [],
) -> (NativeLocalJournalCapture, () -> Unit, @checked.CheckEnvironment) raise {
  let resources = ["files", resource, ..additional]
  resources.sort_by(@canonical_value.compare_utf16)
  let names = Json::array(resources.map(Json::string)).stringify()
  let account =
    $|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[{"entry_id":"read","outcome":"\{read_outcome}","principal":{"any_of":["\{principal}"]},"connection":{"any_of":["\{connection}"]},"resource":{"any_of":\{names}},"operation":{"any_of":["read"]},"exclusions":[]},{"entry_id":"submit","outcome":"allow","principal":{"any_of":["\{principal}"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["submit"]},"exclusions":[]}]}
  local_adoption_write(root, "account.json", @utf8.encode(account)).unwrap()
  |> ignore
  root.close().unwrap()
  let wire = @host.client_local_product_assets().environment
  guard @json.parse(wire) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("missing environment")
  }
  let base = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let (journal, close) = open_fixed_account_test_journal(
    path,
    "account.json",
    @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap(),
    opening,
    configuration_files~,
    request_preparation=@local.client_local_preparation_initial_limits(
      @local.client_local_resource_policy(),
    ).unwrap(),
  )
  (journal, close, base)
}

///|
#cfg(target="js")
async fn check_installed_acquisition(
  journal : NativeLocalJournalCapture,
  site : NativeLocalSiteSources,
  source : String,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  table : String,
  queries~ : Array[(String, Array[String], Bool)]? = None,
  input_format~ : String = "sql",
  score_type~ : String = "int64",
  nullable~ : Bool = true,
  whole~ : Bool = false,
  check_positive~ : () -> Unit raise = () => (),
  check_short~ : (NativeClientSourceWorkIssue, NativeLocalSourceReadFailure?) -> Bool = (
    issue,
    _,
  ) => issue is SiteReadFailure(FileReadLimit(TransferLimit)),
) -> Unit {
  let profile = (site.describe)(source).unwrap()
  assert_true(
    @rows.row_declaration_view(profile.declaration, source) is Some(_),
  )
  let duplicated = [
    "{\"score\":\"4\"}", "{\"score\":\"4\"}", "{\"score\":\"-2\"}",
  ]
  let cases = queries.unwrap_or([
    ("SELECT score FROM " + table + " WHERE score >= -2", duplicated, false),
    (
      "SELECT id, score FROM " +
      table +
      " WHERE score IS NOT NULL ORDER BY score ASC, id ASC LIMIT 2",
      ["{\"id\":\"2\",\"score\":\"-2\"}", "{\"id\":\"1\",\"score\":\"4\"}"],
      true,
    ),
    ("SELECT score FROM " + table + " WHERE score < -2", [], false),
    (
      "SELECT score FROM " + table + " WHERE score IS NULL",
      if nullable {
        ["{\"score\":null}"]
      } else {
        []
      },
      false,
    ),
  ])
  for index, item in cases {
    let (sql, expected, ordered) = item
    let acquired = installed_acquisition_rows(
      journal,
      site,
      environment,
      publication,
      sql,
      index,
      input_format~,
      whole~,
      score_type~,
    )
    let rows = match acquired {
      Ok(value) => value
      Err((issue, _)) => {
        let tags = []
        let detail = match issue {
          Journal(original)
          | OriginalOperation(Journal(original) | Start(Journal(original))) => {
            test_observe_run(original, tag => tags.push(tag), 4)
            "journal"
          }
          OriginalOperation(
            OriginalOperation(_, StoreOperationCapture(original)),
          ) => {
            test_observe_adoption(original, tag => tags.push(tag), 4)
            "store"
          }
          OriginalOperation(AuthorizationDenied) => "authority"
          OriginalOperation(_) => "original-operation"
          FileWorkSourceBinding => "source-binding"
          FileWorkControlQuote => "source-capacity"
          Configuration => "configuration"
          LocalExecution(_) => "execution"
          SourceEvidence(_) => "source-evidence"
          InputLogical(_) => "input-logical"
          CaptureIdentity(_) => "capture-identity"
          _ => "source"
        }
        fail("source acquisition: " + detail + " " + @debug.to_string(tags))
      }
    }
    if !ordered {
      rows.sort()
      expected.sort()
    }
    assert_eq(rows.length(), expected.length())
    for i, row in rows {
      assert_eq(@json.parse(row), @json.parse(expected[i]))
    }
  }
  check_positive()
  let sql = cases[0].0
  let short = installed_acquisition_rows(
    journal,
    site,
    environment,
    publication,
    sql,
    input_format~,
    whole~,
    score_type~,
    cases.length(),
    short=true,
  )
  assert_true(short is Err((issue, reason)) && check_short(issue, reason))
  let cancelled = installed_acquisition_rows(
    journal,
    site,
    environment,
    publication,
    sql,
    input_format~,
    whole~,
    score_type~,
    cases.length() + 1,
    cancel=true,
  )
  assert_true(cancelled is Err((NeedsOriginalReconciliation, None)))
}

///|
#cfg(target="js")
async fn installed_acquisition_rows(
  journal : NativeLocalJournalCapture,
  site : NativeLocalSiteSources,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  sql : String,
  index : Int32,
  input_format~ : String = "sql",
  score_type~ : String = "int64",
  result_column~ : String = "score",
  short~ : Bool = false,
  transfer~ : Int64? = None,
  whole~ : Bool = false,
  cancel~ : Bool = false,
  prepare_evidence~ : Bool = false,
) -> Result[
  Array[String],
  (NativeClientSourceWorkIssue, NativeLocalSourceReadFailure?),
] {
  let escaped = Json::string(sql).stringify()
  let submitted =
    $|{"kind":"aql","input":{"text":\{escaped},"format":"\{input_format}"},"parameters":null}
  let intent = @host.prepare_client_submitted_intent(submitted, 65536, 8192, 64).unwrap()
  let scope = journal
    .with_original_read(_ => {
      journal.authority_scope_cid_in_original_read("operator", "cli").unwrap()
    })
    .unwrap()
  let policy = @local.client_local_resource_policy()
  let limits = @local.client_local_preparation_initial_limits(policy).unwrap()
  let limits = {
    ..limits,
    transfer_bytes: transfer.unwrap_or(
      if short {
        1L
      } else {
        limits.transfer_bytes
      },
    ),
  }
  let request = journal.original_resources.unwrap().host.prepare_local_request_scope(
    intent,
  )
  let (physical, initial) = request
    .acquire(limits.retained_bytes + limits.execution_bytes, limits, {
      bootstrap_retained: 1048576L,
      bootstrap_execution: 1048576L,
    })
    .unwrap()
  request.enter().unwrap()
  let parent = @local.begin_backed_request_preparation(initial, intent, policy).unwrap()
  let (preparation, holder) = prepare_native_client_submitted_request(
    parent, intent, environment, publication,
  ).unwrap()
  guard native_client_submitted_preparation(preparation)
    is Computation(prepared) else {
    fail("expected a pure computation")
  }
  let schema = @host.issue_prepared_client_result_schema(prepared, 0, {
    max_fields: if result_column == "score" {
      2
    } else {
      3
    },
    max_bytes: 1000,
    max_nodes: 32,
    max_depth: 8,
  }).unwrap()
  guard @json.parse(@execution.relation_schema_wire(schema)) is Object(fields) &&
    fields.get(result_column) is Some(Object(score)) else {
    fail("missing result column")
  }
  assert_eq(score.get("type"), Some(Json::string(score_type)))
  let identity = @host.prepare_source_free_client_request_identity(
    prepared,
    scope,
    "source-conformance-" + index.to_string(),
  ).unwrap()
  let contracts = native_values_work_test_installed_contracts()
  let compilation = compile_native_local_request(
    parent,
    intent,
    contracts,
    @local.request_program_compilation_limits(parent, intent),
  )
  let compiled = @host.issue_client_local_compiled_run(
    prepared,
    compilation,
    scope,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    compiled,
    "local",
    "source-conformance-run-" + index.to_string(),
    "1970-01-01T00:00:01.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let ledgers = []
  let tracked = {
    ..site,
    read: async fn(input) noraise {
      ledgers.push(input.ledger)
      (site.read)(input)
    },
  }
  let file_run = NativeLocalFileRun::new()
  file_run.project_site = combine_native_local_site_sources([tracked])
  let readers = file_run.request_source_readers(None, None, declarations=None)
  let sources = prepare_native_local_file_request_module(
    parent,
    intent,
    prepared,
    identity,
    readers,
    contracts,
    Some(
      (
        relation_snapshot_fixture_query_contract, relation_snapshot_fixture_evidence_contract,
      ),
    ),
    original_run=(identity, compiled, definition),
    terminal_content=None,
  ).unwrap()
  assert_true(
    if whole {
      sources is WholeSet(_, _)
    } else {
      sources is Query(_, _)
    },
  )
  let owner = @local.begin_request_capture_managed_run(parent, identity).unwrap()
  return_native_client_submitted_request_body(holder).unwrap() |> ignore
  request.leave().unwrap()
  let runtime = local_runtime_empty(None)
  runtime.ready = true
  let opened = journal.with_original_read(host => host).unwrap()
  let previous = opened.packaged_runtime
  opened.packaged_runtime = Some({
    current: runtime,
    installed_assets: (@host.client_local_product_assets(), contracts),
    files: [],
    pair: None,
    principal: "operator",
    connection: "cli",
    scope,
  })
  defer {
    opened.packaged_runtime = previous
  }
  let route = prepare_native_local_original_store_operation(
    journal,
    runtime,
    PinnedJournal,
    execution=physical,
  ).unwrap()
  let (entry, rows, store) = journal
    .with_original_read_async(async fn(host) noraise {
      route.activate().unwrap()
      let directory = @host.client_local_publication_results_directory()
      let parent = host.session.parent
      let ownership = match parent.inspect_directory(directory).unwrap() {
        Some(original) => original
        None => parent.create_directory(directory).unwrap()
      }
      let store = @publication_store.open_original_local_store_with_custody(
        CombinedJournal(route.combined_journal_original().unwrap()),
        Some(route.sqlite_original().unwrap()),
        host.session.parent_path + "/" + directory,
        host.session.settings.manifest_cid,
        536870912L,
        2048L,
        4194304L,
        root_ownership=Some(ownership),
        root_primitives=@node_filesystem.node_local_filesystem(),
      ).unwrap()
      host.journal
      .validate_prepared_run_binding(identity, prepared, compiled, definition)
      .unwrap()
      let plan = capture_native_run_plan_original(
        prepared, compiled, definition,
      ).unwrap()
      let evidence = capture_native_run_observation_originals(
        compiled, definition,
      ).unwrap()
      let original = captured_native_run_stored_observation(
        plan,
        evidence,
        definition,
        @host.client_request_program_cid(identity),
      ).unwrap()
      let record = host.journal
        .transaction(() => {
          host.journal.bind_run_locked(
            identity,
            definition,
            run_observation_originals=Some(original.wire),
            observation_original=Some(original),
            operations=standalone_journal_access(host.database),
          )
        })
        .unwrap()
      if prepare_evidence {
        journal
        .retain_publication_policy_in_original_read(
          "operator", "cli", identity, prepared, compiled, definition,
        )
        .unwrap()
        |> ignore
      }
      if cancel {
        host.journal.accept_fixture_cancellation(record)
      }
      let entry = host
        .prepare_original_managed_file_work_entry(
          route,
          "operator",
          "cli",
          identity,
          prepared,
          compiled,
          definition,
          owner,
          sources,
          None,
        )
        .unwrap()
        .unwrap()
      route.enter_business_from_original_read().unwrap()
      let work = host.open_original_managed_relation_files_source_work(
        route,
        entry,
        "original",
        16,
        100000,
        () => "1970-01-01T00:00:01.002Z",
        scheduled_content=None,
        decision_store=store,
      )
      let rows = match work {
        Ok(work) => {
          if prepare_evidence {
            let (bytes, nodes, depth) = file_publication_contract_limits
            work.publication_invocation(bytes, nodes, depth).unwrap() |> ignore
          }
          let rows = work.execution.unwrap().rows().unwrap()
          guard work.close() else { abort("file work pending") }
          Ok(rows)
        }
        Err(failure) => {
          guard failure.close() else { abort("source failure pending") }
          Err(
            (
              failure.issue(),
              failure.failed_acquisition.bind(original => {
                match original.exit {
                  ReturnedSourceFailure(_, diagnostic, _) => diagnostic
                  ObserveSourceCancellation => None
                }
              }),
            ),
          )
        }
      }
      route.return_business_to_original_read().unwrap()
      if cancel {
        guard host.journal.lookup(identity, true) is Ok(Retained(saved)) &&
          saved.cancellation_requested() &&
          !saved.physical_start_claimed else {
          abort("expected cancelled original before claim")
        }
        guard ledgers.is_empty() else {
          abort("the cancelled original opened a physical Source")
        }
        let index = @publication.publication_index_scope_storage_key(
          @publication.run_definition_namespace(definition).unwrap(),
          scope,
          @publication.publication_contract_identity(definition),
          4096,
          64,
          8,
        ).unwrap()
        guard host.database.read("public_index", index) is Err(@sqlite.NotFound) else {
          abort("the cancelled original published a Result")
        }
      }
      (entry, rows, store)
    })
    .unwrap()
  request.enter().unwrap()
  let mut managed = Some(owner)
  close_original_local_values_request_payload(managed, Some(parent), () => {
    managed = None
  }).unwrap()
  request.leave().unwrap()
  assert_true(store.close(recover_private_results=false).unwrap())
  route.close_checked().unwrap()
  let file = NativeLocalFileRun::new()
  file.entry = Some(entry)
  file.close_request_scope(request, managed, () => managed = None).unwrap()
  assert_true(file.entry is None)
  runtime.close().unwrap()
  for ledger in ledgers {
    assert_false(
      @resources.ledger_usage_has_pending_resources(
        @resources.ledger_usage(ledger),
      ),
    )
  }
  rows
}

///|
#cfg(target="js")
fn wide_sequence_queries(
  table : String,
) -> Array[(String, Array[Int32], Int32)] {
  let prefix = "SELECT id, tag, amount FROM " + table + " WHERE grp < "
  let left = prefix + "13"
  let right = prefix + "2"
  [
    (left, [13], 207),
    (right, [2], 31),
    (left + " UNION ALL " + right, [13, 2], 238),
    (right + " UNION ALL " + left, [2, 13], 238),
  ]
}

///|
#cfg(target="js")
async fn check_wide_sequence(
  journal : NativeLocalJournalCapture,
  site : NativeLocalSiteSources,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  table : String,
) -> Unit {
  let queries = wide_sequence_queries(table)
  for index, query in queries {
    let (sql, bounds, expected_count) = query
    let rows = match
      installed_acquisition_rows(
        journal,
        site,
        environment,
        publication,
        sql,
        index,
        result_column="id",
      ) {
      Ok(rows) => rows
      Err((LocalExecution(Driver(driver)), _)) => {
        let step = @local_driver.local_managed_failure_row_step(driver)
        let cause = @local_driver.local_managed_failure_cause(driver).unwrap_or(
          "unclassified",
        )
        fail(
          "Sequence query \{index} failed at Sequence step \{step}: \{cause}",
        )
      }
      Err((issue, _)) => {
        let (code, message) = issue
          .response_diagnostic()
          .unwrap_or(("unknown", "missing diagnostic"))
        fail("Sequence query \{index}: \{code} \{message}")
      }
    }
    assert_eq(rows.length(), expected_count)
    check_wide_query_rows(rows, 2000, bounds)
  }
}

///|
#cfg(target="js")
async fn check_wide_query(
  journal : NativeLocalJournalCapture,
  site : NativeLocalSiteSources,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  table : String,
  size : Int32,
) -> (NativeClientSourceWorkIssue, NativeLocalSourceReadFailure?) {
  let sql = "SELECT id, tag, amount FROM " + table + " WHERE grp < 13"
  let rows = match
    installed_acquisition_rows(
      journal,
      site,
      environment,
      publication,
      sql,
      0,
      result_column="id",
    ) {
    Ok(rows) => rows
    Err((issue, _)) => {
      let (code, message) = issue
        .response_diagnostic()
        .unwrap_or(("unknown", "missing diagnostic"))
      fail("Query input \{size}: \{code} \{message}")
    }
  }
  check_wide_query_rows(rows, size, [13])
  let short = installed_acquisition_rows(
    journal,
    site,
    environment,
    publication,
    sql,
    1,
    result_column="id",
    short=true,
  )
  guard short is Err(reason) else { fail("accepted an unfunded response") }
  reason
}

///|
#cfg(target="js")
fn check_wide_query_rows(
  rows : Array[String],
  size : Int32,
  bounds : Array[Int32],
) -> Unit raise {
  let expected = []
  for id in 1..<(size + 1) {
    for bound in bounds {
      if id % 128 < bound {
        expected.push("\{id}:tag:\{id * 8}")
      }
    }
  }
  let actual = rows.map(row => {
    guard @json.parse(row) is Object(fields) &&
      fields.length() == 3 &&
      fields.get("id") is Some(String(id)) &&
      fields.get("tag") is Some(String(tag)) &&
      fields.get("amount") is Some(String(amount)) else {
      abort("missing projected Query fields")
    }
    "\{id}:\{tag}:\{amount}"
  })
  actual.sort()
  expected.sort()
  assert_eq(actual, expected)
}

///|
#cfg(target="js")
test "live value refusal is preserved by both installed Query readers" {
  let issue : @rows.RowHostIssue = Residual(
    Execution(Rows(0, LogicalRows(LiveValueLimit))),
  )
  for
    failure in [
      native_file_row_failure(issue),
      native_local_http_source_charge_failure(issue),
    ] {
    guard site_read_work_issue(Some(failure)) is SiteReadFailure(original) else {
      fail("lost residual limit")
    }
    assert_eq(original.diagnostic().0, "ACTQL_E_EXECUTION_LIMIT")
  }
}

///|
#cfg(target="js")
test "File HTTP and Broad readers preserve the same residual one-byte shortfall through return" {
  let roots = @execution.execution_capacity_inventory_add(
    0L,
    CursorRootSlots,
    2156L,
    1,
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 1L,
    retained_bytes: 1L,
    execution_bytes: roots,
  }).unwrap()
  let reservation = @resources.reserve_attempt(ledger, 1L, 1L, 1L).unwrap()
  let workspace = @strategy.query_residual_workspace(ledger, reservation, 0L)
  let before = @resources.ledger_usage(ledger)
  assert_true(
    workspace.reserve_input_roots(roots, () => true)
    is Err(WorkspaceBudgetUnavailable),
  )
  guard workspace.refusal() is Some((ExecutionLimit, Some(balance))) else {
    fail("lost residual balance")
  }
  assert_eq(balance.requested, roots)
  assert_eq(balance.available, roots - 1L)
  assert_eq(balance.limit, roots)
  let issue : @rows.RowHostIssue = ResidualCapacity(balance)
  let broad : @resident.ResidentSourceComputeIssue = ResidualCapacity(balance)
  let expected = NativeLocalSourceReadFailure::ResidualCapacity(balance).diagnostic()
  assert_eq(expected.0, "ACTQL_E_EXECUTION_LIMIT")
  for
    failure in [
      native_file_row_failure(issue),
      native_local_http_source_charge_failure(issue),
      registered_acquisition_refusal(broad).unwrap(),
    ] {
    guard failure is ResidualCapacity(original) else {
      fail("lost residual cause")
    }
    assert_true(physical_equal(original, balance))
    assert_eq(
      site_read_work_issue(Some(failure)).response_diagnostic(),
      Some(expected),
    )
  }
  assert_eq(
    NativeClientSourceWorkIssue::Work(broad).response_diagnostic(),
    Some(expected),
  )
  assert_true(
    native_local_http_source_charge_failure(PhysicalCapacity(balance))
    is HttpResponseLimit,
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  @resources.settle_reservation(ledger, reservation).unwrap()
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.reserved_execution_bytes, 0L)
  assert_eq(after.live_reservations, 0)
}
