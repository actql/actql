///|
fn selection_task(extra : String) -> @environment.PublicModelTaskDeclaration {
  let wire = "{\"task\":\"model-task:t\",\"input\":{},\"output\":{},\"instructions\":\"original\"" +
    extra +
    "}"
  let node = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 10000,
    max_nodes: 1000,
    max_depth: 16,
  }).unwrap()
  let cursor = @decode.admit(node, {
    max_nodes: 1000,
    max_depth: 16,
    max_string_bytes: 10000,
    max_total_string_bytes: 10000,
  }).unwrap()
  @environment.read_public_model_task_declaration(cursor, {
    bodies: {
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 16,
      max_members: 100,
    },
    contracts: { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
    max_work: 100000,
  }).unwrap()
}

///|
fn selection_registry() -> ClientProjectModelRegistry {
  admit_client_project_model_registry(
    (
      #|{"version":"actql-model-tasks/0.1","tasks":{"model-task:t":"original.yaml"},"providers":{"first":{"type":"openai"},"second":{"type":"fixture"}},"default_provider":"first"}
    ),
  ).unwrap()
}

///|
test "project Task selects explicit pair instead of registry default and retains original pair" {
  let registry = selection_registry()
  let task = selection_task(
    ",\"model\":{\"provider\":\"second\",\"name\":\"explicit\"}",
  )
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  assert_eq(
    client_project_model_task_selection_for(selected, registry, task),
    Some(("second", Some("explicit"), "original.yaml")),
  )
  assert_eq(
    client_project_model_task_selection_for(
      selected,
      selection_registry(),
      task,
    ),
    None,
  )
  assert_eq(
    client_project_model_task_selection_for(
      selected,
      registry,
      selection_task(
        ",\"model\":{\"provider\":\"second\",\"name\":\"explicit\"}",
      ),
    ),
    None,
  )
}

///|
test "project Task omission selects only the original registered default" {
  let registry = selection_registry()
  let task = selection_task("")
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  assert_eq(
    client_project_model_task_selection_for(selected, registry, task),
    Some(("first", None, "original.yaml")),
  )
  let absent = admit_client_project_model_registry(
    (
      #|{"version":"actql-model-tasks/0.1","tasks":{"model-task:t":"original.yaml"},"providers":{"first":{"type":"openai"}}}
    ),
  ).unwrap()
  assert_true(
    select_client_project_model_task(absent, task, 10000)
    is Err(ProviderUnavailable),
  )
  assert_true(
    select_client_project_model_task(
      registry,
      selection_task(
        ",\"model\":{\"provider\":\"foreign\",\"name\":\"explicit\"}",
      ),
      10000,
    )
    is Err(ProviderUnavailable),
  )
}

///|
test "project Task selection work has an exact boundary before matching originals" {
  let registry = selection_registry()
  let task = selection_task("")
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  let work = client_project_model_task_selection_usage(selected)
  assert_true(select_client_project_model_task(registry, task, work) is Ok(_))
  assert_true(
    select_client_project_model_task(registry, task, work - 1) is Err(WorkLimit),
  )
  assert_true(
    select_client_project_model_task(registry, task, -1) is Err(InvalidLimits),
  )
}

///|
test "project Task generation uses its original pair provider and explicit token override" {
  let registry = selection_registry()
  let task = selection_task(",\"limits\":{\"max_output_tokens\":200}")
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  let defaults = read_client_model_provider_defaults(
    "first",
    "{}",
    "{}",
    installed_defaults_wire(),
    installed_defaults_limits(),
    100000,
  ).unwrap()
  let resolved = resolve_client_project_model_task_defaults(
    selected, registry, task, defaults, 1000,
  ).unwrap()
  assert_eq(
    client_model_provider_defaults_generation(defaults, resolved).unwrap().max_output_tokens,
    200L,
  )
  assert_true(
    resolve_client_project_model_task_defaults(
      selected,
      selection_registry(),
      task,
      defaults,
      1000,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    resolve_client_project_model_task_defaults(
      selected,
      registry,
      selection_task(",\"limits\":{\"max_output_tokens\":200}"),
      defaults,
      1000,
    )
    is Err(ForeignOriginal),
  )
  let foreign = read_client_model_provider_defaults(
    "second",
    "{}",
    "{}",
    installed_defaults_wire(),
    installed_defaults_limits(),
    100000,
  ).unwrap()
  assert_true(
    resolve_client_project_model_task_defaults(
      selected, registry, task, foreign, 1000,
    )
    is Err(ForeignOriginal),
  )
}

///|
test "registered model keys come from the same explicit Project provider and Task" {
  let registry = admit_client_project_model_registry(
    (
      #|{"version":"actql-model-tasks/0.1","tasks":{"model-task:t":"original.yaml"},"providers":{"first":{"type":"openai","api_key_env":"FIRST_KEY"},"second":{"type":"anthropic","api_key_env":"SECOND_KEY"}},"default_provider":"first"}
    ),
  ).unwrap()
  let task = selection_task(
    ",\"model\":{\"provider\":\"second\",\"name\":\"explicit\"}",
  )
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  let credential = (provider, model, reference) => {
    client_project_registered_model_credential(
      selected, registry, task, provider, model, reference,
    )
  }
  assert_eq(
    credential("second", "explicit", "SECOND_KEY"),
    Some(("anthropic", "SECOND_KEY")),
  )
  assert_eq(credential("second", "explicit", "FIRST_KEY"), None)
  assert_eq(credential("second", "other-model", "SECOND_KEY"), None)
  assert_eq(credential("first", "explicit", "FIRST_KEY"), None)
}

///|
fn selection_configuration() -> String {
  let handling =
    #|{"body":{"accepted_classifications":["public","internal"],"allowed_regions":["explicit-region"],"retention":"none","training_use":"forbidden"},"cid":"sha256:4ae245d55eb9bcb462b0e709d9b7495429918caab5207eb27c3e359428ca3763","id":"operator-model-policy","kind":"request_data_handling","schema":"actql.contract/0.1","version":"operator-revision-1"}
  installed_defaults_wire().replace(
    old="\"generation_config\"",
    new="\"data_handling\":" + handling + ",\"generation_config\"",
  )
}

///|
test "Project ModelTask extension retains the installed checker profiles and selects the new task" {
  let registry = selection_registry()
  let declaration = selection_task("")
  let selected = select_client_project_model_task(registry, declaration, 10000).unwrap()
  let configuration = selection_configuration()
  let defaults = read_client_model_provider_defaults(
    "first",
    "{}",
    "{}",
    configuration,
    installed_defaults_limits(),
    100000,
  ).unwrap()
  let model_limits : @environment.ModelTaskLimits = {
    bodies: {
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 16,
      max_members: 100,
    },
    contracts: { max_nodes: 100, max_depth: 16, max_text_bytes: 1000, },
    max_work: 100000,
  }
  let task = normalize_client_project_model_task(
    selected, registry, declaration, defaults, model_limits,
  ).unwrap()
  let (body, cid) = source_extent_environment(false)
  let wire = admit_client_check_environment_wire(body, cid).unwrap()
  let (projection_limits, _) = client_project_model_environment_projection_inventory(
    wire,
    [task],
  ).unwrap()
  let (prepared_body, prepared_cid, _) = @environment.project_public_model_task_environment(
    wire,
    [task],
    projection_limits,
  ).unwrap()
  let prepared_wire = admit_client_check_environment_wire(
    prepared_body, prepared_cid,
  ).unwrap()
  let original = @checked.checking_environment(
    wire,
    { text_time: false, veca: true, },
    { rela: true, sga: true, tea: true, calendar: false, text_rank: false, },
    graph=true,
    numeric_profile=Some(@numeric.builtin_profile()),
  )
  let catalog_only = @checked.checking_environment_with_extended_wire(
    original, prepared_wire,
  ).unwrap()
  assert_true(@checked.checking_environment_model_tasks(catalog_only) is None)
  let next = @checked.checking_environment_with_extended_wire(
    original,
    prepared_wire,
    admit_model_tasks=true,
  ).unwrap()
  let before = @checked.checking_environment_profile_selection(original)
  let after = @checked.checking_environment_profile_selection(next)
  assert_eq(after.expressions, before.expressions)
  assert_eq(after.operations, before.operations)
  assert_eq(after.graph, before.graph)
  assert_eq(after.numeric_profile_cid, before.numeric_profile_cid)
  assert_eq(after.calendar_profile_cid, before.calendar_profile_cid)
  let tasks = @checked.checking_environment_model_tasks(next).unwrap()
  assert_true(
    physical_equal(@environment.model_tasks_environment(tasks), prepared_wire),
  )
  let resolved = @environment.resolve_model_task(tasks, "model-task:t").unwrap()
  let (_, task_cid, _, _) = @environment.normalized_public_model_task_materials(
    task,
  )
  assert_eq(@environment.model_task_identity(resolved).2, task_cid)
  let connections =
    #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"events":{"path":"events.csv","key":["id"],"columns":{"id":"int64"}}}}}}
  let files = admit_client_project_connections(connections)
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    .unwrap()
  let catalog = files
    .prepare_catalog_specification("/project/data", {
      max_files: 3,
      max_entries: 8,
      max_pages: 2,
      max_attempts: 2,
      max_listing_bytes: 65536,
      max_duration_ms: 1000,
      max_path_bytes: 100,
      max_page_bytes: 256,
    })
    .unwrap()
    .issue()
    .unwrap()
  let account_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"test","entries":[{"entry_id":"file","outcome":"allow","principal":{"any_of":["reader"]},"connection":{"any_of":["local"]},"resource":{"any_of":["events"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(account_wire).unwrap()
  let read_check = base => {
    prepare_funded_client_project_local_file_check(
      base,
      [catalog],
      account,
      "reader",
      _ => Ok(()),
      issue => issue,
    )
  }
  let extended = read_check(next).unwrap().environment
  assert_true(
    @checked.checking_environment_profile_selection(extended) == after,
  )
  let extended_wire = @checked.checking_environment_wire(extended)
  let extended_tasks = @checked.checking_environment_model_tasks(extended).unwrap()
  assert_false(physical_equal(extended_wire, prepared_wire))
  assert_true(
    physical_equal(
      @environment.model_tasks_environment(extended_tasks),
      extended_wire,
    ),
  )
  let extended_task = @environment.resolve_model_task(
    extended_tasks, "model-task:t",
  ).unwrap()
  assert_eq(@environment.model_task_identity(extended_task).2, task_cid)
  let wrong_owner = @checked.checking_environment(
    wire,
    before.expressions,
    before.operations,
    model_tasks=Some(tasks),
  )
  assert_true(read_check(wrong_owner) is Err(InvalidCheckEnvironment))
}

///|
test "only the selected original Task above its model ceiling has a definite output refusal" {
  let registry = selection_registry()
  let task = selection_task(",\"limits\":{\"max_output_tokens\":101}")
  let selected = select_client_project_model_task(registry, task, 10000).unwrap()
  let defaults = read_client_model_provider_defaults(
    "first",
    "{}",
    "{}",
    selection_configuration().replace(
      old="\"model\":\"m\"",
      new="\"max_task_output_tokens\":100,\"model\":\"m\"",
    ),
    installed_defaults_limits(),
    100000,
  ).unwrap()
  let limits = client_local_model_task_limits()
  let original = normalize_client_project_model_task(
    selected,
    registry,
    task,
    read_client_model_provider_defaults(
      "first",
      "{}",
      "{}",
      selection_configuration(),
      installed_defaults_limits(),
      100000,
    ).unwrap(),
    limits,
  ).unwrap()
  let cid = @environment.normalized_public_model_task_materials(original).1
  assert_true(
    normalize_client_project_model_task(
      selected, registry, task, defaults, limits,
    )
    is Err({ kind: SelectedModelOutputLimit(rejected), .. }) &&
    rejected == cid,
  )
  let other = selection_task(
    ",\"limits\":{\"max_output_tokens\":101,\"max_items\":2}",
  )
  let other_selection = select_client_project_model_task(registry, other, 10000).unwrap()
  assert_true(
    normalize_client_project_model_task(
      other_selection, registry, other, defaults, limits,
    )
    is Err({ kind: SelectedModelOutputLimit(foreign), .. }) &&
    foreign != cid,
  )
  assert_true(
    normalize_client_project_model_task(
      selected,
      selection_registry(),
      task,
      defaults,
      limits,
    )
    is Err({ kind: ReferenceMismatch, .. }),
  )
  assert_true(
    normalize_client_project_model_task(selected, registry, task, defaults, {
      ..limits,
      max_work: 0,
    })
    is Err({ kind: ReferenceMismatch, .. }),
  )
  let exact = selection_task(",\"limits\":{\"max_output_tokens\":100}")
  let exact_selection = select_client_project_model_task(registry, exact, 10000).unwrap()
  assert_true(
    resolve_client_project_model_task_defaults(
      exact_selection,
      registry,
      exact,
      defaults,
      limits.max_work,
    )
    is Ok(_),
  )
}
