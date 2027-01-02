///|
fn small_terminal_content_program(rows : String, field_type : String) -> String {
  request_serialization_document
  .replace(old="{\"id\":2},{\"id\":1}", new=rows)
  .replace(old="\"type\":\"number\"", new="\"type\":\"" + field_type + "\"")
  .replace(
    old="\"name\",\"content\"",
    new="\"name\",\"content\",\"media_type\",\"size_bytes\",\"row_count\"",
  )
}

///|
fn assert_small_terminal_content_row(
  wire : String,
  rows : Int32,
  expected : Bytes,
) -> Unit raise {
  guard @json.parse(wire) is Array([Object(row)]) &&
    row.get("content") is Some(Object(content)) &&
    content.get("metadata") is Some(Object(metadata)) else {
    fail("The original terminal row must carry its Content reference metadata")
  }
  assert_eq(row.get("name"), Some(Json::string("out.jsonl")))
  assert_eq(row.get("media_type"), Some(Json::string("application/x-ndjson")))
  assert_eq(row.get("row_count"), Some(Json(rows)))
  assert_eq(row.get("size_bytes"), Some(Json(expected.length())))
  assert_eq(content.get("$actql_ref"), Some(Json::string("content")))
  assert_eq(metadata.get("media_type"), row.get("media_type"))
  assert_eq(metadata.get("size_bytes"), row.get("size_bytes"))
  assert_eq(
    metadata.get("content_cid"),
    Some(Json::string("sha256:" + @sha.hex(expected))),
  )
}

///|
test "small VALUES RESULT preserves the terminal Content row and its metadata" {
  for
    (rows, field_type, encoded) in [
      ("", "number", ""),
      ("{\"id\":1}", "number", "{\"id\":1}\n"),
      ("{\"id\":\"x\"}", "string", "{\"id\":\"x\"}\n"),
    ] {
    let count = if rows.is_empty() { 0 } else { 1 }
    let bytes = @utf8.encode(encoded)
    let f = request_serialization_plan_fixture(
      text=small_terminal_content_program(rows, field_type),
      captured_document=true,
    )
    let content = Ref(None)
    let starts = Ref(0)
    let returns = Ref(0)
    let ports = terminal_content_test_ports(content, starts, {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => {
        returns.val += 1
        Ok(true)
      },
    })
    let run = prepare_live_terminal_content_for_test(f, ports)
    let setup = open_live_terminal_content_for_test(f, run, f.request)
      .unwrap()
      .unwrap()
    let (execution, settlements, generation) = drive_live_terminal_content_for_test(
      f, setup, content, "out.jsonl", count, bytes,
    )
    assert_eq((starts.val, settlements), (1, 1))
    let execution = execution.unwrap()
    let generation = generation.unwrap()
    issue_scheduled_source_free_content_invocation(
      run,
      f.prepared,
      f.compiled,
      f.definition,
      execution.run,
      generation,
      65536,
      8192,
      64,
    ).unwrap()
    |> ignore
    let requirements = installed_source_free_requirements_original(
        run,
        f.request,
        f.prepared,
      ).unwrap().0
    let (row_limits, fallback_limits) = requirements
      .publication_limits(f.prepared, 16777216)
      .unwrap()
    let limits = content.val.unwrap().1.result_limits.unwrap_or(fallback_limits)
    let installed = @builtin.configured_local_module(
      @builtin.configured_host_modules(setup),
    ).unwrap()
    let bridge = @local_driver.local_publication_bridge_limits(
      installed,
      execution.run,
    ).unwrap()
    let publication = reserve_program_publication(run, f.prepared).unwrap()
    let exported = execution
      .prepare_result_export(
        0,
        row_limits,
        bridge.entries,
        bridge.name_bytes,
        limits,
        publication=Some(publication),
        borrow_original=true,
      )
      .unwrap()
    let output = exported.output_export()
    let wire = StringBuilder()
    while output.next().unwrap() is Some(chunk) {
      wire.write_string(chunk)
    }
    wire.write_string(output.finish().unwrap())
    assert_small_terminal_content_row(wire.to_string(), count, bytes)
    exported.close()
    assert_true(execution.close())
    retire_installed_managed_run(run).unwrap()
    assert_eq(returns.val, 1)
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
}

///|
fn small_terminal_store_check() -> @publication_host.ClientProjectLocalFileCheck {
  let assets = @publication_host.client_local_product_assets()
  let base = @publication_host.admit_local_relation_check_environment(
    assets.environment,
    "sha256:4ca19033465f664fef34cbfa33dabbb397d0293ffd6f9bf554f1f2635a99d9d6",
  ).unwrap()
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{"destination":{"connector":"local","root":"../destination"}}}
  let limits : @row_source_host.LocalFileSourceDeclarationLimits = {
    max_files: 3,
    max_entries: 8,
    max_pages: 2,
    max_attempts: 2,
    max_listing_bytes: 65536,
    max_duration_ms: 1000,
    max_path_bytes: 100,
    max_page_bytes: 256,
  }
  let catalog = @publication_host.admit_client_project_connections(connections)
    .unwrap()
    .funded_local_files(0, limits.max_path_bytes, 32, _ => Ok(()), issue =>
      issue)
    .unwrap()
    .prepare_catalog_specification("/project/destination", limits)
    .unwrap()
    .issue()
    .unwrap()
  let account_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"local","entries":[{"entry_id":"write-files","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["destination"]},"resource":{"any_of":["files"]},"operation":{"any_of":["files.write"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(account_wire).unwrap()
  let target = catalog
    .select_store_target(
      account,
      "operator",
      "sha256:" + "7".repeat(64),
      "sha256:" + "8".repeat(64),
    )
    .unwrap()
  @publication_host.prepare_funded_client_project_local_file_check(
    base,
    [catalog],
    account,
    "operator",
    _ => Ok(()),
    issue => issue,
    store_targets=[target],
  ).unwrap()
}

///|
test "small VALUES STORE pins and exports the original terminal Content metadata" {
  let check = small_terminal_store_check()
  let targets = @source_publication.published_store_targets(
    check.environment,
    check.publication,
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let bodies = installed_sequence_bodies(contracts)
  let authority = "sha256:" + "a".repeat(64)
  let rule =
    #|,"effects":{"save":{"command":{"from":{"result":"file"},"target":{"published_store":{"target_ref":"connector://destination/files","mapping_ref":"mapping:destination.local.files.store.v1"}},"contract":"command:destination.local.files.store.v1","input":{"path":{"field":"name"},"content":{"field":"content"}}}}}
  let result_binding = "],\"results\":{\"file\":{\"from\":{\"stage\":\"main\",\"result\":\"file\"}}}}"
  for
    (rows, field_type, encoded) in [
      ("", "number", ""),
      ("{\"id\":1}", "number", "{\"id\":1}\n"),
      ("{\"id\":\"x\"}", "string", "{\"id\":\"x\"}\n"),
    ] {
    let count = if rows.is_empty() { 0 } else { 1 }
    let bytes = @utf8.encode(encoded)
    let document = small_terminal_content_program(rows, field_type).replace(
      old="}" + result_binding,
      new=rule + "}" + result_binding,
    )
    let prepared = @publication_host.prepare_client_effect_computation(
      Unsubmitted,
      document,
      Json,
      check.environment,
      None,
      [],
      @publication_host.client_standard_effect_computation_limits(),
      store_targets=targets,
    ).unwrap()
    assert_true(
      @publication_host.prepared_client_effect_published_store_selected(
        prepared,
      ),
    )
    let manifests = request_program_module_manifests()
    let policy = @publication_host.admit_source_free_result_policy_body(
      "sha256:" + @sha.hex(@utf8.encode(assets.result_policy)),
      assets.result_policy,
      10000,
      1000,
      20,
    ).unwrap()
    let compilation = @publication_host.issue_prepared_client_effect_compilation(
      prepared,
      manifests,
      @publication_host.client_standard_values_sequence_limits(),
      1000,
      10000,
      1000000,
      100000,
      100,
      source_free_policy=Some(policy),
    ).unwrap()
    let scope_cid = "sha256:" + "b".repeat(64)
    let allowed = @publication_host.issue_client_effect_allowed_run(
      compilation, authority, scope_cid, "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let definition = @publication_host.issue_client_effect_run_definition(
      allowed, "small-store", "small-content", "2026-10-26T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let foreign_allowed = @publication_host.issue_client_effect_allowed_run(
      compilation,
      "sha256:" + "c".repeat(64),
      scope_cid,
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let foreign = @publication_host.issue_client_effect_run_definition(
      foreign_allowed, "small-store", "foreign-content", "2026-10-26T00:00:00.000Z",
      "2099-01-01T00:00:00.000Z",
    ).unwrap()
    let compiled = @publication_host.client_effect_allowed_serialization_run(
      allowed,
    ).unwrap()
    let request = @publication_host.prepare_client_effect_request_identity(
      prepared, authority, "small-store", scope_cid,
    ).unwrap()
    let component = @publication_host.client_compiled_run_serialization(
      compiled,
    ).unwrap()
    let active = Ref(None)
    let returns = Ref(0)
    let content = prepare_installed_effect_buffered_content(
      prepared,
      compiled,
      compilation,
      definition,
      contracts,
      bodies,
      {
        cancel: () => true,
        stopped: () => true,
        cleanup: () => {
          returns.val += 1
          Ok(true)
        },
      },
      (step, limits) => {
        guard active.val is None else { return false }
        active.val = Some((step, limits))
        true
      },
    ).unwrap()
    let recipe = local_file_store_recipe_fixture().unwrap()
    let capture = prepare_installed_effect_capture_recipe_extent(
      "files.write.capture",
      [
        recipe.capture_fixed,
        recipe.capture_row,
        recipe.request,
        recipe.physical,
        recipe.application_controls,
        recipe.effect_id,
      ],
    ).unwrap()
    let request_extent = prepare_installed_effect_operation_extent(
      "files.write.request",
      recipe.request,
      0L,
      false,
    ).unwrap()
    let physical = prepare_installed_effect_operation_extent(
      "files.write",
      recipe.physical,
      16777216L,
      true,
    ).unwrap()
    let demand = prepare_installed_effect_operation_demand_with_controls(
      prepared,
      0,
      "save",
      [capture],
      [request_extent, physical],
      recipe.application_controls,
    ).unwrap()
    let plan = prepare_installed_effect_managed_source_plan(
      prepared,
      request,
      [],
      "",
      "",
      [],
      [],
      contracts,
      bodies.0,
      bodies.1,
      bodies.2,
      [demand],
      content=Some(content),
      provider_factory=_ => [],
    ).unwrap()
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial, input, capacity, prepared, request, plan,
    ).unwrap()
    retain_installed_effect_operation_controls_before_construction(
      owner, prepared, request, plan,
    ).unwrap()
    |> ignore
    let bound = @publication_host.bind_client_effect_compiled_run(
      prepared, allowed, definition,
    ).unwrap()
    let (host, captured, _) = open_installed_effect_managed_host(owner, bound, [])
      .unwrap()
      .unwrap()
    let (execution, settlements, generation) = drive_checked_terminal_content_for_test(
      component.task,
      () => {
        let (step, limits) = active.val.unwrap()
        settle_terminal_content_with_limits_for_test(
          step, limits, compiled, definition, foreign, authority, "out.jsonl", count,
          bytes,
        )
        client_local_content_step_generation(step)
      },
      scheduled => {
        open_retained_effect_local_tasks_guarded(
          host,
          captured,
          32,
          1000,
          () => true,
          receive_input=(_, _, _, _) => Err(UnsupportedGraph),
          scheduled_model=Some(scheduled),
        ).bind(drive_local_task_execution_scope)
      },
    )
    assert_eq(settlements, 1)
    assert_true(generation is Some(_))
    let execution = execution.unwrap()
    let installed = @builtin.configured_local_module(
      @builtin.configured_host_modules(host),
    ).unwrap()
    let bridge = @local_driver.local_publication_bridge_limits(
      installed,
      @strategy.captured_effect_run_dag(captured),
    ).unwrap()
    let pins = pin_installed_effect_sources(
      owner,
      prepared,
      request,
      plan,
      captured,
      bridge.entries,
    ).unwrap()
    let limits = installed_effect_unit_publication_limits(owner, plan, request).unwrap()
    let result = @strategy.captured_effect_local_result_at(pins, 0).unwrap()
    let borrow = @strategy.captured_effect_local_result_borrow(result)
    let managed = if @strategy.captured_any_result_borrow_requires_managed_export(
        borrow,
      ) {
      Some(
        execution
        .prepare_effect_result_export(
          captured,
          pins,
          0,
          bridge.row,
          bridge.entries,
          bridge.name_bytes,
          limits,
        )
        .unwrap(),
      )
    } else {
      None
    }
    let exported = match managed {
      Some(value) => value.captured_export().unwrap()
      None =>
        @strategy.start_captured_effect_local_result_export(
          pins,
          0,
          {
            max_fields: limits.max_result_fields,
            max_mapping_work: limits.max_result_mapping_work,
            max_order_work: limits.max_result_order_work,
            max_workspace_entries: limits.max_result_workspace_entries,
          },
          limits.max_rows,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
          limits.max_batch_bytes,
        ).unwrap()
    }
    let preparation = @strategy.captured_effect_local_result_export_preparation(
      exported,
    )
    for _ in 0..<1000 {
      if @execution.advance_completed_result_relation_export(preparation, 32).unwrap().0 {
        break
      }
    }
    let stream = @execution.finish_completed_result_relation_export_preparation(
      preparation,
    ).unwrap()
    let wire = StringBuilder()
    while @execution.next_completed_output_export(stream).unwrap()
          is Some(chunk) {
      wire.write_string(chunk)
    }
    let (_, tail) = @execution.finish_completed_relation_export(stream).unwrap()
    wire.write_string(tail)
    assert_small_terminal_content_row(wire.to_string(), count, bytes)
    if managed is Some(value) {
      value.close()
    }
    assert_true(@strategy.release_captured_effect_inputs(pins))
    assert_true(execution.close())
    retire_installed_managed_run(owner).unwrap()
    assert_eq(returns.val, 1)
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}
