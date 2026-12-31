///|
fn local_project_mock_json(wire : String) -> Json raise ClientStop {
  @json.parse(wire) catch {
    _ => stop("InvalidProjectBindings")
  }
}

///|
fn native_mock_selection_account(
  task : String,
) -> Result[
  @authorization.AdmittedAccountConfiguration,
  @local_host.NativeLocalAdoptionIssue,
] {
  let wire = @authorization.local_mock_account_configuration({
    account_id: "local-cli",
    principal: "local-cli",
    control_connection: "local",
    sources: [],
    model_tasks: [task],
    request_target: None,
    update_target: None,
    signing_key_resource: None,
  }).unwrap()
  Ok(@authorization.admit_account_configuration_json(wire).unwrap())
}

///|
fn native_project_mock_model_in_original_read(
  partial : Bool,
  environment : Bool,
) -> Unit raise {
  let original = native_project_mock_model_fixture(
    if partial {
      "deal-review-wrong-answer"
    } else {
      "deal-review"
    },
  )
  defer original.retire()
  let result = original.prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  assert_eq(original.models.length(), 1)
  if partial {
    assert_true(
      result is Err(Answers(@mock_model.ModelMockAnswerIssue::OutputValue)),
    )
    assert_true(original.model_profile is Some(_))
    assert_true(original.models[0].installation is None)
  } else {
    result.unwrap()
    assert_true(original.models[0].installation is Some(_))
    if environment {
      let base = explain_fixture_environment()
      let prepared = original.prepare_model_environment(base).unwrap()
      assert_true(
        physical_equal(
          prepared,
          original.prepare_model_environment(base).unwrap(),
        ),
      )
      let entry = original.models[0]
      let execution = entry.execution.unwrap()
      assert_true(entry.admitted is Some(_))
      let provider = @model.admitted_model_provider_for(
        entry.admitted.unwrap(),
        execution,
      ).unwrap()
      assert_true(
        physical_equal(
          provider,
          @model.original_model_mock_provider(entry.installation.unwrap()).unwrap(),
        ),
      )
      // Merely reading immutable selection must neither consult the clock nor
      // turn this implementation capability into a synchronous call bypass.
      assert_true(@model.model_provider_synchronous_invoke(provider) is None)
      let tasks = @checked.checking_environment_model_tasks(prepared).unwrap()
      let task = @compiler_environment.resolve_model_task(
        tasks, "model-task:deal-review.v1",
      ).unwrap()
      assert_true(
        @compiler_environment.normalized_public_mock_model_task_matches_task(
          original.models[0].normalized.unwrap(),
          original.models[0].declaration,
          original.model_profile.unwrap(),
          task,
        ),
      )
      let (_, resource, _, _) = @compiler_environment.normalized_public_model_task_materials(
        entry.normalized.unwrap(),
      )
      let admitted_account = native_mock_selection_account(resource)
      let account = () => admitted_account
      assert_true(
        original.select_request_mock_model_task(task, base, account)
        is Err("LocalOriginalModelUnavailable"),
      )
      original.models.push(entry)
      let ambiguous = original.select_request_mock_model_task(
        task, prepared, account,
      )
      original.models.pop() |> ignore
      assert_true(ambiguous is Err("LocalOriginalModelUnavailable"))
      let selected = original
        .select_request_mock_model_task(task, prepared, account)
        .unwrap()
      assert_true(physical_equal(selected.0, execution))
      assert_true(
        original.select_request_mock_model_task(task, prepared, () => {
          Err(ForeignAccount)
        })
        is Err("LocalOriginalModelUnavailable"),
      )
      let materials = @compiler_environment.model_mock_execution_materials(
        original.model_profile.unwrap(),
        entry.normalized.unwrap(),
        @run_host.client_local_model_task_limits(),
      ).unwrap()
      let equal_execution = @compiler_environment.read_model_execution_contract(
        task,
        @utf8.encode(materials.0),
        materials.1,
        @run_host.client_local_model_task_limits().bodies,
        @run_host.client_local_model_task_limits().max_work,
      ).unwrap()
      assert_false(physical_equal(execution, equal_execution))
      assert_true(
        @model.admitted_model_provider_for(
          entry.admitted.unwrap(),
          equal_execution,
        )
        is None,
      )
      assert_true(
        physical_equal(
          provider,
          @model.admitted_model_provider_for(entry.admitted.unwrap(), execution).unwrap(),
        ),
      )
      // Equal separately admitted DATA cannot replace this caller's base.
      assert_true(
        original.prepare_model_environment(explain_fixture_environment())
        is Err(ForeignOriginal),
      )
      assert_eq(
        @compiler_environment.member_count(
          @checked.checking_environment_wire(base),
          ModelTaskContracts,
        ),
        0,
      )
      assert_eq(
        @compiler_environment.member_count(
          @checked.checking_environment_wire(prepared),
          ModelTaskContracts,
        ),
        1,
      )
      original.retire()
      assert_true(
        original.select_request_mock_model_task(task, prepared, account)
        is Err("LocalOriginalModelUnavailable"),
      )
    }
  }
}

///|
async fn native_project_mock_model_backed_read(
  partial : Bool,
  environment~ : Bool = false,
  sources~ : Bool = false,
  private_source_field~ : Bool = false,
  source_environment~ : Bool = false,
  file_bindings~ : Bool = false,
  file_facts~ : Bool = false,
  write_mapping~ : Bool = false,
  file_references~ : Bool = false,
  readme_request~ : Bool = false,
  lookup_policy~ : Bool = false,
  effect_compilation~ : Bool = false,
  effect_source_inputs~ : Bool = false,
  content_join~ : Bool = false,
  account_initialization~ : Bool = false,
  static_policy~ : Bool = false,
  authored_predicate~ : Bool = false,
  effect_result_source~ : Bool = false,
  effect_recipe~ : Bool = false,
  effect_material_restore~ : Bool = false,
  effect_prepared_restore~ : Bool = false,
  pure_file_source~ : Bool = false,
  pure_file_plan~ : Bool = false,
  pure_file_control~ : Bool = false,
  pure_file_boundary~ : Bool = false,
  pure_file_budget_refusal~ : Bool = false,
  pure_file_query~ : String? = None,
  static_disclosure~ : Bool = false,
  static_explain~ : Bool = false,
  static_lookup_metadata~ : Bool = true,
) -> Unit {
  // Reuse the existing real Native facility entry, as in Request/Effect's
  // physical component. This supplies no Command platform/Journal/Account.
  // Both physical facilities are created in the outer control lifetime.
  // Project metadata stays retained while its SAME immutable originals are
  // borrowed by the separate Request payload, as in the ordinary command.
  let request_facility = if readme_request ||
    static_explain ||
    pure_file_source ||
    pure_file_plan ||
    pure_file_control ||
    pure_file_boundary {
    Some(native_mock_readme_request_facility())
  } else {
    None
  }
  let profile = local_command_installed_profile(
    "0000000000000000000000000000000000000001", "0000000000000000000000000000000000000000000000000000000000000001",
  )
  let budget = local_command_initial_read_budget(profile).unwrap()
  let host = @initial_arena.prepare_installed_arena_host(
    profile.source,
    profile.recipe,
    1L,
    profile.arena_bytes,
    profile.host_limits,
    profile.control_bytes,
  ).unwrap()
  host.acquire().unwrap()
  let backing = host.borrow_backing().unwrap()
  host.enter_backing_borrow_scope(backing).unwrap()
  let domain = match
    host
    .prepare_domain_in_process(
      backing,
      profile.read_domain_bytes,
      profile.read_domain_limits,
    )
    .unwrap() {
    @initial_arena.PreparedDomain(value) => value
    @initial_arena.PendingDomain(_, _) => fail("actual metadata domain pending")
  }
  host.transfer_domain(domain).unwrap()
  host.leave_backing_borrow_scope(backing).unwrap()
  host.return_backing_borrow(backing).unwrap()
  host
  .prepare_domain_read(
    domain,
    execution_ceiling=match profile.native_storage.read_selection {
      CommandReadFiniteFacility(value) => value
    },
  )
  .unwrap()
  let read = match host.prepare_domain_original_read(domain, budget).unwrap() {
    @initial_arena.ReadyOriginalRead(value) => value
    @initial_arena.PendingOriginalRead(_, _) =>
      fail("actual metadata Read pending")
  }
  host.enter_domain_original_read(read).unwrap()
  let mut request_issue : String? = None
  if (
      pure_file_source ||
      pure_file_plan ||
      pure_file_control ||
      pure_file_boundary
    ) &&
    request_facility is Some(facility) {
    request_issue = native_pure_file_request_in_metadata_read(
      host,
      read,
      facility,
      prepare_plan=pure_file_plan || pure_file_control || pure_file_boundary,
      prepared_control=pure_file_control,
      boundary=pure_file_boundary,
      budget_refusal=pure_file_budget_refusal,
      query=pure_file_query,
    )
  } else if request_facility is Some(facility) {
    request_issue = native_mock_readme_request_in_metadata_read(
      host,
      read,
      facility,
      effect_compilation~,
      effect_source_inputs~,
      content_join~,
      static_policy~,
      authored_predicate~,
      effect_result_source~,
      effect_recipe~,
      effect_material_restore~,
      effect_prepared_restore~,
      static_explain~,
      static_lookup_metadata~,
    )
  } else if account_initialization {
    native_project_mock_account_in_original_read()
    native_project_mock_plural_account_in_original_read()
  } else if lookup_policy {
    native_mock_lookup_policy_in_original_read()
  } else if file_references {
    native_project_mock_file_references_in_original_read()
  } else if write_mapping || static_disclosure {
    native_project_mock_write_mapping_in_original_read(static_disclosure~)
  } else if file_facts {
    native_project_mock_file_facts_in_original_read()
  } else if file_bindings {
    native_project_mock_file_bindings_in_original_read()
  } else if source_environment {
    native_project_mock_source_environment_in_original_read()
  } else if private_source_field {
    native_project_mock_source_private_field_in_original_read()
  } else if sources {
    native_project_mock_source_in_original_read()
  } else {
    native_project_mock_model_in_original_read(partial, environment)
  }
  host.leave_domain_original_read(read).unwrap()
  match host.close_domain_original_read(read) {
    Ok(_) => ()
    Err(_) => {
      let value = host.observe_domain_original_read_cleanup(read).unwrap()
      fail(
        "metadata Read pending: users=" +
        value.users.to_string() +
        ",active=" +
        value.active.to_string() +
        ",blocks=" +
        value.managed_live_blocks.to_string() +
        ",bytes=" +
        value.managed_requested_bytes.to_string(),
      )
    }
  }
  host.close_domain_after_owner_ack(domain).unwrap()
  host.try_close().unwrap()
  if static_explain && !static_lookup_metadata {
    assert_eq(
      request_issue,
      Some(
        "Request.Preparation(ProgramCheck.EffectInput.Computation.Source.Requests.Capacity.Stage(2,MissingPolicy(1)))",
      ),
    )
  } else if request_issue is Some(issue) {
    fail("whole original README Native Request: " + issue)
  }
}

///|
async test "Native Project Mock actual backed Read retires Model metadata without a fabricated command platform" {
  native_project_mock_model_backed_read(false)
}

///|
async test "Native Project Mock actual backed Read closes a partial Model constructor without suppressing its refusal" {
  native_project_mock_model_backed_read(true)
}

///|
async test "Native Project Mock actual backed Read projects original Model environment once before Request checking" {
  native_project_mock_model_backed_read(false, environment=true)
}

///|
fn native_project_mock_source_in_original_read() -> Unit raise {
  // No data.json exists here. Declaration construction must not open it or
  // fabricate a Source capture, ResourceRef, ContentRef or permission.
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  assert_eq(original.sources.length(), 2)
  let salesforce = original.sources[0]
  let drive = original.sources[1]
  assert_eq(salesforce._retained_connection, "salesforce")
  assert_eq(drive._retained_connection, "drive")
  assert_eq(salesforce._retained_declaration.views.length(), 1)
  assert_eq(drive._retained_declaration.views.length(), 2)
  assert_true(
    drive._retained_declaration.view_bodies.any(wire => {
      wire.contains("\"cardinality\":\"one\"")
    }),
  )
  assert_eq(salesforce._retained_files.length(), 0)
  assert_eq(drive._retained_files.length(), 1)
  let file = drive._retained_files[0]
  assert_eq(file.listing.resource, "files")
  assert_eq(file.content.resource, "contents")
  assert_eq(file._retained_selection.resource, "files")
  assert_eq(file._retained_selection.items_path, ["drive", "files", "rows"])
  assert_eq(file._retained_selection.key_path, Some(["drive", "files", "key"]))
  assert_eq(file._retained_selection.primary_identity, "id")
  assert_eq(file._retained_identity, "id")
  assert_eq(file._retained_name, "name")
  assert_eq(file._retained_version, "version")
  assert_eq(file._retained_media_type, "media_type")
  assert_eq(file._retained_content_utf8, "content_utf8")
  assert_eq(file._retained_path, None)
  assert_eq(file._retained_limits.page.max_bytes, 1048576)
  assert_true(file._retained_selection.directory.has_suffix("/mock"))
  assert_eq(file._retained_selection.name, "data.json")
  assert_true(
    @execution.execution_capacity_retained_bytes(
      file._retained_provider.capacity(),
    ) >
    0L,
  )
  assert_eq(file._retained_physical.views[0].resource, "files")
  assert_true(original.prepare_source_declarations() is Err(AlreadyPreparing))
  assert_eq(original.sources.length(), 2)
  assert_true(original.model_profile is None)
}

///|
async test "Native Project Mock actual backed Read retains original Source declarations without reading payload" {
  native_project_mock_model_backed_read(false, sources=true)
}

///|
fn native_project_mock_source_private_field_in_original_read() -> Unit raise {
  let entry : Json = {
    "views": [
      {
        "resource": "records",
        "resource_kind": "record",
        "schema": { "id": { "type": "string", "nullable": false } },
        // This name belongs to the internal restore adapter, not the public
        // Project view. It cannot overwrite the original schema projection.
        "schema_wire": "{}",
      },
    ],
  }
  let wire = @local_host.local_project_mock_relation_input(entry).unwrap()
  assert_true(
    @row_host.restore_relation_row_declaration(
      "declared",
      "declared_file",
      "declared_file/0.1",
      wire,
      None,
    )
    is Err(@row_host.RowHostIssue::InvalidSpecification),
  )
}

///|
async test "Native Project Mock actual backed Read refuses public injection of private Source restore fields" {
  native_project_mock_model_backed_read(false, private_source_field=true)
}

///|
fn native_project_mock_source_environment_in_original_read() -> Unit raise {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let base = explain_fixture_environment()
  let source = original.prepare_source_environment(base).unwrap()
  assert_true(
    physical_equal(source, original.prepare_source_environment(base).unwrap()),
  )
  let environment = original.prepare_model_environment(source).unwrap()
  let (publication, wire) = original
    .prepare_source_publication(environment)
    .unwrap()
  let (same_publication, same_wire) = original
    .prepare_source_publication(environment)
    .unwrap()
  assert_true(physical_equal(publication, same_publication))
  assert_eq(wire, same_wire)
  assert_true(
    @source_publication.prepared_published_query_environment_matches(
      publication, environment,
    ),
  )
  assert_eq(
    @compiler_environment.member_count(
      @checked.checking_environment_wire(environment),
      SourceViews,
    ),
    3,
  )
  assert_eq(
    @compiler_environment.member_count(
      @checked.checking_environment_wire(environment),
      ModelTaskContracts,
    ),
    1,
  )
  assert_true(
    original.prepare_source_environment(explain_fixture_environment())
    is Err(ForeignOriginal),
  )
}

///|
async test "Native Project Mock actual backed Read composes original Source Model environment and publication once" {
  native_project_mock_model_backed_read(false, source_environment=true)
}

///|
// The real Command consumes its available Read before Project retention.
// No Command platform, database, Account, Project permission or Run is faked.
test "Native Project input keeps the original consuming Read current" {
  let profile = local_command_installed_profile(
    "0000000000000000000000000000000000000001", "0000000000000000000000000000000000000000000000000000000000000001",
  )
  let budget = local_command_initial_read_budget(profile).unwrap()
  let host = @initial_arena.prepare_installed_arena_host(
    profile.source,
    profile.recipe,
    1L,
    profile.arena_bytes,
    profile.host_limits,
    profile.control_bytes,
  ).unwrap()
  host.acquire().unwrap()
  let backing = host.borrow_backing().unwrap()
  host.enter_backing_borrow_scope(backing).unwrap()
  let domain = match
    host
    .prepare_domain_in_process(
      backing,
      profile.read_domain_bytes,
      profile.read_domain_limits,
    )
    .unwrap() {
    PreparedDomain(value) => value
    PendingDomain(_, _) => fail("Project consuming Read domain pending")
  }
  host.transfer_domain(domain).unwrap()
  let sqlite_domain = match
    host
    .prepare_domain_in_process(
      backing,
      profile.sqlite_domain_bytes,
      profile.sqlite_domain_limits,
    )
    .unwrap() {
    PreparedDomain(value) => value
    PendingDomain(_, _) => fail("Project consuming SQLite domain pending")
  }
  host.transfer_domain(sqlite_domain).unwrap()
  host.leave_backing_borrow_scope(backing).unwrap()
  host.return_backing_borrow(backing).unwrap()
  host.prepare_domain_read(domain).unwrap()
  host.prepare_domain_read(sqlite_domain).unwrap()
  let read = match host.prepare_domain_original_read(domain, budget).unwrap() {
    ReadyOriginalRead(value) => value
    PendingOriginalRead(_, _) => fail("Project original Read pending")
  }
  let sqlite = match
    host
    .prepare_sqlite_library(
      sqlite_domain,
      @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT").unwrap(),
      profile.sqlite_heap_bytes,
      profile.diagnostic_ceiling,
    )
    .unwrap() {
    ReadySqlite(value) => value
    PendingSqlite(_, _) => fail("Project SQLite library pending")
  }
  let pair = host.bind_local_host_resources(read, sqlite).unwrap()
  // This is the same actual handoff made by Command::acquire_runtime.
  host
  .prepare_local_host_read_consumer(
    pair,
    profile.consumer_retained_bytes,
    budget.read_execution,
  )
  .unwrap()
  |> ignore
  assert_true(
    local_project_input_read_current(host, read, Some(pair)) is Err(_),
  )
  host.enter_local_host_phase(pair, HostRead).unwrap()
  assert_true(host.require_domain_original_read_current(read) is Err(_))
  let current = local_project_input_read_current(host, read, Some(pair))
  host.leave_local_host_phase(pair).unwrap()
  assert_true(
    local_project_input_read_current(host, read, Some(pair)) is Err(_),
  )
  host.enter_local_host_phase(pair, HostSqlite).unwrap()
  assert_true(
    local_project_input_read_current(host, read, Some(pair)) is Err(_),
  )
  host.leave_local_host_phase(pair).unwrap()
  host.close_local_host_resources(pair).unwrap()
  host.close_domain_after_owner_ack(domain).unwrap()
  host.close_domain_after_owner_ack(sqlite_domain).unwrap()
  host.try_close().unwrap()
  assert_true(current is Ok(_))
}

///|
fn native_project_mock_file_bindings_in_original_read() -> Unit raise {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  let source = original.sources[1]
  // Only authored declaration copies change in these distinct input cases.
  // The actual Source payload is absent, and no replacement original is issued.
  let wire = original._retained_catalog.at(1).unwrap().1
  for variant in 0..<3 {
    let entry = @json.parse(wire)
    guard entry is Object(root) &&
      root.get("file_bindings") is Some(Array(bindings)) &&
      bindings[0] is Object(binding) &&
      root.get("data") is Some(Array(data)) &&
      data[0] is Object(physical) &&
      physical.get("schema") is Some(Object(schema)) else {
      fail("authored file binding")
    }
    if variant == 0 {
      binding["unexpected_field"] = Json::string("never-a-role")
    } else if variant == 1 {
      schema["version"] = ({ "type": "number", "nullable": false } : Json)
    } else {
      data.push(data[0])
    }
    assert_true(
      @local_host.local_project_mock_file_bindings(
        source._retained_connection,
        entry,
        source._retained_declaration,
        original._retained_data_file,
      )
      is Err(@row_host.InvalidSpecification),
    )
  }
  // The existing optional path role permits nullable String. Do not turn the
  // required identity/version/Text rules into a new path nullability law.
  let entry = @json.parse(wire)
  guard entry is Object(root) &&
    root.get("file_bindings") is Some(Array(bindings)) &&
    bindings[0] is Object(binding) &&
    root.get("data") is Some(Array(data)) &&
    data[0] is Object(physical) &&
    physical.get("schema") is Some(Object(schema)) else {
    fail("authored file binding")
  }
  binding["path_field"] = Json::string("optional_path")
  schema["optional_path"] = ({ "type": "string", "nullable": true } : Json)
  let selected = @local_host.local_project_mock_file_bindings(
    source._retained_connection,
    entry,
    source._retained_declaration,
    original._retained_data_file,
  ).unwrap()
  assert_eq(selected.length(), 1)
  assert_eq(selected[0]._retained_path, Some("optional_path"))
  assert_eq(source._retained_files[0]._retained_path, None)
}

///|
async test "Native Project Mock actual backed Read checks original physical file roles before payload" {
  native_project_mock_model_backed_read(false, file_bindings=true)
}

///|
fn native_project_mock_file_facts_in_original_read() -> Unit raise {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  match original.prepare_source_declarations() {
    Ok(_) => ()
    Err(Source(InvalidSpecification)) =>
      fail("File declaration InvalidSpecification")
    Err(Source(InvalidContracts)) => fail("File declaration InvalidContracts")
    Err(_) => fail("File declaration original unavailable")
  }
  let source = original.sources[1]
  let file = source._retained_files[0]
  let declaration = source._retained_declaration
  assert_eq(
    source._retained_scope_cid,
    @env.get_env_var("ACTQL_TEST_NATIVE_MOCK_DRIVE_SCOPE_CID").unwrap(),
  )
  assert_true(declaration.views.any(view => physical_equal(view, file.listing)))
  assert_true(declaration.views.any(view => physical_equal(view, file.content)))
  let bodies = declaration.contracts
  let listing = bodies
    .iter()
    .find_first(wire => wire.contains("file_listing"))
    .unwrap()
  let content = bodies
    .iter()
    .find_first(wire => wire.contains("file_content"))
    .unwrap()
  let capture_rows = @local_host.local_project_mock_file_limits().page.max_rows
  assert_true(listing.contains("\"max_listing_items\":\{capture_rows}"))
  assert_true(listing.contains("\"max_examined_items\":\{capture_rows}"))
  assert_true(listing.contains("\"max_listing_pages\":1"))
  assert_true(listing.contains("\"max_request_attempts\":1"))
  assert_true(listing.contains("\"max_listing_bytes\":1048576"))
  assert_true(listing.contains("\"max_listing_duration_ms\":30000"))
  assert_true(listing.contains("\"maximum_path_length\":4096"))
  assert_true(listing.contains(source._retained_scope_cid))
  assert_true(listing.contains(file.listing.carrier_schema_cid))
  assert_true(content.contains(source._retained_scope_cid))
  assert_true(content.contains(file.content.carrier_schema_cid))
  assert_true(content.contains("\"complete_per_requested_key\""))
  assert_true(content.contains("\"max_rows_per_key\":1"))
  assert_true(content.contains("\"max_pages_per_request\":1"))
  assert_true(content.contains("\"max_response_bytes_per_page\":1048576"))
  // The authored correlation is one, not a replacement zero-or-one fixture.
  assert_true(
    declaration.view_bodies.any(wire => wire.contains("\"cardinality\":\"one\"")),
  )
  assert_true(content.contains("\"exact_stored_bytes\""))
  // Complete facts still go through the same Environment/publication reader.
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let source_environment = original
    .prepare_source_environment(explain_fixture_environment())
    .unwrap()
  let environment = original
    .prepare_model_environment(source_environment)
    .unwrap()
  original.prepare_source_publication(environment).unwrap() |> ignore
  // Construction must not rewrite the originally admitted public catalogue.
  let (_, wire) = original._retained_catalog.at(1).unwrap()
  assert_false(wire.contains("max_listing_items"))
}

///|
async test "Native Project Mock actual backed Read binds File facts to original schemas and physical limits" {
  native_project_mock_model_backed_read(false, file_facts=true)
}

///|
// Retain the README fixture's own listing implementation before the
// declaration owner captures its readers and lookup policy.
fn bind_native_mock_readme_listing(
  original : LocalProjectMockDeclarations,
) -> Unit {
  original.file_sources = Some([
    @local_host.local_project_mock_file_source(
      original.sources[1],
      "sha256:" + "8".repeat(64),
    ).unwrap(),
  ])
}

///|
// Explicit immutable installation DATA ports exercise the SAME pure projection
// used after the normal Runtime/Account observations. They are not a Host,
// Account/capture, Runtime acquisition or normal installation qualification.
fn native_project_mock_write_mapping_in_original_read(
  static_disclosure~ : Bool = false,
) -> Unit raise {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  let source = original.sources[0]
  assert_eq(source._retained_writes.length(), 1)
  assert_eq(original.sources[1]._retained_writes.length(), 0)
  let write = source._retained_writes[0]
  assert_eq(write.aliases, ["salesforce.Opportunity"])
  assert_eq(write.observe_permission, "salesforce:record:observe")
  guard @json.parse(write.mapping.body) is Object(mapping) &&
    mapping.get("primary_identity") == Some(Json::string("id")) &&
    mapping.get("target_schema") is Some(Object(schema)) &&
    schema.get("fields") is Some(Object(fields)) &&
    fields.get("NextStep") is Some(Object(next_step)) else {
    fail("original complete UPDATE Mapping")
  }
  assert_eq(next_step.get("nullable"), Some(Json::boolean(true)))
  assert_true(
    fields.contains("id") &&
    fields.contains("name") &&
    fields.contains("StageName"),
  )
  assert_true(
    @local_host.native_local_file_effect_update_aliases(
      original.live_write_installations(),
      None,
    ).is_empty(),
  )
  let projected = local_project_mock_write_installations(
    source,
    "sha256:" + "d".repeat(64),
    "sha256:" + "8".repeat(64),
  ).unwrap()
  assert_eq(projected.length(), 1)
  assert_true(physical_equal(projected[0].write, write))
  assert_true(physical_equal(projected[0]._retained_source, source))
  original.write_installations = Some(projected)
  bind_native_mock_readme_listing(original)
  assert_true(original.file_lookup_policy() is Some(_))
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let source_environment = original
    .prepare_source_environment(explain_fixture_environment())
    .unwrap()
  let environment = original
    .prepare_model_environment(source_environment)
    .unwrap()
  assert_eq(
    @compiler_environment.member_count(
      @checked.checking_environment_wire(environment),
      MappingContracts,
    ),
    1,
  )
  let (publication, wire) = original
    .prepare_source_publication(environment)
    .unwrap()
  assert_true(wire.contains(projected[0].binding))
  assert_true(wire.contains(projected[0].owner.0))
  assert_true(wire.contains("\"drive.files\""))
  if static_disclosure {
    let mut observations = 0
    let mut originals = true
    let (_, hidden) = original
      .prepare_source_publication(
        environment,
        visible=Some((selected, resource) => {
          originals = originals &&
            original.sources.any(source => physical_equal(source, selected)) &&
            !resource.is_empty()
          observations += 1
          false
        }),
      )
      .unwrap()
    assert_true(observations > 0)
    assert_true(originals)
    guard local_project_mock_json(hidden) is Object(body) else {
      fail("original filtered publication")
    }
    assert_eq(body.get("aliases"), Some(Json::array([])))
    assert_eq(body.get("updateTargets"), Some(Json::array([])))
    let (_, disclosed) = original
      .prepare_source_publication(environment, visible=Some((_, _) => true))
      .unwrap()
    assert_eq(disclosed, wire)
    let (same, same_wire) = original
      .prepare_source_publication(environment)
      .unwrap()
    assert_true(physical_equal(same, publication))
    assert_eq(same_wire, wire)
    original.retire_originals().unwrap() |> ignore
    assert_true(original.write_installations is None)
    assert_true(
      @local_host.native_local_file_effect_update_aliases(
        original.live_write_installations(),
        None,
      ).is_empty(),
    )
    return
  }
  let document = local_project_required_declaration(
    original._retained_project,
    Some("deal-review.aql"),
  ).unwrap()
  let (lowered, _) = match
    @source_publication.lower_prepared_published_query(
      publication,
      environment,
      document,
      @frontend.Text,
      None,
      public_primary=true,
    ) {
    Ok(value) => value
    Err(Frontend(QueryLowering(UpdateTargetBinding(issue)))) =>
      fail("original UPDATE: " + @debug.to_string(issue))
    Err(_) => fail("original full README lowerer")
  }
  assert_true(lowered.program is Some(_))
  assert_true(lowered.update_targets is Some(_))
  assert_true(lowered.document.contains("model-task:deal-review.v1"))
  assert_true(lowered.document.contains("StageName"))
  // Strict authored-spec refusal stays before the Common Mapping constructor.
  let (_, wire) = original._retained_catalog.at(0).unwrap()
  for variant in 0..<2 {
    guard @json.parse(wire) is Object(body) &&
      body.get("writes") is Some(Array(writes)) &&
      writes[0] is Object(spec) else {
      fail("original authored write spec")
    }
    if variant == 0 {
      spec["extra"] = Json::boolean(true)
    } else {
      spec["primary_identity"] = Json::string("name")
    }
    assert_true(
      @local_host.local_project_mock_write_declarations(
        Json::object(body),
        source._retained_declaration,
      )
      is Err(_),
    )
  }
  original.retire_originals().unwrap() |> ignore
  assert_true(original.write_installations is None)
  assert_true(
    @local_host.native_local_file_effect_update_aliases(
      original.live_write_installations(),
      None,
    ).is_empty(),
  )
}

///|
async test "Native Project Mock original UPDATE Mapping and selected metadata preserve full README lowering" {
  native_project_mock_model_backed_read(false, write_mapping=true)
}

///|
test "Native Mock Mapping carries only an explicit nullable write field" {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  let source = original.sources[0]
  let (_, wire) = original._retained_catalog.at(0).unwrap()
  guard @json.parse(wire) is Object(entry) &&
    entry.get("writes") is Some(Array(writes)) &&
    writes[0] is Object(write) else {
    fail("original Opportunity write declaration")
  }
  let declaration = source._retained_declaration
  let legacy = source._retained_writes[0].mapping
  write["write_null_fields"] = Json::array([Json::string("NextStep")])
  let mapped = @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    ).unwrap()[0].mapping
  assert_true(mapped.mapping_cid != legacy.mapping_cid)
  assert_true(
    mapped.body.contains(
      "\"NextStep\":{\"field\":\"NextStep\",\"null_behavior\":\"write_null\"}",
    ),
  )
  assert_true(
    mapped.body.contains(
      "\"StageName\":{\"field\":\"StageName\",\"null_behavior\":\"reject\"}",
    ),
  )
  for
    fields in [["NextStep", "NextStep"], ["id"], ["StageName"], ["undeclared"]] {
    write["write_null_fields"] = Json::array(fields.map(Json::string))
    assert_true(
      @local_host.local_project_mock_write_declarations(
        Json::object(entry),
        declaration,
      )
      is Err(_),
    )
  }
  write["write_null_fields"] = Json::array([Json::string("NextStep")])
  write["update_fields"] = Json::array([Json::string("StageName")])
  let subset = @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    ).unwrap()[0]
  assert_eq(subset.writable_fields.length(), legacy.write_fields.length())
  assert_true(
    legacy.write_fields.all(name => subset.writable_fields.contains(name)),
  )
  assert_eq(subset.mapping.write_fields, ["StageName"])
  assert_true(
    subset.mapping.body.contains(
      "\"row_mapping\":{\"StageName\":{\"field\":\"StageName\",\"null_behavior\":\"reject\"}}",
    ),
  )
  write["update_fields"] = Json::array([Json::string("NextStep")])
  let clear = @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    ).unwrap()[0].mapping
  assert_eq(clear.write_fields, ["NextStep"])
  assert_true(
    clear.body.contains(
      "\"row_mapping\":{\"NextStep\":{\"field\":\"NextStep\",\"null_behavior\":\"write_null\"}}",
    ),
  )
  for fields in [[], ["id"], ["undeclared"], ["NextStep", "NextStep"]] {
    write["update_fields"] = Json::array(fields.map(Json::string))
    assert_true(
      @local_host.local_project_mock_write_declarations(
        Json::object(entry),
        declaration,
      )
      is Err(InvalidSpecification),
    )
  }
  ignore(write.remove("update_fields"))
  ignore(write.remove("write_null_fields"))
  write["operation"] = Json::string("update")
  let explicit = @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    ).unwrap()[0]
  assert_eq(explicit.mapping.body, legacy.body)

  write["operation"] = Json::string("delete")
  write["permission"] = Json::string("salesforce:record:delete")
  assert_true(
    @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    )
    is Err(InvalidSpecification),
  )
  ignore(write.remove("writable_fields"))
  let removal = @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    ).unwrap()[0]
  assert_true(removal.writable_fields.is_empty())
  assert_true(removal.mapping.write_fields.is_empty())
  assert_true(removal.mapping.mapping_cid != legacy.mapping_cid)
  assert_true(
    removal.mapping.body.contains(
      "\"permission_rules\":[{\"effect_kind\":\"delete\",\"permissions\":[\"salesforce:record:delete\"],\"selector_class\":\"id\",\"write_fields\":[]}]",
    ),
  )
  for forbidden in ["writable_fields", "write_null_fields", "update_fields"] {
    write[forbidden] = Json::array([])
    assert_true(
      @local_host.local_project_mock_write_declarations(
        Json::object(entry),
        declaration,
      )
      is Err(InvalidSpecification),
    )
    ignore(write.remove(forbidden))
  }
  write["operation"] = Json::string("create")
  assert_true(
    @local_host.local_project_mock_write_declarations(
      Json::object(entry),
      declaration,
    )
    is Err(InvalidSpecification),
  )
}

///|
fn native_project_mock_file_references_in_original_read() -> Unit raise {
  let project = native_project_mock_model_fixture("deal-review-missing")
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  let declaration = project.sources[1]
  let binding = declaration._retained_files[0]
  // Explicit immutable authority metadata for this component only. The
  // production caller obtains it from the original adopted Journal Read.
  let source = @local_host.local_project_mock_file_source(
    declaration,
    "sha256:" + "8".repeat(64),
  ).unwrap()
  project.file_sources = Some([source])
  assert_eq(source.references.known.unwrap().length(), 0)
  let (provider, selected_binding) = source._retained_listings[0]
  assert_true(physical_equal(selected_binding, binding))
  assert_true(
    @execution.execution_capacity_retained_bytes(provider.capacity()) > 0L,
  )
  let raw = @env.get_env_var("ACTQL_TEST_NATIVE_MOCK_FILE_DATA").unwrap()
  let document = @row_host.admit_relation_document(
    @utf8.encode(raw),
    binding._retained_limits.page,
    binding._retained_limits.max_work,
  ).unwrap()
  let fields : @row_file.NativeRelationFileListingFields = {
    name: binding._retained_name,
    version: binding._retained_version,
    media_type: binding._retained_media_type,
    path: binding._retained_path,
  }
  let calls = Ref(0)
  let page = @row_file.project_native_relation_file_listing_page(
    binding._retained_provider,
    document,
    fields,
    identity => {
      calls.val += 1
      source.references.observe_identity(
        source._retained_issuer,
        source._retained_contract,
        binding,
        identity,
      )
    },
  ).unwrap()
  assert_eq(calls.val, 2)
  assert_eq(source.references.known.unwrap().length(), 2)
  let first = source.references.known.unwrap()[0].value.unwrap()
  guard first.value is @admitted.Reference(reference) else {
    fail("original file reference")
  }
  assert_eq(
    @admitted.reference_identity_cid(reference),
    @env.get_env_var("ACTQL_TEST_NATIVE_MOCK_FIRST_RESOURCE_CID").unwrap(),
  )
  assert_eq(
    (source._retained_resolve_identity)(binding, reference),
    Some("file-acme-notes"),
  )
  assert_true(@admitted.reference_available(reference))
  let repeated = source.references
    .observe_identity(
      source._retained_issuer,
      source._retained_contract,
      binding,
      "file-acme-notes",
    )
    .unwrap()
  assert_true(physical_equal(first, repeated))
  assert_eq(source.references.known.unwrap().length(), 2)
  assert_true(@utf8.decode(page).contains(@admitted.reference_wire(reference)))
  // Equal wire and an independent issuer are not this Source's occurrence.
  let foreign = @admitted.issue_reference(
    @admitted.bind_reference_issuer((_, _) => true, _ => true),
    first.contract,
    @admitted.reference_wire(reference),
    { max_bytes: 4096, max_nodes: 64, max_depth: 4, max_text_units: 4096, },
  ).unwrap()
  guard foreign.value is @admitted.Reference(foreign_ref) else {
    fail("foreign fixture reference")
  }
  assert_eq((source._retained_resolve_identity)(binding, foreign_ref), None)
  let copied = { ..binding, }
  assert_eq((source._retained_resolve_identity)(copied, reference), None)
  // This Source may not mint an unknown reference through its raw issuer.
  let unknown = @admitted.reference_wire(reference).replace(
    old=@admitted.reference_identity_cid(reference),
    new="sha256:" + "9".repeat(64),
  )
  assert_true(
    @admitted.issue_reference(
      source._retained_issuer,
      first.contract,
      unknown,
      { max_bytes: 4096, max_nodes: 64, max_depth: 4, max_text_units: 4096, },
    )
    is Err(IssuerRejected),
  )
  assert_true(@row_host.discard_relation_document_original(document))
  project.retire_originals().unwrap() |> ignore
  assert_true(project.file_sources is None)
  assert_true(source.references.known is None)
  assert_true(!@admitted.reference_available(reference))
  assert_eq((source._retained_resolve_identity)(binding, reference), None)
  assert_true(
    source.references.observe_identity(
      source._retained_issuer,
      source._retained_contract,
      binding,
      "file-acme-notes",
    )
    is Err(ForeignOriginal),
  )
}

///|
async test "Native Project Mock original file listing issuer resolves only its observed identities and retires escaped refs" {
  native_project_mock_model_backed_read(false, file_references=true)
}

///|
async test "Native Project Mock retains its original admitted implementation before Graph compilation" {
  native_project_mock_model_backed_read(false, environment=true)
}

///|
fn native_project_mock_account_in_original_read() -> Unit raise {
  // Exercise the actual adoption declaration selection under the same physical
  // metadata Read. This does not open a Host or authenticate Account custody.
  let original = native_project_mock_model_fixture(
    "deal-review",
    operation="adopt",
  )
  defer original.retire()
  assert_true(
    original.account_subjects(_ => true) is Some(Err(ForeignOriginal)),
  )
  original.prepare_source_declarations().unwrap()
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  assert_true(original.account_subjects(_ => false) is None)
  let (subjects, targets) = original
    .account_subjects(_ => true)
    .unwrap()
    .unwrap()
  assert_eq(targets, [("salesforce", "Opportunity")])
  assert_eq(subjects.sources.length(), 3)
  for
    subject in [
      ("salesforce", "Opportunity"),
      ("drive", "files"),
      ("drive", "contents"),
    ] {
    assert_true(subjects.sources.contains(subject))
  }
  assert_eq(subjects.model_tasks.length(), 1)
  assert_eq(
    subjects.model_tasks[0],
    @compiler_environment.normalized_public_model_task_materials(
      original.models[0].normalized.unwrap(),
    ).1,
  )
  assert_eq(subjects.update_target, Some(("salesforce", "Opportunity")))
  let account = @authorization.admit_account_configuration_json(
    @authorization.local_mock_account_configuration(subjects).unwrap(),
  ).unwrap()
  for subject in subjects.sources {
    assert_true(
      @authorization.evaluate_account(account, {
        principal: "local-cli",
        connection: subject.0,
        resource: subject.1,
        operation: "read",
      })
      is @authorization.Allow(_),
    )
  }
  assert_true(
    @authorization.evaluate_account(account, {
      principal: "local-cli",
      connection: "mock",
      resource: subjects.model_tasks[0],
      operation: "infer",
    })
    is @authorization.Allow(_),
  )
  assert_true(
    @authorization.evaluate_account(account, {
      principal: "local-cli",
      connection: "salesforce",
      resource: "Opportunity",
      operation: "effect",
    })
    is @authorization.Delegate(_),
  )
  assert_true(
    @authorization.evaluate_account(account, {
      principal: "local-cli",
      connection: "drive",
      resource: "other",
      operation: "read",
    })
    is @authorization.Deny(_),
  )
  original.retire()
  assert_true(
    original.account_subjects(_ => true) is Some(Err(ForeignOriginal)),
  )
}

///|
fn native_project_mock_plural_account_in_original_read() -> Unit raise {
  let original = native_project_mock_model_fixture(
    "deal-review-plural",
    operation="adopt",
  )
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let calls = Ref(0)
  let (subjects, targets) = original
    .account_subjects(_ => {
      calls.val += 1
      true
    })
    .unwrap()
    .unwrap()
  assert_eq(calls.val, 1)
  let expected = [
    ("salesforce", "Opportunity"),
    ("salesforce", "Contacts"),
    ("outreach", "Leads"),
  ]
  assert_eq(targets.length(), expected.length())
  assert_true(subjects.update_target is None)
  for target in expected {
    assert_true(targets.contains(target))
    assert_true(subjects.sources.contains(target))
  }
  assert_true(subjects.sources.contains(("outreach", "Control")))
  assert_false(targets.contains(("outreach", "Control")))
  let contacts = original.sources
    .iter()
    .find_first(source => source._retained_connection == "salesforce")
    .unwrap()._retained_rows
    .iter()
    .find_first(row => row.view.resource == "Contacts")
    .unwrap()._retained_selection
  let leads = original.sources
    .iter()
    .find_first(source => source._retained_connection == "outreach")
    .unwrap()._retained_rows
    .iter()
    .find_first(row => row.view.resource == "Leads")
    .unwrap()._retained_selection
  assert_eq(contacts.directory, leads.directory)
  assert_eq(contacts.name, leads.name)
  assert_eq(contacts.primary_identity, "contact_key")
  assert_eq(leads.primary_identity, "lead_key")
  assert_eq(contacts.items_path, ["crossover", "directory", "rows"])
  assert_eq(leads.items_path, ["crossover", "inbox", "rows"])
}

///|
fn native_project_mock_refuse_overlapping_writes() -> Unit raise {
  for name in ["deal-review-overlapping-writes", "deal-review-nested-writes"] {
    let original = native_project_mock_model_fixture(name, operation="adopt")
    defer original.retire()
    assert_true(
      original.prepare_source_declarations()
      is Err(OverlappingWritableCollections),
    )
    assert_true(
      original.prepare_source_declarations()
      is Err(OverlappingWritableCollections),
    )
    let account_attempts = Ref(0)
    assert_true(
      original.account_subjects(_ => {
        account_attempts.val += 1
        false
      })
      is Some(Err(ForeignOriginal)),
    )
    assert_eq(account_attempts.val, 0)
  }
}

///|
async test "Native Mock first adoption retains only the original Project Account subjects" {
  native_project_mock_model_backed_read(false, account_initialization=true)
  native_project_mock_refuse_overlapping_writes()
}

///|
// Same ordinary finite Read/SQLite declarations, actual original components
// and original adopted Account. This component does not supply a packaged
// Runtime, Model dispatch, Preview, grant, business Run or Saved acceptance.
test "Native Mock Account opens its original consuming Journal Read before Model dispatch" {
  let snapshot = @run_host.client_local_product_sdk_settings().journal_snapshot_bytes
  let profile = local_command_installed_profile(
    "0000000000000000000000000000000000000001",
    "0000000000000000000000000000000000000000000000000000000000000001",
    shared_journal_wal=true,
    publication_snapshot_bytes=Some(snapshot),
  )
  let storage = quote_local_command_native_storage(profile).unwrap()
  let host = @initial_arena.prepare_installed_arena_host(
    profile.source,
    profile.recipe,
    1L,
    profile.arena_bytes,
    profile.host_limits,
    profile.control_bytes,
    journal_shared_wal_bytes=storage.journal_shared_wal_bytes,
  ).native_mock_journal_required("prepare original Host")
  host.acquire().native_mock_journal_required("acquire original Host")
  let backing = host
    .borrow_backing()
    .native_mock_journal_required("borrow original backing")
  host
  .enter_backing_borrow_scope(backing)
  .native_mock_journal_required("enter backing borrow")
  let read_domain = match
    host
    .prepare_domain_in_process(
      backing,
      profile.read_domain_bytes,
      profile.read_domain_limits,
    )
    .native_mock_journal_required("prepare original Read domain") {
    @initial_arena.PreparedDomain(value) => value
    @initial_arena.PendingDomain(_, _) =>
      fail("original Journal Read domain pending")
  }
  host
  .transfer_domain(read_domain)
  .native_mock_journal_required("transfer Read domain")
  let sql_domain = match
    host
    .prepare_domain_in_process(
      backing,
      profile.sqlite_domain_bytes,
      profile.sqlite_domain_limits,
    )
    .native_mock_journal_required("prepare original SQLite domain") {
    @initial_arena.PreparedDomain(value) => value
    @initial_arena.PendingDomain(_, _) =>
      fail("original Journal SQLite domain pending")
  }
  host
  .transfer_domain(sql_domain)
  .native_mock_journal_required("transfer SQLite domain")
  host
  .leave_backing_borrow_scope(backing)
  .native_mock_journal_required("leave backing borrow")
  host
  .return_backing_borrow(backing)
  .native_mock_journal_required("return backing borrow")
  let budget = local_command_initial_read_budget(profile).unwrap()
  host
  .prepare_domain_read(
    read_domain,
    execution_ceiling=match profile.native_storage.read_selection {
      CommandReadFiniteFacility(value) => value
    },
  )
  .native_mock_journal_required("select original Read ceiling")
  host
  .prepare_domain_read(
    sql_domain,
    execution_ceiling=match profile.native_storage.sqlite_domain_selection {
      CommandSqliteDomainFiniteFacility(value) => value
    },
  )
  .native_mock_journal_required("select original SQLite ceiling")
  let read = match
    host
    .prepare_domain_original_read(read_domain, budget)
    .native_mock_journal_required("prepare original consuming Read") {
    @initial_arena.ReadyOriginalRead(value) => value
    @initial_arena.PendingOriginalRead(_, _) =>
      fail("original consuming Read pending")
  }
  let sqlite = match
    host
    .prepare_sqlite_library(
      sql_domain,
      @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT").native_mock_journal_required(
        "select SQLite component",
      ),
      profile.sqlite_heap_bytes,
      profile.diagnostic_ceiling,
    )
    .native_mock_journal_required("prepare SQLite Library") {
    @initial_arena.ReadySqlite(value) => value
    @initial_arena.PendingSqlite(_, issue) =>
      fail(
        "original SQLite component pending: " +
        command_preparation_cleanup_cause(CommandSqlite(issue)),
      )
  }
  let pair = host
    .bind_local_host_resources(read, sqlite)
    .native_mock_journal_required("bind original Read/SQLite pair")
  let consumer = host
    .prepare_local_host_read_consumer(
      pair,
      profile.consumer_retained_bytes,
      Int64::min(profile.consumer_execution_bytes, budget.read_execution),
    )
    .native_mock_journal_required("prepare original consumer")
  let control = host
    .prepare_local_host_read_crypto_control(pair, read)
    .native_mock_journal_required("retain original Crypto control")
  native_mock_original_journal_body(host, pair, read, control, profile)
  // All caller aliases from the body retire before its original pair. The
  // existing owners, not process exit or our booleans, supply these ACKs.
  host
  .close_local_host_resources(pair)
  .native_mock_journal_required("close original Read/SQLite pair")
  host
  .close_domain_after_owner_ack(read_domain)
  .native_mock_journal_required("close Read domain after ACK")
  host
  .close_domain_after_owner_ack(sql_domain)
  .native_mock_journal_required("close SQLite domain after ACK")
  host.try_close().native_mock_journal_required("close original Host")
  ignore(consumer)
}

///|
fn native_mock_original_journal_body(
  arena : @initial_arena.InstalledArenaHost,
  pair : @initial_arena.InstalledArenaLocalHostResources,
  read : @initial_arena.InstalledArenaOriginalRead,
  control : @initial_arena.InstalledArenaCryptoComponent,
  profile : LocalCommandPreparationProfile,
) -> Unit raise {
  arena
  .enter_local_host_phase(pair, @initial_arena.HostRead)
  .native_mock_journal_required("enter original Read")
  let component = match
    arena
    .prepare_local_host_read_crypto(
      pair,
      read,
      @env.get_env_var("ACTQL_TEST_CRYPTO_COMPONENT").native_mock_journal_required(
        "select Crypto component",
      ),
      profile.crypto_heap_bytes,
      profile.diagnostic_ceiling,
    )
    .native_mock_journal_required("prepare original Crypto component") {
    @initial_arena.ReadyCrypto(value) => value
    @initial_arena.PendingCrypto(_, _) =>
      fail("original Crypto component pending")
  }
  assert_true(physical_equal(component, control))
  let original_crypto = arena
    .current_crypto_component(component)
    .native_mock_journal_required("borrow original Crypto component")
  let crypto = match
    original_crypto
    .new_library()
    .native_mock_journal_required("prepare original Crypto Library") {
    @local_crypto.ReadyCryptoLibrary(value) => value
    @local_crypto.PendingCryptoLibrary(_, _) =>
      fail("original Crypto Library pending")
  }
  let original = native_project_mock_model_fixture("deal-review")
  original
  .prepare_source_declarations()
  .native_mock_journal_required("prepare original Source declarations")
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .native_mock_journal_required("prepare original Model metadata")
  let (subjects, _) = original
    .account_subjects(_ => true)
    .native_mock_journal_required("fund original Account subjects")
    .native_mock_journal_required("retain original Account subjects")
  let path = @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").native_mock_journal_required(
    "select fresh process root",
  )
  let originals = @run_host.client_local_product_finite_originals(
    path + "/product",
    @env.get_env_var("ACTQL_TEST_SQLITE_COMPONENT").native_mock_journal_required(
      "select original SQLite path",
    ),
    @env.get_env_var("ACTQL_TEST_CRYPTO_COMPONENT").native_mock_journal_required(
      "select original Crypto path",
    ),
    "2026-10-12T00:00:00.000Z",
    @run_host.client_local_product_assets(),
    shared_journal=true,
    mock=Some(subjects),
  ).native_mock_journal_required("prepare original Product files")
  let product = @local_host.prepare_native_local_product_configuration_capture_in_current_read_context(
    path,
    "product",
    profile.diagnostic_ceiling,
  ).native_mock_journal_required("retain original Product capture")
  product
  .stage_installation_configuration(originals)
  .native_mock_journal_required("stage original Product configuration")
  let adoption = @local_host.prepare_native_local_initial_adoption_capture_in_current_read_context(
    {
      parent_path: path + "/product",
      state_name: @run_host.client_local_journal_state_directory(),
      source_path: path + "/product/source",
      source_name: "account.json",
      account_id: "local-cli",
      configuration_files: originals.filter_map(original => {
        if original.0 == "account.json" {
          None
        } else {
          Some(original.0)
        }
      }),
      managed_root_path: Some(path + "/product/results"),
    },
    crypto,
    profile.diagnostic_ceiling,
  ).native_mock_journal_required("retain original first adoption")
  assert_true(
    adoption
    .open(
      product=Some(product),
      canonical_journal=true,
      journal_open=Some(@local_journal.open_host_journal),
    )
    .issue()
    is None,
  )
  // Match the real first-use command. Only the original fresh Session may
  // consume its initializer; an existing-only Journal cannot stand in for it.
  let material = adoption
    .original_session()
    .native_mock_journal_required("retain original adoption Session")
    .create_initial_signing_material(crypto)
    .native_mock_journal_required("create original first signing material")
  let capture = adoption
    .capture_initial_command_journal_with_original_resources(
      arena,
      pair,
      read,
      material,
      @run_host.client_local_default_signing_bootstrap_policy(),
      100.0,
      32, // This fixture selects its own finite Journal policy.
      profile.native_storage.max_snapshot_bytes,
    )
    .native_mock_journal_required("retain original initial Journal capture")
  arena
  .leave_local_host_phase(pair)
  .native_mock_journal_required("leave initial Read")
  let read_counts = Ref(None)
  let scope_digest_counts = Ref(None)
  let observed = native_mock_journal_adoption_result(
    capture.with_original_read(_ => {
      let account = match capture.configuration_in_original_read() {
        Ok(value) => value
        Err(_) => return None
      }
      let scope = match
        capture.authority_scope_cid_in_original_read("local-cli", "mock") {
        Ok(value) => value
        Err(_) => return None
      }
      let source_before = native_approval_counter(37)
      let admission_before = native_approval_counter(33)
      let package_before = native_approval_counter(16)
      let sql_before = native_approval_counter(1)
      let digest_before = native_approval_counter(26)
      for _ in 0..<3 {
        guard capture.configuration_in_original_read() is Ok(same) &&
          same.configuration_cid() == account.configuration_cid() &&
          capture.authority_scope_cid_in_original_read("local-cli", "mock")
          is Ok(same_scope) &&
          same_scope == scope else {
          return None
        }
        guard capture
          .original_host()
          .unwrap()
          .authority_scope_cid(
            "local-cli",
            "mock",
            crypto,
            capture=Some(capture),
          )
          is Ok(host_scope) &&
          host_scope == scope else {
          return None
        }
      }
      scope_digest_counts.val = Some(
        (digest_before, native_approval_counter(26)),
      )
      read_counts.val = Some(
        (
          source_before,
          admission_before,
          package_before,
          sql_before,
          native_approval_counter(37),
          native_approval_counter(33),
          native_approval_counter(16),
          native_approval_counter(1),
        ),
      )
      let allow = @authorization.evaluate_account(account, {
          principal: "local-cli",
          connection: "mock",
          resource: subjects.model_tasks[0],
          operation: "infer",
        })
        is @authorization.Allow(_)
      let delegated = @authorization.evaluate_account(account, {
          principal: "local-cli",
          connection: "salesforce",
          resource: "Opportunity",
          operation: "effect",
        })
        is @authorization.Delegate(_)
      Some((account.configuration_cid(), allow, delegated))
    }),
    "actual original captured Journal Read",
  )
  guard observed is Some((configuration, allow, delegated)) else {
    fail("same adopted Account unavailable inside captured Read")
  }
  assert_true(allow && delegated)
  let (digest_before, digest_after) = scope_digest_counts.val.unwrap()
  assert_eq(digest_after - digest_before, 0L)
  assert_true(
    capture
    .original_host()
    .unwrap()
    .authority_scope_cid("local-cli", "mock", crypto, capture=Some(capture))
    is Err(@local_host.OriginalResourceScopePending),
  )
  assert_true(configuration.has_prefix("sha256:"))
  let (
    source_before,
    admission_before,
    package_before,
    sql_before,
    source_after,
    admission_after,
    package_after,
    sql_after,
  ) = read_counts.val.unwrap()
  assert_true(source_before > 0L && admission_before > 0L && sql_before > 0L)
  assert_eq(source_after - source_before, 0L)
  assert_eq(admission_after - admission_before, 0L)
  assert_eq(package_after - package_before, 0L)
  // These are DATA projections from an already admitted immutable material.
  // The real signing/current SQL bounds belong to the normal approval case,
  // whose original Store operation this Read-only fixture does not acquire.
  assert_eq(sql_after - sql_before, 0L)
  assert_true(capture.configuration_in_original_read() is Err(_))
  let source_before = native_approval_counter(37)
  let admission_before = native_approval_counter(33)
  native_mock_journal_adoption_result(
    capture.with_original_read(_ => {
      capture.authority_scope_cid_in_original_read("local-cli", "mock")
    }),
    "new public Read revalidates original material",
  )
  |> native_mock_journal_adoption_result("fresh scope original")
  |> ignore
  assert_true(native_approval_counter(37) > source_before)
  assert_eq(native_approval_counter(33) - admission_before, 1L)
  // A real independently held Writer changes the original Source between
  // public operations. The next entry must refuse before its callback, and
  // cleanup must still retire that SAME original pair without a new grant.
  arena
  .enter_local_host_phase(pair, @initial_arena.HostRead)
  .native_mock_journal_required("enter Source mutation Read")
  let changed_root = @local_filesystem.open_root_in_current_read_context_with_custody(
    path + "/product/source",
    profile.diagnostic_ceiling,
    private_root=true,
  ).native_mock_journal_required("open actual Source mutation Root")
  let observed_account = changed_root
    .observe_file("account.json")
    .native_mock_journal_required("observe original Account Source")
  let write_lock = changed_root
    .acquire_exclusive_lock_with_custody("account.json.actql-write.lock")
    .native_mock_journal_required("hold original Source write lock")
  let writer = changed_root
    .create_writer("changed-account.stage", 4096L)
    .native_mock_journal_required("prepare Source mutation Writer")
  writer.append(b"{}").native_mock_journal_required("write changed Source")
  writer
  .replace_observed_file(observed_account, write_lock)
  .native_mock_journal_required("replace actual Source original")
  |> ignore
  writer
  .close_retaining_files()
  .native_mock_journal_required("close Source Writer")
  write_lock
  .close_checked()
  .native_mock_journal_required("close Source write lock")
  changed_root
  .close()
  .native_mock_journal_required("close Source mutation Root")
  arena
  .leave_local_host_phase(pair)
  .native_mock_journal_required("leave Source mutation Read")
  let callback_calls = Ref(0)
  assert_true(
    capture.with_original_read(_ => callback_calls.val += 1) is Err(_),
  )
  assert_eq(callback_calls.val, 0)
  assert_true(capture.close().issue() is None)
  // Journal close selects cleanup-only custody. Match the ordinary caller:
  // retire the remaining Read aliases in that SAME cleanup frame.
  arena
  .enter_local_host_cleanup(pair, @initial_arena.HostRead)
  .native_mock_journal_required("enter original cleanup Read")
  original.retire()
  assert_true(adoption.close().issue() is None)
  product.close().native_mock_journal_required("close original Product")
  crypto
  .close_checked()
  .native_mock_journal_required("close original Crypto Library")
  arena
  .close_local_host_read_crypto_component(pair, read, component)
  .native_mock_journal_required("close same-frame original Crypto component")
  original_crypto
  .close_checked()
  .native_mock_journal_required("observe original component close")
  arena
  .leave_local_host_phase(pair)
  .native_mock_journal_required("leave original cleanup Read")
}

///|
fn[T] native_mock_journal_adoption_result(
  value : Result[T, @local_host.NativeLocalAdoptionIssue],
  stage : String,
) -> T raise {
  match value {
    Ok(value) => value
    Err(issue) =>
      fail(
        stage + ": " + command_preparation_cleanup_cause(CommandAdoption(issue)),
      )
  }
}

///|
fn[T, E] Result::native_mock_journal_required(
  self : Result[T, E],
  stage : String,
) -> T raise {
  match self {
    Ok(value) => value
    Err(_) => fail(stage)
  }
}

///|
fn[T] Option::native_mock_journal_required(
  self : T?,
  stage : String,
) -> T raise {
  match self {
    Some(value) => value
    None => fail(stage)
  }
}

///|
// Existing opt-in diagnostics, read only. No reset or test-only admission path.
extern "C" fn native_approval_counter_raw(tag : Int32) -> Int64 = "actql_native_timing_counter_value"

///|
fn native_approval_counter(tag : Int32) -> Int64 {
  native_approval_counter_raw(tag)
}

///|
// The callback is explicit metadata-disclosure DATA, not an Account Allow.
// The real original Read and Mapping constructor still own their lifetimes.
async test "Native static Source and UPDATE disclosure preserves unfiltered original publication and retirement" {
  native_project_mock_model_backed_read(false, static_disclosure=true)
}

///|
fn local_project_mock_write_installations(
  source : LocalProjectMockSourceDeclaration,
  runtime_cid : String,
  scope : String,
) -> Result[
  Array[LocalProjectMockWriteInstallation],
  LocalProjectMockModelIssue,
] {
  @local_host.local_project_mock_write_installations(source, runtime_cid, scope).map_err(issue => {
      match issue {
        Source(cause) | Listing(cause) => Source(cause)
        Authority(cause) => WriteHost(cause)
        WriteInstallation(cause) => WriteInstallation(cause)
        ForeignOriginal => ForeignOriginal
      }
    },
  )
}

///|
fn LocalProjectMockDeclarations::prepare_source_publication(
  self : Self,
  environment : @checked.CheckEnvironment,
  visible~ : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = None,
) -> Result[
  (@source_publication.PreparedPublishedQueryEnvironment, String),
  LocalProjectMockModelIssue,
] {
  if self.closing || self.retired {
    return Err(ForeignOriginal)
  }
  guard self.model_environment is Some((_, original, _)) &&
    physical_equal(original, environment) else {
    return Err(ForeignOriginal)
  }
  @local_host.native_local_request_source_publication(
    environment,
    Some(self.borrowed_declarations()),
    https_visibility=visible.map(disclose => {
      (connection, resource) => {
        self.sources.any(source => {
          source._retained_connection == connection &&
          disclose(source, resource)
        })
      }
    }),
  ).map_err(issue => {
    match issue {
      Publication(issue) => Publication(issue)
      _ => Environment
    }
  })
}

///|
/// The isolated declaration tests have no installed Journal. They lend the
/// original normalized Tasks to the same environment owner as the command.
fn LocalProjectMockDeclarations::prepare_model_environment(
  self : Self,
  base : @checked.CheckEnvironment,
) -> Result[@checked.CheckEnvironment, LocalProjectMockModelIssue] {
  self.bind_model_environment(base, () => {
    let tasks = []
    for entry in self.models {
      guard entry.normalized is Some(task) && entry.installation is Some(_) else {
        return Err(ForeignOriginal)
      }
      tasks.push(task)
    }
    @compiler_environment.project_public_model_task_environment(
      @checked.checking_environment_wire(base),
      tasks,
      @run_host.client_local_model_task_limits(),
    )
    .map_err(issue => LocalProjectMockModelIssue::Task(issue))
    .bind(item => {
      match local_admitted_check_environment(item.0, item.1) {
        Some(check) => Ok((check, @authorization.local_mock_profile_identity()))
        None => Err(Environment)
      }
    })
  })
}
