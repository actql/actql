///|
// Use the maintained Local File declaration issuer for both roots, then bind
// the same original destination Command/Mapping the compiler receives.
fn keyed_file_store_normalization_fixture(
  run_name : String,
  retained_query_intent? : ClientSubmittedIntent? = None,
) -> (PreparedClientEffectComputation, @row_host.RowDeclaration) raise {
  let file_limits : @row_host.LocalFileSourceDeclarationLimits = {
    max_files: 101,
    max_entries: 128,
    max_pages: 8,
    max_attempts: 8,
    max_listing_bytes: 16777216,
    max_duration_ms: 30000,
    max_path_bytes: 256,
    max_page_bytes: 65536,
  }
  let (source, _, _) = @row_host.issue_local_file_source_declaration(
    "source", "/original/source", true, file_limits,
  ).unwrap()
  let contents = source.views
    .iter()
    .find_first(view => view.resource == "contents")
    .unwrap()
  let source = @row_host.bind_installed_row_read_profile(
    source,
    contents.source_ref,
  ).unwrap()
  let (destination, _, _) = @row_host.issue_local_file_source_declaration(
    "destination", "/original/destination", true, file_limits,
  ).unwrap()
  let base = whole_row_environment(source)
  let emitted = @encode.writer(1000000, 100000, 100)
  @environment.emit(@checked.checking_environment_wire(base), emitted)
  guard @json.parse(@encode.finish(emitted)) is Object(fields) &&
    fields["host_policy_profile"] is Object(policy) &&
    fields["connector_manifest"] is Object(manifest) &&
    manifest["connectors"] is Array(connectors) else {
    fail("original File check environment")
  }
  fields.remove("evidence_bundle_cid") |> ignore
  connectors.push(@json.parse(destination.manifest_entry))
  connectors.sort_by((a, b) => a.stringify().compare(b.stringify()))
  fn add_bodies(name : String, bodies : Array[String]) -> Unit raise {
    guard fields[name] is Array(originals) else {
      fail("original member " + name)
    }
    let members = originals.copy()
    for body in bodies {
      members.push(@json.parse(body))
    }
    members.sort_by((left, right) => {
      @sha.text_hex(left.stringify())
      .unwrap()
      .compare(@sha.text_hex(right.stringify()).unwrap())
    })
    fields[name] = Json::array(members)
  }
  let (schemas, capabilities) = @row_host.row_declaration_evidence_members(
    destination,
  )
  add_bodies("connector_catalogs", [destination.catalog])
  add_bodies("contract_registry", destination.contracts)
  add_bodies("source_views", destination.view_bodies)
  add_bodies("schema_snapshots", schemas)
  add_bodies("connector_capabilities", capabilities)
  let (source_command, source_mapping, _) = @row_host.local_file_store_declaration_wires(
    source,
  ).unwrap()
  let (destination_command, destination_mapping, _) = @row_host.local_file_store_declaration_wires(
    destination,
  ).unwrap()
  add_bodies("command_contracts", [source_command, destination_command])
  add_bodies("mapping_contracts", [source_mapping, destination_mapping])
  policy["lookup_execution"] = @json.parse(
    (
      #|{"max_network_attempts_per_request":3,"max_request_bytes_per_attempt":4096,"max_total_decoded_response_bytes":1048576,"max_total_duration_ms":30000,"max_total_request_bytes":1048576,"max_total_response_bytes":1048576,"version":"actql-lookup-execution-policy/0.1"}
    ),
  )
  let canonical = @canonical.from_json(
    Json::object(fields),
    100000,
    100,
    1000000,
  )
  let cid = @canonical.cid_value(canonical, 1000000, 100000, 100)
  let environment = admit_client_check_environment(
    @canonical.stringify_value(
      @canonical.object_with_string_field(canonical, "evidence_bundle_cid", cid).unwrap(),
      1000000,
      100000,
      100,
    ),
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let env = @checked.checking_environment_wire(environment)
  let limits = client_standard_effect_computation_limits()
  let mappings = @environment.check_mapping_contract_shapes(
    env,
    limits.mapping,
    limits.max_mapping_work,
  ).unwrap()
  let catalogs = @environment.check_catalog_contents(
    @environment.check_contract_registry(env, limits.mapping).unwrap(),
    limits.mapping,
  ).unwrap()
  let target = @row_host.local_file_store_target_identity(destination).unwrap()
  let targets = @update_targets.bind_store_target_publication(
    mappings,
    catalogs,
    [
      {
        name: [
          { value: "destination", quoted: false, },
          { value: "files", quoted: false, },
        ],
        target_ref: target.target_ref,
        installation_binding_cid: "sha256:" + "7".repeat(64),
        installation_owner_cid: "sha256:" + "8".repeat(64),
      },
    ],
    limits.max_mapping_work,
  ).unwrap()
  let program =
    #|{"version":"actql/0.1","id":"file-store-normalization","stages":[{"id":"capture","inputs":{"files":{"connector":"source","resource":"files","request":{"paths":null,"glob":null}},"remote":{"connector":"source","resource":"contents"}},"steps":[{"from":"files","join":{"with":"remote","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"path":"left.path","size_bytes":"left.size_bytes","content":"right.content"}},"as":"joined"}],"results":{"answer":{"from":"joined","fields":["path","size_bytes","content"]}},"effects":{"save":{"command":{"contract":"command:destination.local.files.store.v1","from":{"result":"answer"},"input":{"path":{"field":"path"},"content":{"field":"content"}},"target":{"published_store":{"mapping_ref":"mapping:destination.local.files.store.v1","target_ref":"connector://destination/files"}}}}}}],"results":{"answer":{"from":{"stage":"capture","result":"answer"}}}}
  let parsed = @syntax.parse(
    program.replace(old="file-store-normalization", new=run_name),
    limits.program.checking.input,
    format=Json,
  ).unwrap()
  let candidate = @checked.prepare_effect_computation_candidate(
    parsed,
    environment,
    None,
    [],
    limits.program.checking,
    limits.max_members,
    limits.max_header_work,
  ).unwrap()
  let (prepared, _) = observe_prepare_checked_client_effect_computation(
    candidate,
    limits,
    store_targets=Some(targets),
    retained_query_intent~,
  )
  match prepared {
    Ok(value) => (value, source)
    Err(Candidate(@checked.Computation(issue))) => raise issue
    Err(Graph(issue)) =>
      fail("original File STORE graph " + @debug.to_string(issue))
    Err(Static(_)) => fail("original File STORE static environment")
    Err(_) => fail("original File STORE preparation")
  }
}

///|
fn keyed_file_store_normalization_test_plan(
  owner : PreparedClientEffectComputation,
  source : @row_host.RowDeclaration,
) -> ClientEffectKeyedPlanGraph {
  let limits = run_materials_limits()
  let keyed = select_client_effect_single_keyed_acquisition(owner)
    .unwrap()
    .unwrap()
  let facts = client_keyed_acquisition_source_evidence_facts(keyed).unwrap()
  let profile = @row_host.row_declaration_file_read_profile(
    source,
    facts.source_ref,
  ).unwrap()
  prepare_client_effect_keyed_plan_graph(
    owner,
    keyed,
    profile,
    limits.sequence,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
  ).unwrap()
}

///|
test "original keyed File STORE selects and rechecks its own normalization journal" {
  let (owner, source) = keyed_file_store_normalization_fixture(
    "file-store-normalization",
  )
  let (independent, other_source) = keyed_file_store_normalization_fixture(
    "file-store-normalization",
  )
  assert_true(
    issue_prepared_client_effect_selected_normalization(
      owner,
      allow_source_completion=true,
      allow_file_mutation=true,
    )
    is Err(Inventory(ProfileNotInstalled)),
  )
  let plan = keyed_file_store_normalization_test_plan(owner, source)
  let other = keyed_file_store_normalization_test_plan(
    independent, other_source,
  )
  assert_true(client_keyed_file_store_normalization_required(plan))
  let (audit, _) = observe_client_keyed_file_store_normalization(plan, 10000)
  let audit = audit.unwrap()
  assert_true(
    measure_client_keyed_file_store_normalization(other, audit)
    is Err(ForeignPreparation),
  )
  let measured = measure_client_keyed_file_store_normalization(plan, audit).unwrap()
  assert_true(
    finish_client_keyed_file_store_normalization(other, measured)
    is Err(ForeignPreparation),
  )
  let selected = finish_client_keyed_file_store_normalization(plan, measured).unwrap()
  assert_true(
    finish_client_keyed_file_store_normalization(plan, measured)
    is Err(ForeignPreparation),
  )
  guard selected.inventory is KeyedFileStore(_) else {
    fail("the real declared STORE must use its own normalization proof")
  }
  let inventory = checked_client_effect_keyed_file_store_inventory(independent).unwrap()
  let original = prepared_client_effect_normalization_evidence(owner, selected).unwrap()
  let wire = @publication.run_evidence_value_json(original)
  let restored = admit_effect_normalization_material_journal(wire, inventory).unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(restored),
    @publication.run_evidence_value_identity(original),
  )
  assert_true(
    prepared_client_effect_normalization_evidence(independent, selected)
    is Err(ForeignPreparation),
  )
  let substituted = @publication.seal_run_evidence_value(
    "normalization_journal",
    "{\"entries\":[],\"rule_catalog_cid\":\"" +
    client_effect_file_mutation_normalization_catalog_cid() +
    "\",\"version\":\"actql-normalization-journal/0.1\"}",
    1024,
    32,
    8,
  ).unwrap()
  assert_true(
    admit_effect_normalization_material_journal(
      @publication.run_evidence_value_json(substituted),
      inventory,
    )
    is Err(SubstitutedJournal),
  )
}

///|
test "keyed File STORE audit reports only its new original work at the exact limit" {
  let (owner, _) = keyed_file_store_normalization_fixture("file-store-audit")
  let charged = Ref(-1)
  guard @checked.effect_program_local_published_file_store_normalization_inventory(
      owner.candidate,
      work_out=Some(charged),
    )
    is Ok(original) else {
    fail("original File STORE normalization audit")
  }
  let computation = @checked.local_published_file_store_normalization_computation(
    original,
  )
  let headers = @checked.effect_program_static_headers(owner.candidate)
  let exact = @syntax.effect_header_count(headers) +
    @checked.local_common_normalization_inventory_work(computation) +
    @checked.local_common_normalization_entry_count(computation)
  assert_true(exact > 1)
  assert_eq(charged.val, exact)
  assert_true(
    @checked.effect_program_local_published_file_store_normalization_inventory(
      owner.candidate,
      max_work=exact,
      work_out=Some(charged),
    )
    is Ok(_),
  )
  assert_eq(charged.val, exact)
  assert_true(
    @checked.effect_program_local_published_file_store_normalization_inventory(
      owner.candidate,
      max_work=exact - 1,
      work_out=Some(charged),
    )
    is Err(ProfileNotInstalled),
  )
  assert_true(charged.val > 0 && charged.val < exact)
  assert_true(
    @checked.effect_program_local_published_file_store_normalization_inventory(
      owner.candidate,
      max_work=0,
      work_out=Some(charged),
    )
    is Err(ProfileNotInstalled),
  )
  assert_eq(charged.val, 0)
}

///|
test "a published Command without the keyed File input cannot select its normalization profile" {
  let owner = published_selection_prepare().unwrap()
  assert_true(
    checked_client_effect_keyed_file_store_inventory(owner)
    is Err(Inventory(ProfileNotInstalled)),
  )
  let (keyed_create, _, _) = source_effect_keyed_fixture()
  assert_true(
    checked_client_effect_keyed_file_store_inventory(keyed_create)
    is Err(Inventory(ProfileNotInstalled)),
  )
}

///|
test "keyed File STORE normalization survives original compiled material readback" {
  let query =
    #|SELECT f.path AS path, f.size_bytes AS size_bytes, c.content AS content FROM LIST_FILES(source) AS f JOIN source.contents AS c ON f.resource = c.resource AND f.version = c.version |> RESULT answer |> EFFECT STORE destination.files SET (path = path, content = content)
  let submit = (text : String) => {
    prepare_client_submitted_intent(
      "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":" +
      Json::string(text).stringify() +
      "},\"parameters\":null,\"stopBefore\":\"commit\"}",
      65536,
      8192,
      64,
    ).unwrap()
  }
  let submitted = submit(query)
  let other_intent = submit(query + "\n")
  let (owner, source) = keyed_file_store_normalization_fixture(
    "file-store-compiled",
    retained_query_intent=Some(submitted),
  )
  assert_true(physical_equal(owner.source_intent.unwrap(), submitted))
  let plan = keyed_file_store_normalization_test_plan(owner, source)
  let (audit, _) = observe_client_keyed_file_store_normalization(plan, 10000)
  let measured = measure_client_keyed_file_store_normalization(
    plan,
    audit.unwrap(),
  ).unwrap()
  let normalization = finish_client_keyed_file_store_normalization(
    plan, measured,
  ).unwrap()
  let limits = run_materials_limits()
  let manifests = run_materials_manifests()
  let compiler_limits : ClientPureCompilationLimits = {
    max_facts: limits.max_sequence_steps,
    max_witnesses: limits.max_sequence_work,
    max_wire_bytes: limits.max_evidence_bytes,
    max_nodes: limits.max_evidence_nodes,
    max_depth: limits.max_evidence_depth,
  }
  let storage = match
    prepared_client_keyed_effect_measurement_storage(plan, compiler_limits) {
    Ok(value) => value
    Err(InvalidLimits) => fail("live keyed compiler measurement limits")
    Err(TaskGraph(_)) => fail("live keyed compiler measurement graph")
    Err(Encoding) => fail("live keyed compiler measurement representation")
    Err(_) => fail("live keyed compiler measurement")
  }
  assert_true(storage.record_headers > 0L)
  let construction = measure_prepared_client_keyed_effect_compilation_construction(
    plan,
    manifests,
    limits.sequence,
    compiler_limits,
  ).unwrap()
  assert_true(
    client_effect_compilation_construction_matches(construction, owner),
  )
  let geometry = client_effect_compilation_construction_geometry(construction)
  let nodes = Ref(0L)
  let compilation = observe_prepared_client_keyed_effect_plan_encoding(
    plan,
    manifests,
    limits.sequence,
    compiler_limits,
    nodes_out=nodes,
  ).unwrap()
  assert_true(
    nodes.val > 0L && nodes.val <= 2L * geometry.executable_plan.1.to_int64(),
  )
  let actual = parse_plan_identity_value(
    compilation.compiled.plan.plan.wire,
    limits.max_evidence_bytes,
    limits.max_evidence_nodes,
    limits.max_evidence_depth,
  ).unwrap()
  assert_compilation_geometry_covers(geometry.executable_plan, actual)
  let reference = saved_snapshot_reference()
  let scope = client_submission_epoch_token_authority_scope_cid(reference.epoch)
  let allowed = issue_client_effect_allowed_run(
    compilation,
    scope,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "file-store", "original-run", "2026-11-23T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = prepare_client_original_effect_request_identity(
    owner,
    scope,
    reference.request_id,
  ).unwrap()
  let compiled = client_effect_allowed_keyed_run(allowed, plan, definition).unwrap()
  let keyed = client_effect_keyed_plan_fragments(plan).acquisition
  let ledger = @resources.create_ledger({
    planning_work: 10000,
    attempts: 100,
    holdings: 100,
    transfer_bytes: 1000000L,
    retained_bytes: 1000000L,
    execution_bytes: 1000000L,
  }).unwrap()
  let capacity = @resources.reserve_capacity(ledger, 100000L, 100000L).unwrap()
  let identity = @resources.begin_original_ledger_inventory(
    ledger, capacity, 10, 10, 0,
  ).unwrap()
  let bound = bind_client_effect_keyed_original(
    owner, compilation, compiled, definition, request, plan, keyed, ledger, identity,
  ).unwrap()
  let intent_cid = client_request_input_cid(request)
  assert_eq(intent_cid, client_submitted_intent_cid(submitted))
  let foreign_funds = Ref(0)
  assert_true(
    issue_client_effect_keyed_original_run_materials(
      bound,
      allowed,
      intent_cid=client_submitted_intent_cid(other_intent),
      submission_reference="foreign-submission",
      (_, _, _, _) => {
        foreign_funds.val += 1
        true
      },
    )
    is Err(RunMismatch),
  )
  assert_eq(foreign_funds.val, 0)
  let refused = Ref(0)
  assert_true(
    issue_client_effect_keyed_original_run_materials(
      bound,
      allowed,
      intent_cid~,
      submission_reference="original-submission",
      (purpose, bytes, nodes, depth) => {
        if purpose == "run_materials_normalized_digest" {
          if (bytes, nodes, depth) == (71, 1, 1) {
            refused.val += 1
          }
          false
        } else {
          true
        }
      },
    )
    is Err(
      Input(MaterialsConstructionRefused("run_materials_normalized_digest"))
    ),
  )
  assert_eq(refused.val, 1)
  assert_true(owner.normalization_custody is None)
  let issued = issue_client_effect_keyed_original_run_materials(
    bound,
    allowed,
    intent_cid~,
    submission_reference="original-submission",
    (_, _, _, _) => true,
  ).unwrap()
  let live = client_effect_issued_keyed_live_materials(issued).unwrap()
  assert_true(
    physical_equal(
      live,
      client_effect_issued_keyed_live_materials(issued).unwrap(),
    ),
  )
  let original = restore_client_effect_run_normalization(live).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(original),
    @publication.run_evidence_value_json(
      prepared_client_effect_normalization_evidence(owner, normalization).unwrap(),
    ),
  )
  let packet = read_client_effect_material_journal_packet(
    client_effect_issued_keyed_materials_journal_wire(issued),
  ).unwrap()
  let wire = packet.materials_wire
  assert_eq(
    client_effect_normalization_materials_cid(live),
    Some(packet.materials_cid),
  )
  let run_cid = @publication.publication_contract_identity(definition)
  let placements = Ref(0)
  let admit = (
    expected : ClientRequestIdentity,
    intent : ClientSubmittedIntent?,
  ) => {
    admit_client_effect_run_materials(
      wire,
      run_cid,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      limits,
      client_standard_effect_computation_limits(),
      expected_request=Some(expected),
      retained_submission_input=intent.bind(value => {
        prepare_client_effect_retained_submission_input(
          reference, value, expected, run_cid,
        ).to_option()
      }),
      before_compilation=Some(input => {
        placements.val += 1
        guard input.components.is_empty() &&
          input.normalization is Some(KeyedFileStore(_)) &&
          !physical_equal(input.owner, owner) &&
          prepared_client_effect_measurement_storage(input, compiler_limits)
          is Ok(_) &&
          measure_prepared_client_effect_compilation_construction(
            input,
            manifests,
            limits.sequence,
            compiler_limits,
          )
          is Ok(measured) &&
          measured.geometry.executable_plan == geometry.executable_plan else {
          return Err(Compilation(Encoding))
        }
        Ok(())
      }),
    )
  }
  assert_true(admit(request, None) is Err(Request(IdentityMismatch)))
  assert_true(
    admit(request, Some(other_intent)) is Err(Request(IdentityMismatch)),
  )
  assert_eq(placements.val, 0)
  let readback = match admit(request, Some(submitted)) {
    Ok(value) => value
    Err(Program(_)) => fail("cold original Program")
    Err(Compilation(_)) => fail("cold original compilation")
    Err(Normalization(_)) => fail("cold original normalization")
    Err(_) => fail("cold original material packet")
  }
  assert_eq(placements.val, 1)
  assert_false(physical_equal(readback.prepared, owner))
  assert_true(
    physical_equal(readback.prepared.source_intent.unwrap(), submitted),
  )
  assert_eq(
    client_effect_normalization_materials_cid(live),
    client_effect_normalization_materials_cid(readback),
  )
  assert_eq(
    @publication.run_evidence_value_json(
      restore_client_effect_run_normalization(readback).unwrap(),
    ),
    @publication.run_evidence_value_json(original),
  )
  assert_true(
    issue_prepared_client_effect_run_materials(
      allowed,
      definition,
      request=Some(request),
    )
    is Err(Normalization(MissingOriginalJournal)),
  )
  let foreign = prepare_client_original_effect_request_identity(
    owner,
    "sha256:" + "a".repeat(64),
    "foreign-request",
  ).unwrap()
  assert_true(admit(foreign, Some(submitted)) is Err(Request(IdentityMismatch)))
  assert_false(
    @resources.finish_original_ledger_inventory(ledger, false).unwrap(),
  )
  assert_true(
    client_effect_issued_keyed_live_materials(issued) is Err(RunMismatch),
  )
  assert_true(owner.normalization_custody is Some(_))
  assert_true(
    @resources.finish_original_ledger_inventory(ledger, true).unwrap(),
  )
  assert_true(
    client_effect_issued_keyed_live_materials(issued) is Err(RunMismatch),
  )
  clear_client_effect_issued_keyed_custody_after_cleanup(issued)
  assert_true(owner.normalization_custody is None)
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}
