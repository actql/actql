///|
fn registered_effect_source_account_fixture(
  resources : Array[String],
) -> @authorization.AdmittedAccountConfiguration {
  @authorization.admit_account_configuration_json(
    @authorization.local_mock_account_configuration({
      account_id: "operator-account",
      principal: "operator",
      control_connection: "cli",
      sources: resources.map(resource => ("fixture:workspace", resource)),
      model_tasks: [],
      request_target: None,
      update_target: None,
      signing_key_resource: None,
    }).unwrap(),
  ).unwrap()
}

///|
async test "registered Effect Source grants apply to the exact resource of one adopted catalogue" {
  let fields : Array[@rows.RowField] = [
    { name: "id", value_type: "number", nullable: false, },
  ]
  let declaration = @rows.generate_row_declaration(
    "workspace",
    "fixture",
    "fixture/0.1",
    [
      { resource: "channels", resource_kind: "channels", fields, },
      { resource: "messages", resource_kind: "messages", fields, },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 2,
      max_fields: 1,
    },
  ).unwrap()
  let input_limits = @local.installed_row_input_policy(3, 2048, 128, 16, 3)
  let input = @local.prepare_installed_effect_row_source_input(
    declaration,
    NoRowCapacity,
    input_limits=Some(input_limits),
  ).unwrap()
  let channel_account = registered_effect_source_account_fixture(["channels"])
  let both_account = registered_effect_source_account_fixture([
    "channels", "messages",
  ])
  let profile : NativeLocalSiteProfile = {
    connection: "fixture:workspace",
    account: Some(channel_account),
    declaration,
    provider: None,
    standard_account: None,
    installation: None,
    http_reader: None,
    file_geometry: None,
    listing_report: None,
    input_limits,
    transfer_bytes: 2048L,
    execution_bytes: 2048L,
  }
  let selected = Map::from_array(
    declaration.views.map(view => {
      (
        view.resource,
        NativeLocalEffectSiteSource::{
          port: None,
          slot: 0,
          source_ref: view.source_ref,
          resource: view.resource,
          profile,
          input,
          coordinates: (0, 0, 0),
        },
      )
    }),
  )
  let calls = []
  let check = (source : NativeLocalEffectSiteSource, host_account) => {
    authorize_native_local_work_source(
      "operator",
      "cli",
      RegisteredEffectSources([source]),
      (tuple, _) => {
        calls.push((tuple.connection, tuple.resource))
        match @authorization.evaluate_account(host_account, tuple) {
          @authorization.Allow(_) => Ok(())
          @authorization.Deny(reason) => Err(AccountDenied(Some(reason)))
          _ => Err(OtherDenied)
        }
      },
    )
  }
  let channels = selected.get("channels").unwrap()
  let messages = selected.get("messages").unwrap()
  assert_true(check(channels, both_account) is Ok(_))
  assert_true(check(messages, both_account) is Err(AccountDenied(None)))
  assert_eq(calls, [("fixture:workspace", "channels")])
  let authorized = {
    ..messages,
    profile: { ..profile, account: Some(both_account), },
  }
  assert_true(check(authorized, channel_account) is Err(AccountDenied(Some(_))))
  assert_true(check(authorized, both_account) is Ok(_))
  assert_eq(calls, [
    ("fixture:workspace", "channels"),
    ("fixture:workspace", "messages"),
    ("fixture:workspace", "messages"),
  ])

  // The current Account must authorize each held input independently.
  let starts = Ref(0)
  let checked = []
  let resident_source_ref = "connector://db/r#v"
  let resident = NativeRegisteredEffectInput::ResidentQuery({
    slot: 1,
    source_ref: resident_source_ref,
    input: @local.prepare_installed_effect_registered_query_source_input({
      rows: { source_ref: resident_source_ref, max_rows: 3, },
      capture: _ => None,
    }).unwrap(),
    scratch_bytes: 2048L,
    selection: Ref(None),
  })
  let try_restore = (inputs : Array[NativeRegisteredEffectInput], account) => {
    checked.clear()
    let result = authorize_recovered_effect_inputs(
      "operator",
      "cli",
      inputs.map(input => (input, ModelApprovalSelection::NoInput)),
      (tuple, _) => {
        checked.push(tuple.resource)
        if tuple.connection == "cli" && tuple.resource == resident_source_ref {
          return Ok(())
        }
        match @authorization.evaluate_account(account, tuple) {
          @authorization.Allow(_) => Ok(())
          @authorization.Deny(reason) => Err(AccountDenied(Some(reason)))
          _ => Err(OtherDenied)
        }
      },
    )
    if result is Ok(_) {
      starts.val += 1
    }
    result
  }
  let denied = NativeRegisteredEffectInput::SiteRows(authorized)
  let locally_denied = NativeRegisteredEffectInput::SiteRows(messages)
  let original = NativeRegisteredEffectInput::SiteRows(channels)
  assert_true(
    try_restore([denied], channel_account) is Err(AccountDenied(Some(_))),
  )
  assert_eq(checked, ["messages"])
  assert_true(
    try_restore([locally_denied], both_account) is Err(AccountDenied(None)),
  )
  assert_eq(checked, [])
  assert_true(
    try_restore([denied, resident], channel_account)
    is Err(AccountDenied(Some(_))),
  )
  assert_eq(checked, ["messages"])
  assert_true(
    try_restore([resident, denied], channel_account)
    is Err(AccountDenied(Some(_))),
  )
  assert_eq(checked, [resident_source_ref, "messages"])
  assert_eq(starts.val, 0)
  assert_true(try_restore([original, resident], both_account) is Ok(_))
  assert_eq(checked, ["channels", resident_source_ref])
  assert_true(try_restore([resident, original], both_account) is Ok(_))
  assert_eq(checked, [resident_source_ref, "channels"])
  assert_eq(starts.val, 2)

  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let document =
    #|{"version":"actql/0.1","id":"registered-effect-source","stages":[{"id":"source","inputs":{"remote":{"connector":"workspace","resource":"messages"}},"steps":[{"filter":"id > 1"},{"select":["id"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["id"]}}}],"results":{"rows":{"from":{"stage":"source","result":"rows"}}}}
  let prepared = @host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    None,
  ).unwrap()
  let requirement = @local.prepare_local_query_requirement(
    prepared,
    0,
    0,
    contracts,
    assets.values,
    Some(assets.fragment),
    None,
  ).unwrap()
  assert_eq(
    @planning.query_requirement_source(requirement).0,
    messages.source_ref,
  )
  let resolutions = Ref(0)
  let selected_site : NativeLocalSiteSources = {
    collections: [],
    describe: resource => {
      resolutions.val += 1
      if resource == messages.source_ref {
        Some(profile)
      } else {
        None
      }
    },
    read: _ => panic(),
    read_keyed: _ => panic(),
  }
  let (source_ref, source_cid) = @planning.query_requirement_source(requirement)
  assert_true(
    installed_site_checked_profile(selected_site, source_ref, source_cid)
    is Some(original) &&
    physical_equal(original, profile),
  )
  let foreign = @rows.row_declaration_view(declaration, channels.source_ref).unwrap()
  assert_true(
    installed_site_checked_profile(selected_site, source_ref, foreign.view_cid)
    is None,
  )
  assert_eq(resolutions.val, 2)
  let direct = @host.select_client_direct_acquisition_occurrences(
    prepared,
    @host.client_standard_effect_computation_limits().effects.max_work,
  ).unwrap()
  let occurrence = native_effect_input_occurrence(direct, 0).unwrap()
  let installed = select_native_local_effect_site_source(
    occurrence,
    (selected_site.describe)(source_ref),
    Some(selected_site),
  ).unwrap()
  assert_eq(installed.coordinates, (0, 0, 0))
  assert_eq(installed.source_ref, source_ref)
  assert_eq(installed.slot, occurrence.slot)
  assert_true(
    installed.port is Some(port) && physical_equal(port, selected_site),
  )
  assert_true(
    native_effect_input_occurrence(direct, occurrence.slot + 1) is None,
  )
  assert_true(
    select_native_local_effect_site_source(occurrence, None, None)
    is Err(SourceInputUnavailable(0, 0)),
  )
  let acquisition = @rows.prepare_row_acquisition(
    declaration,
    requirement,
    relation_snapshot_fixture_query_contract,
    relation_snapshot_fixture_evidence_contract,
    read_limits=None,
  ).unwrap()
  let provider = @execution.execution_capacity(4096L, 8192L).unwrap()
  let capacity = @rows.row_acquisition_provider_capacity(
    acquisition,
    Some(provider),
  ).unwrap()
  let scratch = 1024L
  let initial = @execution.execution_capacity_execution_bytes(capacity) +
    scratch
  // Both received rows need roots even though only one survives the filter.
  let roots = @execution.execution_capacity_inventory_add(
    0L,
    CursorRootSlots,
    2L,
    1,
  ).unwrap()
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: 128L,
    retained_bytes: @execution.execution_capacity_retained_bytes(capacity),
    execution_bytes: initial + roots,
  }).unwrap()
  let sends = Ref(0)
  let read = () => {
    let run = @rows.start_accounted_provider_row_acquisition(
      acquisition,
      Some(provider),
      "messages",
      _ => true,
      ledger,
      128L,
      scratch,
    ).unwrap()
    @rows.begin_row_run_with_page_limits(
      run,
      { max_bytes: 128, max_nodes: 32, max_depth: 8, max_rows: 3, },
      3,
    ).unwrap()
    let borrow = @rows.borrow_row_run_responses(run, acquisition).unwrap()
    @rows.bind_row_run_response_borrow_cleanup(borrow, () => true).unwrap()
    let (original, _) = @rows.row_run_response_original(borrow).unwrap()
    @rows.begin_row_run_response_attempt(borrow).unwrap()
    sends.val += 1
    let body = b"[{\"id\":1},{\"id\":2}]"
    let charge = @rows.charge_row_run_response_body(run, body).unwrap()
    @rows.accept_charged_row_run_page(run, charge, body).unwrap() |> ignore
    @rows.finish_row_run(run).unwrap()
    // Reproduce the original fully committed ledger without a second read.
    let occupied = @resources.reserve_capacity(ledger, 0L, roots).unwrap()
    let full = @resources.ledger_usage(ledger)
    let refusal = @rows.begin_row_capture(run)
    let refused = @resources.ledger_usage(ledger)
    @resources.settle_capacity(ledger, occupied).unwrap()
    let before = @resources.ledger_usage(ledger)
    @rows.begin_row_capture(run).unwrap()
    let funded = @resources.ledger_usage(ledger)
    let mut done = false
    for _ in 0..<100 {
      let (ready, _) = @rows.advance_row_capture(run, 64).unwrap()
      if ready {
        done = true
        break
      }
    }
    (run, original, done, (full, refusal, refused, before, funded))
  }
  let current = fn(
    source : NativeLocalEffectSiteSource,
  ) -> Result[Unit, NativeClientSourceWorkIssue] {
    if check(source, both_account) is Ok(_) {
      Ok(())
    } else {
      Err(AuthorizationDenied)
    }
  }
  let denied = Ok(
    read_current_registered_effect_source(() => current(messages), () => read()),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    denied
    is Err(NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied)),
  )
  let account_denied : Result[Unit, Error] = Ok(
    read_current_registered_effect_source(
      () => Err(OriginalOperation(SourceAccountDenied)),
      () => sends.val += 1,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(
    account_denied
    is Err(
      NativeLocalDirectFileEffectIssue::Authority(
        SiteReadFailure(AccountDenied),
      ),
    ),
  )
  assert_eq(sends.val, 0)
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  let mut completed_read = false
  let revoked : Result[Unit, Error] = Ok(
    read_current_registered_effect_source(
      () => {
        if completed_read {
          Err(OriginalOperation(SourceAccountDenied))
        } else {
          Ok(())
        }
      },
      () => completed_read = true,
    ),
  ) catch {
    issue => Err(issue)
  }
  assert_true(completed_read)
  assert_true(
    revoked
    is Err(
      NativeLocalDirectFileEffectIssue::Authority(
        OriginalOperation(SourceAccountDenied),
      ),
    ),
  )
  let (run, original, done, accounting) = read_current_registered_effect_source(
    () => current(authorized),
    () => read(),
  )
  let (full, refusal, refused, before, funded) = accounting
  assert_true(
    refusal
    is Err(
      ResidualCapacity(
        { dimension: ExecutionLimit, requested, available: 0L, .. },
      ),
    ) &&
    requested == roots,
  )
  assert_eq(refused, full)
  assert_eq(before.reserved_execution_bytes, initial)
  assert_eq(before.live_reservations, 1)
  assert_eq(funded, { ..before, reserved_execution_bytes: initial + roots, })
  assert_true(done)
  assert_true(physical_equal(original, run))
  assert_eq(sends.val, 1)
  let capture = @rows.capture_row_run(run).unwrap()
  let captured = @rows.row_capture_original_read(capture).unwrap()
  assert_eq(@execution.supplied_relation_read_row_count(captured), 2)
  assert_eq(
    @execution.supplied_relation_read_row_wire(captured, 0, input_limits.wire).unwrap(),
    "{\"id\":1}",
  )
  assert_eq(
    @execution.supplied_relation_read_row_wire(captured, 1, input_limits.wire).unwrap(),
    "{\"id\":2}",
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 1)
  let retained = NativeLocalFileEffectSources::new()
  assert_true(retained.registered_site is None)
  let key : NativeLocalSourceControlKey = {
    namespace_id: "original-effect",
    scope: "original-source-scope",
    definition_cid: "sha256:" + "a".repeat(64),
  }
  let stopped = Ref(false)
  let control : NativeLocalSourceControl = {
    key,
    publication_store: None,
    cancel: None,
    return_physical: None,
    reading: false,
    stop_requested: false,
  }
  let physical_ack = Ref(false)
  let returns = Ref(0)
  retained.site_returns.push(() => {
    returns.val += 1
    if !physical_ack.val {
      return false
    }
    @rows.close_accounted_row_run(run) is Ok(_)
  })
  let before_return = @resources.ledger_usage(ledger)
  let pending = Ref(false)
  let foreign = control.with_physical_stop(
    () => {
      stopped.val = true
      pending.val = retained.close_captures() is Ok(false)
    },
    () => {
      control.request_cancellation({ ..key, scope: "other-source-scope", })
      let foreign = (control.stop_requested, stopped.val, returns.val)
      control.request_cancellation(key)
      control.request_cancellation(key)
      foreign
    },
  )
  assert_eq(foreign, (false, false, 0))
  assert_true(control.stop_requested)
  assert_true(stopped.val)
  assert_true(pending.val)
  assert_eq(returns.val, 1)
  assert_eq(@resources.ledger_usage(ledger), before_return)
  physical_ack.val = true
  assert_true(retained.close_captures().unwrap())
  assert_true(retained.close_captures().unwrap())
  assert_eq(returns.val, 2)
  assert_eq(sends.val, 1)
  let closed = @resources.ledger_usage(ledger)
  assert_eq(closed.live_reservations, 0)
  assert_eq(closed.reserved_execution_bytes, 0L)
  assert_eq(closed.held_bytes, 0L)
}

///|
test "Effect Lookup denies its own content Read even when the listing Read is allowed" {
  let listing_only = registered_effect_source_account_fixture(["files"])
  let with_content = registered_effect_source_account_fixture([
    "files", "contents",
  ])
  let authority : NativeLocalSiteSourceAuthority = {
    connection: "fixture:workspace",
    account: Some(with_content),
    standard_account: None,
    file_locator: None,
  }
  let candidates : Array[(NativeLocalWorkSourceOriginal, Bool)] = [
    (DeclaredEffectLookupSource("fixture:workspace", "contents"), false),
    (RegisteredEffectKeyedSource({ authority, resource: "contents", }), true),
  ]
  for candidate in candidates {
    let (source, site) = candidate
    for account in [listing_only, with_content] {
      let reads = []
      let owners = []
      let outcome = authorize_native_local_work_source(
        "operator",
        "cli",
        source,
        (tuple, original) => {
          reads.push((tuple.connection, tuple.resource, tuple.operation))
          owners.push(original)
          match @authorization.evaluate_account(account, tuple) {
            @authorization.Allow(_) => Ok(())
            @authorization.Deny(reason) => Err(AccountDenied(Some(reason)))
            _ => Err(OtherDenied)
          }
        },
      )
      assert_eq(reads, [("fixture:workspace", "contents", "read")])
      if site {
        assert_true(owners is [Some(value)] && physical_equal(value, authority))
      } else {
        assert_true(owners is [None])
      }
      if physical_equal(account, listing_only) {
        assert_true(outcome is Err(AccountDenied(Some(_))))
      } else {
        assert_true(outcome is Ok(_))
      }
    }
  }
}
