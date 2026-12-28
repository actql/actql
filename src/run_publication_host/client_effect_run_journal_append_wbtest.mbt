///|
test "first Effect append binds actual preparing bytes and leaves start unclaimed" {
  verify_first_effect_run_journal_append(normalized=true)
}

///|
test "installed Effect append saves the original compiler materials without normalization" {
  verify_first_effect_run_journal_append(normalized=false)
}

///|
fn verify_first_effect_run_journal_append(normalized~ : Bool) -> Unit raise {
  let now = 1500.0
  let at = @values.epoch_milliseconds_timestamp(now.to_int64()).unwrap()
  let profile = client_local_run_policy_profile(product_common_test_originals()).unwrap()
  let effect_profile = profile.for_effect().unwrap()
  let retention = issue_client_local_run_retention_policy(effect_profile, at).unwrap()
  let until = @publication.result_retention_available_until(retention).unwrap()
  let reference = saved_snapshot_reference()
  let (prepared, base, _) = original_effect_materials_fixture(normalized~)
  let (program, _, _) = client_composed_effect_base_fixture()
  let intent = prepare_client_submitted_intent(
    "{\"input\":" + program + ",\"kind\":\"program\",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let scope = client_submission_epoch_token_authority_scope_cid(reference.epoch)
  let request = prepare_client_effect_request_identity(
    prepared,
    scope,
    reference.request_id,
    source_free_caller_input_intent_cid(),
  ).unwrap()
  let allowed = issue_client_effect_allowed_run(
    base.compilation,
    scope,
    "sha256:" + "a".repeat(64),
    until,
  ).unwrap()
  let definition = issue_client_effect_run_definition(
    allowed, "local", "first-effect-run", at, until,
  ).unwrap()
  let (journal_material, wire) = if normalized {
    let issued = issue_prepared_client_effect_normalization_materials(
      allowed,
      definition,
      issue_prepared_client_effect_normalization(prepared).unwrap(),
      request=Some(request),
    ).unwrap()
    let materials = bind_prepared_client_effect_original_materials(
      allowed,
      definition,
      issued,
      request=Some(request),
    ).unwrap()
    (
      client_normalized_effect_journal_materials(materials).unwrap(),
      client_effect_issued_normalization_materials_wire(issued),
    )
  } else {
    assert_true(
      issue_client_effect_journal_materials(allowed, definition, request, (
        _,
        _,
        _,
        _,
      ) => false)
      is Err(Input(MaterialsConstructionRefused(_))),
    )
    (
      issue_client_effect_journal_materials(allowed, definition, request, (
        _,
        _,
        _,
        _,
      ) => true).unwrap(),
      issue_prepared_client_effect_run_materials(
        allowed,
        definition,
        request=Some(request),
        before_body=Some((_, _, _, _) => true),
      ).unwrap(),
    )
  }
  let materials = journal_material.originals()
  let before = inventory_row(
    reference.request_id,
    client_submitted_intent_journal_row_body(reference.wire, intent).unwrap(),
    revision=7L,
  )
  let rows = [
    ("client_run_custody", inventory_row("issued", b"0", revision=17L)),
    ("client_submitted_intents", before),
  ]
  let read = (table, key) => inventory_read(rows, table, key)
  let snapshot = read_client_saved_submission(
      reference, read, run_append_validate, "custody",
    )
    .unwrap()
    .unwrap()
  let store_authority = "sha256:" + "d".repeat(64)
  let binding = select_client_local_node_values_publication_binding(
    definition, "local", store_authority, 11UL, 22UL,
  ).unwrap()
  let foreign_definition = issue_client_effect_run_definition(
    allowed, "local", "other-effect-run", at, until,
  ).unwrap()
  let foreign_binding = select_client_local_node_values_publication_binding(
    foreign_definition, "local", store_authority, 11UL, 22UL,
  ).unwrap()
  fn project_with_material(current, cancel, publication_store, material) {
    prepare_client_effect_run_journal_append(
      snapshot,
      intent,
      material,
      effect_profile,
      retention,
      "sha256:" + "b".repeat(64),
      "sha256:" + "c".repeat(64),
      now,
      1024,
      (table, key) => inventory_scan(rows, table, key),
      current,
      run_append_validate,
      cancel,
      "custody",
      publication_store~,
    )
  }
  fn project(current, cancel, publication_store) {
    project_with_material(current, cancel, publication_store, journal_material)
  }
  assert_true(
    project(
      (table, key) => {
        if table == "client_submitted_intents" {
          Ok(Some({ ..before, revision: 8L, }))
        } else {
          read(table, key)
        }
      },
      () => Err("must not inspect cancellation"),
      Some(binding),
    )
    is Err(Observation("custody")),
  )
  assert_true(
    project(read, () => Err("cancel observation failed"), Some(binding))
    is Err(Observation("cancel observation failed")),
  )
  assert_true(
    project(read, () => Ok(()), Some(foreign_binding)) is Err(InvalidOriginal),
  )
  let request_key = client_request_scope_cid(request)
  let attempt = prepare_client_submission_preparing_attempt(
      "local",
      reference,
      client_submitted_intent_cid(intent),
      "first-cancelled-effect",
      (_, _, _) => Ok(()),
    ).unwrap().body
  let cancelled = client_request_cancellation_body(reference, intent, attempt)
  assert_true(
    project(
      (namespace_name, key) => {
        match namespace_name {
          CLIENT_REQUEST_CANCELLATION_NAMESPACE if key == request_key =>
            Ok(Some(inventory_row(key, cancelled)))
          CLIENT_SUBMISSION_PREPARING_ATTEMPT_NAMESPACE if key == request_key =>
            Ok(Some(inventory_row(key, attempt)))
          _ => read(namespace_name, key)
        }
      },
      () => Ok(()),
      Some(binding),
    )
    is Err(RequestCancelled),
  )
  let candidate = project(read, () => Ok(()), Some(binding)).unwrap()
  let (run, preparing, ready, locator) = client_effect_run_journal_append_rows(
    candidate,
  )
  assert_eq(preparing.revision, 7L)
  let transport = client_effect_run_journal_append_wire(candidate).unwrap()
  assert_true(transport.contains("\"preparing_revision\":\"7\""))
  assert_eq(preparing.body, before.body)
  let (key, body, issued_revision, issued_body) = client_run_journal_append_rows(
    run,
  )
  assert_eq(key, client_request_scope_cid(request))
  assert_eq((issued_revision, issued_body), (17L, b"1"))
  let locators = prepare_client_saved_run_locators(
    reference,
    request,
    definition,
    point => read(point.key.namespace_name, point.key.key),
    _ => Err("unexpected saved Run"),
  ).unwrap()
  let write = candidate.write_plan(locators).unwrap()
  assert_eq(write.guards.length(), 1)
  assert_eq(write.guards[0].namespace_name, "client_submitted_intents")
  assert_eq(write.guards[0].row.body, before.body)
  assert_eq(write.mutations.length(), 6)
  assert_eq(write.mutations[0].expected_revision, Some(issued_revision))
  assert_eq(write.mutations[1].body, body)
  assert_eq(write.mutations[3].target.key, locator.0)
  assert_eq(
    write.mutations[4].target.namespace_name,
    CLIENT_TASK_MATERIAL_NAMESPACE,
  )
  assert_eq(write.mutations[4].body, @utf8.encode(wire))
  assert_eq(write.mutations[5].expected_revision, Some(before.revision))
  assert_eq(write.mutations[5].body, ready)
  if !normalized {
    let wires : ClientEffectRunExplanationWires = {
      compiled_plan: "{}",
      plan: "{}",
      facts: "{}",
      context: "{}",
      invocation_template: "{}",
    }
    assert_true(
      journal_material.with_explanation({
        ..wires,
        facts: "x".repeat(CLIENT_EFFECT_RUN_EXPLANATION_BYTES),
      })
      is Err(CapacityExceeded),
    )
    let extended = project_with_material(
        read,
        () => Ok(()),
        Some(binding),
        journal_material.with_explanation(wires).unwrap(),
      )
      .unwrap()
      .write_plan(locators)
      .unwrap()
    assert_eq(extended.mutations.length(), 7)
    let original = extended.mutations[5]
    assert_eq(extended.mutations[6].body, ready)
    let point = client_effect_run_explanation_point(request)
    assert_eq(original.target.namespace_name, point.namespace_name)
    assert_eq(original.target.key, point.key)
    assert_eq(original.expected_revision, None)
    let stored = inventory_row(original.target.key, original.body, revision=0L)
    let retained = read_client_effect_run_explanation_record(
      stored, request, definition,
    ).unwrap()
    assert_eq(retained.facts, wires.facts)
    assert_eq(retained.context, wires.context)
    assert_true(
      read_client_effect_run_explanation_record(
        stored, request, foreign_definition,
      )
      is Err(InvalidOriginal),
    )
  }
  let authority = inventory_row(
    "authority",
    epoch_authority_fixture_body("1200"),
    revision=5L,
  )
  let clock = select_client_node_submission_epoch_clock(
    admit_client_submission_epoch_custody(authority.body).unwrap(),
    reference.epoch,
    now.to_int64(),
    None,
  ).unwrap()
  let observed = { snapshot, locator: None, authority, clock, restart: None, }
  let configured = client_local_product_sdk_bootstrap_originals(
    "/private/effect-capture-source-fixture", at,
  ).unwrap()
  let (_, result_policy) = select_client_local_run_policy_profile(
    client_local_run_policy_profile_wire(configured.profile),
    configured.original.common,
    StandardLocal,
    None,
  ).unwrap()
  let installed_policy : ClientLocalNodeValuesInstalledPolicy = {
    profile,
    result_policy,
    read: configured.read,
    adoption_cid: "sha256:" + "b".repeat(64),
    authority_scope_cid: scope,
    local_source_scope: None,
    account: OriginalConfiguration,
    accountless_checkpoints: false,
    retained_https_read_only: false,
    published_result_required: false,
  }
  let (pending, admission_wire, offer) = prepare_client_local_node_effect_first_write(
    observed,
    candidate,
    installed_policy,
    at,
    point => read(point.key.namespace_name, point.key.key),
    (_, _, _) => Ok(()),
    "custody",
    durability=Durable,
  ).unwrap()
  assert_eq(offer.guards[1].namespace_name, "client_submission_epoch")
  assert_eq(offer.guards[1].row.body, authority.body)
  assert_eq(offer.mutations[6].expected_revision, Some(authority.revision))
  assert_eq(offer.mutations[6].body, epoch_authority_fixture_body("1500"))
  assert_eq(
    offer.mutations[7].target.namespace_name,
    CLIENT_REQUEST_LOOKUP_DEADLINE_NAMESPACE,
  )
  assert_eq(offer.mutations[7].target.key, client_request_scope_cid(request))
  let successor = Array::from_fixed_array(offer.mutations).map(mutation => {
    let revision = mutation.successor_revision()
    (
      mutation.target.namespace_name,
      inventory_row(mutation.target.key, mutation.body, revision~),
    )
  })
  let committed = read_client_saved_run_reference(
    "local",
    client_request_authority_scope_cid(request),
    locators.by_id.definition_cid,
    (namespace_name, key) => inventory_read(successor, namespace_name, key),
    row => {
      let (retained, _, _) = decode_client_run_journal_row_with_observation_originals(
        row.body,
      ).unwrap()
      Ok({
        request: retained.request,
        definition: retained.definition,
        checkpoint: None,
        cancellation_head: retained.cancellation_head,
        task_materials_cid: None,
      })
    },
    "custody",
  ).unwrap()
  assert_eq(
    admission_wire,
    client_saved_submission_admission_wire(committed, durability=Durable).unwrap(),
  )
  let matches = (namespace_name, key, revision, body) => {
    inventory_read(successor, namespace_name, key) is Ok(Some(row)) &&
    row.revision == revision &&
    row.body == body
  }
  assert_true(offer.matches_successor(matches))
  assert_false(
    offer.matches_successor((namespace_name, key, revision, body) => {
      if namespace_name == "client_submitted_intents" {
        matches(namespace_name, key, revision - 1L, body)
      } else {
        matches(namespace_name, key, revision, body)
      }
    }),
  )
  let read_committed = (table, key, _) => inventory_read(successor, table, key)
  fn start(read, current, publisher, dispatch) {
    prepare_client_local_node_values_start_step(
      pending,
      request,
      current,
      publisher,
      read,
      _ => Ok(()),
      _ => Ok(()),
      (_, _, _) => Ok(()),
      "custody",
      dispatch~,
    )
  }
  assert_true(
    start((table, key, _) => read(table, key), true, binding, None)
    is Err(Observation("custody")),
  )
  assert_true(
    start(read_committed, false, binding, None)
    is Err(Start(AuthorizationDenied)),
  )
  assert_true(
    start(read_committed, true, foreign_binding, None) is Err(ChangedOriginal),
  )
  let node_dispatch = start(read_committed, true, binding, None).unwrap()
  let (guards, before_dispatch, dispatch_body) = client_local_node_values_start_step_rows(
    node_dispatch,
  )
  assert_eq(guards[0].row.body, ready)
  assert_eq(before_dispatch.body, body)
  let dispatched = { ..before_dispatch, revision: 1L, body: dispatch_body, }
  let read_dispatched = (table, target, limit) => {
    if table == "client_runs" && target == dispatched.key {
      Ok(Some(dispatched))
    } else {
      read_committed(table, target, limit)
    }
  }
  assert_true(
    start(read_dispatched, true, binding, None) is Err(Observation("custody")),
  )
  let dispatch = observe_client_local_node_values_start_step(
    node_dispatch,
    reference,
    read_dispatched,
    _ => Ok(()),
    "custody",
  ).unwrap()
  let node_claim = start(read_dispatched, true, binding, Some(dispatch)).unwrap()
  verify_effect_capture_publication_boundary(
    node_claim, node_dispatch, store_authority, 11UL, 22UL, at,
  )
  let (_, predecessor, claim_body) = client_local_node_values_start_step_rows(
    node_claim,
  )
  assert_eq((predecessor.revision, predecessor.body), (1L, dispatch_body))
  let source_capture_run = node_claim
    .effect_source_capture_original(request, definition)
    .unwrap()
  assert_eq(
    (
      source_capture_run.key,
      source_capture_run.revision,
      source_capture_run.body,
    ),
    (predecessor.key, predecessor.revision + 1L, claim_body),
  )
  assert_true(
    node_dispatch.effect_source_capture_original(request, definition) is None,
  )
  assert_true(
    node_claim.effect_source_capture_original(
      { ..request, caller_request_id: "another-request", },
      definition,
    )
    is None,
  )
  let (claimed, _, _) = decode_client_run_journal_row_with_observation_originals(
    claim_body,
  ).unwrap()
  assert_true(claimed.dispatch_reserved && claimed.physical_start_claimed)
  assert_true(
    prepare_client_local_node_effect_first_write(
      observed,
      candidate,
      installed_policy,
      at,
      point => read(point.key.namespace_name, point.key.key),
      (_, _, _) => Err(CapacityExceeded),
      "custody",
      durability=Durable,
    )
    is Err(Encoding(CapacityExceeded)),
  )
  let (row, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    body,
  ).unwrap()
  assert_eq(claimed.effect_material_originals, row.effect_material_originals)
  assert_true(policy is Some(_) && observation is Some(_))
  assert_eq(
    row.publication_binding,
    client_local_node_values_publication_binding_originals(binding, definition).map(value => {
        value.1
      },
    ),
  )
  assert_false(
    row.dispatch_reserved ||
    row.physical_start_claimed ||
    row.cancellation_requested(),
  )
  assert_true(row.checkpoint is None)
  let packet = read_client_effect_material_journal_packet(
    row.effect_material_originals.unwrap(),
    (namespace_name, key) => {
      inventory_read(
        candidate.material_chunks.map(chunk => {
          (
            CLIENT_TASK_MATERIAL_NAMESPACE,
            inventory_row(chunk.0, @utf8.encode(chunk.1)),
          )
        }),
        namespace_name,
        key,
      )
    },
    "material custody lost",
  ).unwrap()
  assert_eq(packet.materials_wire, wire)
  assert_eq(packet.submission_reference, reference.wire)
  let observed = decode_client_submitted_journal_row(ready).unwrap()
  assert_eq(
    observed.run_admission,
    Some((request, @publication.publication_contract_identity(definition), 0L)),
  )
  assert_eq(observed.run_state_observation, Some((0L, None)))
  // A completed Store lookup for this same request is never a fresh append.
  let already = client_run_journal_row_body({
    ..row,
    effect_material_originals: None,
    publication_binding: None,
    publication_policy_originals: None,
  }).unwrap()
  assert_true(
    project(
      (table, id) => {
        if table == "client_runs" && id == key {
          Ok(Some(inventory_row(id, already)))
        } else {
          read(table, id)
        }
      },
      () => Err("must not inspect cancellation"),
      Some(binding),
    )
    is Err(ForeignRun),
  )
  let located = read_client_saved_run_reference(
    "local",
    scope,
    @publication.publication_contract_identity(definition),
    (table, id) => {
      match table {
        "client_run_reference_index" if id == locator.0 =>
          Ok(Some(inventory_row(id, locator.1)))
        "client_submitted_intents" if id == preparing.key =>
          Ok(Some(inventory_row(id, ready, revision=8L)))
        "client_runs" if id == key => Ok(Some(inventory_row(id, body)))
        _ => Err("wrong original")
      }
    },
    original => {
      if original.key == key && original.body == body && original.revision == 0L {
        Ok({
          request,
          definition,
          checkpoint: None,
          cancellation_head: None,
          task_materials_cid: None,
        })
      } else {
        Err("wrong Run")
      }
    },
    "custody",
  ).unwrap()
  assert_eq(client_saved_submission_row(located).body, ready)
  let original_locator = inventory_row(locator.0, locator.1)
  fn admit(saved, physical_locator) {
    client_first_effect_saved_admission_wire(
      snapshot,
      saved,
      materials,
      candidate,
      physical_locator,
      durability=Durable,
    )
  }
  assert_true(admit(located, original_locator) is Ok(_))
  let changed_run = {
    ..located,
    run: Some(inventory_row(key, mutate_first_effect_row_body(body))),
  }
  assert_true(admit(changed_run, original_locator) is Err(CustodyLost))
  let changed_submission = {
    ..located,
    submission: {
      ..located.submission,
      body: mutate_first_effect_row_body(ready),
    },
  }
  assert_true(admit(changed_submission, original_locator) is Err(CustodyLost))
  let changed_locator = {
    ..original_locator,
    body: mutate_first_effect_row_body(locator.1),
  }
  assert_true(admit(located, changed_locator) is Err(CustodyLost))

  // The existing entry binds Publication when it persists the Checkpoint.
  // Its start must use the unbound original, while Local starts the bound Run.
  let legacy_candidate = project(read, () => Ok(()), None).unwrap()
  let (legacy_run, _, legacy_ready, legacy_locator) = client_effect_run_journal_append_rows(
    legacy_candidate,
  )
  let (_, legacy_body, _, _) = client_run_journal_append_rows(legacy_run)
  assert_eq(legacy_ready, ready)
  assert_eq(legacy_locator, locator)
  let legacy = { ..located, run: Some(inventory_row(key, legacy_body)), }
  fn legacy_start(saved, authority, dispatch) {
    prepare_client_effect_first_start_step(
      snapshot,
      saved,
      materials,
      legacy_candidate,
      original_locator,
      authority,
      dispatch~,
    )
  }
  assert_true(
    legacy_start(legacy, false, None) is Err(Observation(AuthorizationDenied)),
  )
  assert_true(legacy_start(located, true, None) is Err(InvalidOriginal))
  let changed_legacy_run = inventory_row(
    key,
    mutate_first_effect_row_body(legacy_body),
  )
  assert_true(
    legacy_start({ ..legacy, run: Some(changed_legacy_run), }, true, None)
    is Err(InvalidOriginal),
  )
  assert_true(
    legacy_start(
      { ..legacy, submission: changed_submission.submission, },
      true,
      None,
    )
    is Err(InvalidOriginal),
  )
  let dispatch = legacy_start(legacy, true, None).unwrap()
  let (first, dispatch_body) = client_effect_first_start_step_row(dispatch)
  assert_eq((first.key, first.revision, first.body), (key, 0L, legacy_body))
  let dispatched = inventory_row(key, dispatch_body, revision=1L)
  assert_true(confirm_client_effect_first_start_step(dispatch, dispatched))
  assert_false(confirm_client_effect_first_start_step(dispatch, first))
  assert_false(
    confirm_client_effect_first_start_step(dispatch, {
      ..dispatched,
      body: mutate_first_effect_row_body(dispatched.body),
    }),
  )
  let reserved = { ..legacy, run: Some(dispatched), }
  assert_true(
    legacy_start(legacy, true, Some(dispatch)) is Err(InvalidOriginal),
  )
  assert_true(legacy_start(reserved, true, None) is Err(InvalidOriginal))
  let claim = legacy_start(reserved, true, Some(dispatch)).unwrap()
  let (claimed_before, legacy_claim_body) = client_effect_first_start_step_row(
    claim,
  )
  assert_eq((claimed_before.revision, claimed_before.body), (1L, dispatch_body))
  let (legacy_claimed, _, _) = decode_client_run_journal_row_with_observation_originals(
    legacy_claim_body,
  ).unwrap()
  assert_true(
    legacy_claimed.dispatch_reserved && legacy_claimed.physical_start_claimed,
  )
  assert_eq(
    legacy_claimed.effect_material_originals,
    row.effect_material_originals,
  )
  assert_true(
    confirm_client_effect_first_start_step(
      claim,
      inventory_row(key, legacy_claim_body, revision=2L),
    ),
  )
  assert_true(legacy_start(reserved, true, Some(claim)) is Err(InvalidOriginal))

  assert_eq(legacy_claimed.publication_binding, None)
  assert_eq(claimed.publication_binding, row.publication_binding)
  let binding = client_publication_store_binding_body(
    "local", store_authority, 11UL, 22UL,
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  let cp_limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 128,
    max_depth: 16,
  }
  let artifact = @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "saved-effect",
      continuation_state_cid: "sha256:" + "1".repeat(64),
      subject: RunUnit(
        run_id="first-effect-run",
        unit_id=client_effect_compilation_unit_id(allowed.compilation),
        run_definition_cid=definition_cid,
      ),
      phase: Commit,
      kind: EffectSet,
      required_artifact_cid: "sha256:" + "2".repeat(64),
      review_projection_cid: "sha256:" + "3".repeat(64),
      requirements: [EffectScopeApproved],
      reason_code: "review_required",
      human_summary: "Original Effect",
      created_at: at,
      expires_at: until,
    },
    cp_limits,
  ).unwrap()
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    artifact,
    artifact.wire,
  ).unwrap()
  let claimed_row = inventory_row(key, legacy_claim_body, revision=2L)
  let waiting_step = prepare_client_effect_waiting_step(
    materials,
    legacy_candidate,
    claim,
    claimed_row,
    artifact,
    persisted,
    ("local", store_authority, 11UL, 22UL),
    at,
    true,
  ).unwrap()
  let resume_binding : @checkpoint.ResumeBinding = {
    authorization_context_cid: scope,
    environment_binding_cid: prepared_client_effect_computation_environment_cid(
      prepared,
    ),
  }
  assert_true(
    node_dispatch.prepare_effect_waiting(artifact, resume_binding, at)
    is Err(ForeignOriginal),
  )
  let target = @checkpoint.seal_checkpoint(
    {
      ..artifact.checkpoint,
      checkpoint_id: "first-effect-run-target-0",
      phase: Preflight,
      kind: ReadAccess,
      requirements: [InvocationScopeApproved],
    },
    cp_limits,
  ).unwrap()
  let target_approval : ClientEffectCheckpointAuthorization = {
    authorities: [{ key_id: "target-key", reviewer_id: "reviewer", }],
    decision_subject_cid: "sha256:" + "b".repeat(64),
    requested_claims: [],
    configuration_cid: Some("sha256:" + "5".repeat(64)),
  }
  let (target_plan, target_waiting) = node_claim
    .prepare_effect_read_waiting(
      target,
      target_approval,
      resume_binding,
      at,
      _ => Ok(()),
      (_, _, _, _) => Ok(()),
    )
    .unwrap()
  assert_eq(target_waiting.artifact, target)
  assert_eq(target_waiting.effect_authorization, Some(target_approval))
  assert_true(target_waiting.effect_ledger.is_empty())
  assert_eq(target_plan.guards.length(), 1)
  assert_eq(target_plan.guards[0].row.body, claim_body)
  let namespaces = Array::from_iter(
    target_plan.mutations.iter().map(mutation => mutation.target.namespace_name),
  )
  assert_eq(namespaces, [
    "client_runs",
    "client_checkpoint_id_index",
    client_checkpoint_pending_namespace(scope),
  ])
  let second_target = @checkpoint.seal_checkpoint(
    {
      ..target.checkpoint,
      checkpoint_id: @checkpoint.effect_target_read_checkpoint_id(
        "first-effect-run", 1,
      ),
      required_artifact_cid: "sha256:" + "7".repeat(64),
    },
    cp_limits,
  ).unwrap()
  let target_claim : @checkpoint.ResumeClaim = {
    claimant: "target-restart",
    generation: 1L,
  }
  let target_locator : ClientJournalPhysicalRow = {
    key: target_plan.mutations[1].target.key,
    revision: 0L,
    body: target_plan.mutations[1].body,
  }
  let unauthorized_replacement = prepare_client_checkpoint_replacement(
    inventory_row(
      key,
      target_plan.mutations[0].body,
      revision=target_plan.guards[0].row.revision + 2L,
    ),
    target_locator,
    target_claim,
    resume_binding,
    binding,
    1600L,
    second_target,
    at,
    (_, _, _) => true,
    _ => Ok(()),
    effect_authorization=Some(target_approval),
    target_capture=Some((node_claim.effect_capture_original().unwrap(), [])),
  )
  assert_true(unauthorized_replacement is Err(ReplacementOriginalChanged))
  verify_model_effect_checkpoint_replacement(
    claimed,
    node_claim.effect_capture_original().unwrap(),
    target_waiting,
    artifact,
  )
  assert_true(
    node_claim.prepare_effect_waiting(target, resume_binding, at)
    is Err(Checkpoint(UnsupportedReview)),
  )
  assert_true(
    node_dispatch.prepare_effect_read_waiting(
      target,
      target_approval,
      resume_binding,
      at,
      _ => Ok(()),
      (_, _, _, _) => Ok(()),
    )
    is Err(ForeignOriginal),
  )
  let node_waiting = node_claim
    .prepare_effect_waiting(artifact, resume_binding, at)
    .unwrap()
  let (checkpoint_cid, checkpoint_id, state) = node_waiting.receipt()
  assert_eq(checkpoint_cid, artifact.checkpoint_cid)
  assert_eq(checkpoint_id, artifact.checkpoint.checkpoint_id)
  assert_eq(
    state.wire,
    client_effect_review_checkpoint_waiting_state(
      artifact,
      artifact.wire,
      at,
      client_effect_allowed_run_result_names(allowed),
      cp_limits,
    ).unwrap(),
  )
  assert_eq(
    (node_waiting.before.key, node_waiting.before.revision),
    (waiting_step.before.key, waiting_step.before.revision),
  )
  assert_eq(node_waiting.before.body, claim_body)
  assert_eq(waiting_step.before.body, legacy_claim_body)
  assert_eq(node_waiting.body, waiting_step.body)
  assert_eq(
    (node_waiting.witness.key, node_waiting.witness.body),
    (waiting_step.witness.key, waiting_step.witness.body),
  )
  assert_eq(
    (node_waiting.locator.key, node_waiting.locator.body),
    (waiting_step.locator.key, waiting_step.locator.body),
  )
  assert_true(node_waiting.pending.target == waiting_step.pending.target)
  assert_eq(node_waiting.pending.body, waiting_step.pending.body)
  let configured : @checkpoint.ResumeBinding = {
    ..resume_binding,
    environment_binding_cid: "sha256:" + "6".repeat(64),
  }
  assert_true(
    node_claim.prepare_effect_waiting(
      artifact,
      { ..configured, authorization_context_cid: "sha256:" + "5".repeat(64), },
      at,
    )
    is Err(Waiting(InvalidMaterial)),
  )
  let bound = node_claim
    .prepare_effect_waiting(artifact, configured, at)
    .unwrap()
  let (bound_run, _, _) = decode_client_run_journal_row_with_observation_originals(
    bound.body,
  ).unwrap()
  let checkpoint = decode_client_checkpoint_journal_row(
    bound_run.checkpoint.unwrap(),
    definition,
    cp_limits,
  ).unwrap()
  assert_eq(checkpoint.binding, configured)
  assert_eq(checkpoint.effect_authorization, None)
  let partial_review = @checkpoint.seal_checkpoint(
    {
      ..artifact.checkpoint,
      requirements: [EffectScopeApproved, PartialApplicationAccepted],
    },
    cp_limits,
  ).unwrap()
  assert_true(
    node_claim.prepare_effect_waiting(partial_review, configured, at)
    is Err(Checkpoint(UnsupportedReview)),
  )
  let gate : ClientEffectCheckpointAuthorization = {
    authorities: [{ key_id: "review-key", reviewer_id: "reviewer", }],
    decision_subject_cid: "sha256:" + "4".repeat(64),
    requested_claims: [PartialApplicationAccepted],
    configuration_cid: Some("sha256:" + "5".repeat(64)),
  }
  assert_true(
    node_claim.prepare_effect_waiting(
      artifact,
      configured,
      at,
      effect_authorization=Some(gate),
    )
    is Err(Checkpoint(UnsupportedReview)),
  )
  let hosted = node_claim
    .prepare_effect_waiting(
      partial_review,
      configured,
      at,
      effect_authorization=Some(gate),
    )
    .unwrap()
  let (hosted_run, _, _) = decode_client_run_journal_row_with_observation_originals(
    hosted.body,
  ).unwrap()
  let hosted_checkpoint = decode_client_checkpoint_journal_row(
    hosted_run.checkpoint.unwrap(),
    definition,
    cp_limits,
  ).unwrap()
  assert_eq(
    hosted_checkpoint.artifact.checkpoint_cid,
    partial_review.checkpoint_cid,
  )
  assert_eq(hosted_checkpoint.effect_authorization, Some(gate))
  assert_true(
    prepare_client_effect_waiting_step(
      materials,
      legacy_candidate,
      claim,
      claimed_row,
      artifact,
      persisted,
      ("foreign", store_authority, 11UL, 22UL),
      at,
      true,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    prepare_client_effect_waiting_step(
      materials,
      legacy_candidate,
      claim,
      { ..claimed_row, revision: 3L, },
      artifact,
      persisted,
      ("local", store_authority, 11UL, 22UL),
      at,
      true,
    )
    is Err(ForeignOriginal),
  )
  let waiting = inventory_row(key, waiting_step.body, revision=3L)
  let witness = waiting_step.witness
  let cp_location = waiting_step.locator
  let actual_rows = [
    ("client_run_reference_index", original_locator),
    (
      "client_submitted_intents",
      inventory_row(preparing.key, ready, revision=8L),
    ),
    ("client_runs", waiting),
    ("client_effect_custody", witness),
    ("client_checkpoint_id_index", cp_location),
  ]
  let waiting_write = waiting_step.write_plan()
  fn confirms_waiting(
    rows : Array[(String, ClientJournalPhysicalRow)],
  ) -> Bool {
    waiting_write.matches_successor((table, key, revision, body) => {
      inventory_read(rows, table, key) is Ok(Some(actual)) &&
      actual.key == key &&
      actual.revision == revision &&
      actual.body == body
    })
  }
  // A lost commit reply is unconfirmed when only the Run, witness and
  // locator match. The pending-order row is part of the same original Write.
  assert_false(confirms_waiting(actual_rows))
  let pending = waiting_step.pending
  let pending_row = inventory_row(pending.target.key, pending.body, revision=0L)
  assert_true(
    confirms_waiting(
      actual_rows + [(pending.target.namespace_name, pending_row)],
    ),
  )
  assert_false(
    confirms_waiting(
      actual_rows +
      [(pending.target.namespace_name, { ..pending_row, revision: 1L, })],
    ),
  )
  for entry in successor {
    if entry.0 == CLIENT_TASK_MATERIAL_NAMESPACE {
      actual_rows.push(entry)
    }
  }
  let early_rows = actual_rows.copy()
  early_rows[2] = ("client_runs", inventory_row(key, body))
  let selected_policy = (
    profile,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
  )
  fn observe_unsupported(rows : Array[(String, ClientJournalPhysicalRow)]) {
    let read = (table, id) => inventory_read(rows, table, id)
    read_client_saved_run_reference_for_original(
      "local",
      scope,
      definition_cid,
      read,
      (reference, row, intent) => {
        inspect_client_local_saved_run_reference(
          reference,
          row,
          intent,
          selected_policy,
          read,
          _ => Ok(()),
          "custody",
          fund_nested=Some((_, _, _) => Ok(())),
        )
      },
      "custody",
    )
  }
  let before_waiting = observe_unsupported(early_rows).unwrap()
  assert_true(before_waiting.support() is Some(SavedEffectOwnerRequired))
  assert_false(before_waiting.can_attach())
  assert_true(before_waiting.checkpoint_status() is Ok(None))
  early_rows[2] = ("client_runs", inventory_row(key, claim_body, revision=2L))
  let started = observe_unsupported(early_rows).unwrap()
  assert_true(started.claimed_effect_without_checkpoint())
  assert_true(started.can_attach())
  assert_true(started.checkpoint_status() is Ok(None))
  let saved_waiting = observe_unsupported(actual_rows).unwrap()
  assert_true(saved_waiting.support() is Some(SavedCheckpointOwnerRequired))
  assert_true(saved_waiting.can_attach())
  let (before_decision, policy, observation) = decode_client_run_journal_row_with_observation_originals(
    waiting.body,
  ).unwrap()
  let waiting_checkpoint = before_decision.checkpoint.unwrap()
  let original_review = decode_client_checkpoint_journal_row(
    waiting_checkpoint, definition, cp_limits,
  ).unwrap()
  let expiry = artifact.checkpoint.expires_at
  let expired_state = @checkpoint.issue_waiting_exit_run_state(
      original_review.state.run_id,
      expiry,
      original_review.declared_results,
      original_review.unknown_effects,
      cp_limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, cp_limits))
    .unwrap()
  let expired_checkpoint = client_checkpoint_journal_row_body({
    ..original_review,
    state: expired_state,
    updated_at: expiry,
  }).unwrap()
  let expired_rows = actual_rows.copy()
  expired_rows[2] = (
    "client_runs",
    inventory_row(
      key,
      client_run_journal_row_body(
        { ..before_decision, checkpoint: Some(expired_checkpoint), },
        local_run_policy_originals=policy,
        run_observation_originals=observation,
      ).unwrap(),
      revision=waiting.revision + 1L,
    ),
  )
  let expired_review = (
    rows : Array[(String, ClientJournalPhysicalRow)],
    locator : ClientJournalPhysicalRow,
    marker : ((@checkpoint.SealedCheckpoint) -> Bool)?,
  ) => {
    read_client_checkpoint_review_original(
      "local",
      scope,
      binding,
      locator,
      (table, key) => inventory_read(rows, table, key),
      row => {
        decode_client_run_journal_row_with_observation_originals(row.body)
        .map(decoded => (decoded.0, decoded.1, decoded.2, false))
        .map_err(_ => "decode")
      },
      "custody",
      (_, _, _) => Ok(()),
      _ => Ok(()),
      expired_review_marker=marker,
    )
  }
  assert_true(expired_review(expired_rows, cp_location, None) is Err("custody"))
  assert_true(
    expired_review(expired_rows, cp_location, Some(_ => false))
    is Err("custody"),
  )
  let marker = Some(candidate => candidate == artifact)
  assert_true(
    expired_review(expired_rows, cp_location, marker)
    is Ok(Some(EffectReview(ClosedEffect(closed)))) &&
    closed.checkpoint.artifact == artifact &&
    closed.checkpoint.resolution_cid is None &&
    closed.checkpoint.updated_at == expiry,
  )
  let waiting_revision = decode_client_checkpoint_locator(cp_location).unwrap().waiting_revision
  let (archived_index, archive) = prepare_client_checkpoint_archive(
    cp_location,
    before_decision.request,
    artifact,
    waiting_revision,
    expired_checkpoint,
    (_, _, _) => true,
  ).unwrap()
  let locator = inventory_row(
    archived_index.target.key,
    archived_index.body,
    revision=1L,
  )
  let archive_rows = actual_rows.copy()
  archive_rows[2] = (
    "client_runs",
    inventory_row(
      key,
      client_run_journal_row_body(
        { ..before_decision, checkpoint: None, },
        local_run_policy_originals=policy,
        run_observation_originals=observation,
      ).unwrap(),
      revision=waiting.revision + 1L,
    ),
  )
  assert_true(expired_review(archive_rows, locator, marker) is Err("custody"))
  archive_rows.push(
    (
      archive.target.namespace_name,
      inventory_row(archive.target.key, archive.body),
    ),
  )
  assert_true(
    expired_review(archive_rows, locator, marker)
    is Ok(Some(EffectReview(ClosedEffect(closed)))) &&
    closed.current is None &&
    closed.checkpoint.artifact == artifact &&
    closed.checkpoint.resolution_cid is None &&
    closed.checkpoint.updated_at == expiry,
  )
  let (foreign_checkpoint, _) = checkpoint_journal_test_original()
  for
    invalid in [
      { ..before_decision, checkpoint: Some(waiting_checkpoint + " "), },
      {
        ..before_decision,
        checkpoint: Some(
          client_checkpoint_journal_row_body(foreign_checkpoint).unwrap(),
        ),
      },
      { ..before_decision, effect_material_originals: Some("{}"), },
    ] {
    let changed = actual_rows.copy()
    let body = client_run_journal_row_body(
      invalid,
      local_run_policy_originals=policy,
      run_observation_originals=observation,
    ).unwrap()
    changed[2] = ("client_runs", { ..waiting, body, })
    assert_true(observe_unsupported(changed) is Err("custody"))
  }
  fn observe(rows, store, fund, expected : @checkpoint.ResumeBinding?) {
    read_client_waiting_effect_original(
      "local",
      scope,
      definition_cid,
      store,
      (table, key) => inventory_read(rows, table, key),
      row => {
        decode_client_run_journal_row_with_observation_originals(row.body)
        .map(decoded => decoded.0)
        .map_err(_ => "decode")
      },
      "custody",
      fund,
      resume_binding=expected,
    )
  }
  let view = observe(actual_rows, binding, (_, _, _) => Ok(()), None).unwrap()
  assert_eq(
    saved_waiting.checkpoint_status(),
    Ok(Some(view.status_wire().unwrap())),
  )
  let configured_rows = actual_rows.copy()
  configured_rows[2] = ("client_runs", { ..waiting, body: bound.body, })
  configured_rows[3] = ("client_effect_custody", bound.witness)
  assert_true(
    observe(configured_rows, binding, (_, _, _) => Ok(()), Some(configured))
    is Ok(_),
  )
  assert_true(
    observe(configured_rows, binding, (_, _, _) => Ok(()), Some(resume_binding))
    is Err("custody"),
  )
  let hosted_rows = actual_rows.copy()
  hosted_rows[2] = ("client_runs", { ..waiting, body: hosted.body, })
  hosted_rows[3] = ("client_effect_custody", hosted.witness)
  hosted_rows[4] = ("client_checkpoint_id_index", hosted.locator)
  let hosted_waiting = observe(
    hosted_rows,
    binding,
    (_, _, _) => Ok(()),
    Some(configured),
  ).unwrap()
  let resumed = @checkpoint.issue_lifecycle_run_state(
      hosted_waiting.checkpoint.state.run_id,
      @publication.Resuming,
      at,
      hosted_waiting.checkpoint.declared_results,
      cp_limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, cp_limits))
    .unwrap()
  let active : ClientEffectClosedOriginal = {
    request: hosted_waiting.run.request,
    current: Some((waiting, (hosted_waiting.run, policy, observation))),
    checkpoint: {
      ..hosted_waiting.checkpoint,
      state: resumed,
      resume_intent_id: Some("original-intent"),
      resume_intent: Some({
        state: @checkpoint.ResumeClaimed,
        generation: 2L,
        claimant: "current-owner",
        lease_expires_ms: 2000L,
      }),
    },
    approval: None,
    companion: true,
  }
  let previous : @checkpoint.ResumeClaim = {
    claimant: "old-owner",
    generation: 1L,
  }
  let current : @checkpoint.ResumeClaim = {
    claimant: "current-owner",
    generation: 2L,
  }
  assert_false(active.owns_resume_claim("original-intent", previous))
  assert_false(active.owns_resume_claim("another-intent", current))
  assert_true(active.owns_resume_claim("original-intent", current))
  let source_original = hosted_waiting.checkpoint.artifact.checkpoint
  let source = @checkpoint.seal_checkpoint(
    {
      ..source_original,
      checkpoint_id: @checkpoint.effect_source_read_checkpoint_id(
        resumed.run_id,
        source_original.required_artifact_cid,
      ).unwrap(),
      kind: @checkpoint.ReadAccess,
      phase: @checkpoint.Preflight,
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    cp_limits,
  ).unwrap()
  let before_source_read = {
    ..active,
    checkpoint: {
      ..active.checkpoint,
      artifact: source,
      effect_ledger: [],
      effect_authorization: active.checkpoint.effect_authorization.map(authorization => {
        ..authorization,
        requested_claims: [],
      }),
    },
    companion: false,
  }
  let after_source_read = {
    ..before_source_read,
    checkpoint: {
      ..before_source_read.checkpoint,
      source_read_entered_generation: Some(2L),
    },
  }
  assert_true(
    before_source_read.prepare_resume(
      "next-owner",
      2001L,
      1000L,
      active.checkpoint.binding,
      (_, _, _) => Ok(()),
    )
    is Ok(ReserveEffectResume(_)),
  )
  assert_true(
    after_source_read.prepare_resume(
      "next-owner",
      2001L,
      1000L,
      active.checkpoint.binding,
      (_, _, _) => Ok(()),
    )
    is Ok(EffectResumeBusy),
  )
  let target_active = {
    ..active,
    companion: false,
    checkpoint: {
      ..active.checkpoint,
      artifact: target,
      effect_authorization: Some(target_approval),
    },
  }
  fn stopped_read(original : ClientEffectClosedOriginal, claim, sampled) {
    original.prepare_stopped_read_resume("original-intent", claim, sampled, (
      _,
      _,
      _,
    ) => Ok(()))
  }
  assert_true(stopped_read(active, current, 1999L) is Err(InvalidOriginal))
  assert_true(
    stopped_read(target_active, previous, 1999L) is Err(InvalidOriginal),
  )
  assert_true(
    stopped_read(target_active, current, 2000L) is Err(ResumeFenceStale),
  )
  let snapshot = { ..hosted_waiting.submission, run: Some(waiting), }
  let stop_binding = active.checkpoint.binding
  assert_true(
    prepare_client_resumed_effect_stop(
      active, snapshot, "original-intent", current, stop_binding,
    )
    is Ok(None),
  )
  let failed = @checkpoint.issue_lifecycle_run_state(
      resumed.run_id,
      @publication.Failed,
      at,
      active.checkpoint.declared_results,
      cp_limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, cp_limits))
    .unwrap()
  let completed : ClientEffectClosedOriginal = {
    ..active,
    checkpoint: {
      ..active.checkpoint,
      state: failed,
      resume_intent: active.checkpoint.resume_intent.map(intent => {
        ..intent,
        state: @checkpoint.ResumeCompleted,
      }),
    },
  }
  assert_true(
    prepare_client_resumed_effect_stop(
      completed, snapshot, "original-intent", previous, stop_binding,
    )
    is Err(OriginalUnavailable),
  )
  assert_true(
    prepare_client_resumed_effect_stop(
      completed,
      { ..snapshot, run: Some({ ..waiting, key: "foreign", }), },
      "original-intent",
      current,
      stop_binding,
    )
    is Err(OriginalUnavailable),
  )
  assert_true(
    prepare_client_resumed_effect_stop(
      completed, snapshot, "original-intent", current, stop_binding,
    )
    is Ok(Some({ advance: true, .. })),
  )
  let mut reserved = 0
  for (claim, now) in [(previous, 1999L), (current, 2000L)] {
    assert_true(
      active.prepare_unsent_refusal(
        definition_cid,
        "original-intent",
        claim,
        now,
        (_, _, _) => {
          reserved += 1
          Ok(())
        },
      )
      is Err(ResumeFenceStale),
    )
  }
  assert_eq(reserved, 0)
  let settlement : ClientEffectClosedOriginal = {
    ..active,
    checkpoint: { ..active.checkpoint, settlement_only: true, },
  }
  let changed_binding = {
    ..stop_binding,
    authorization_context_cid: "sha256:" + "f".repeat(64),
  }
  assert_true(
    settlement.prepare_unsent_refusal(
      definition_cid,
      "original-intent",
      current,
      1999L,
      (_, _, _) => Ok(()),
      revoked_binding=Some(stop_binding),
    )
    is Ok((EffectNoLongerResuming, None)),
  )
  let uncertain : ClientEffectClosedOriginal = {
    ..settlement,
    checkpoint: { ..settlement.checkpoint, unknown_effects: ["append"], },
  }
  assert_true(
    uncertain.prepare_unsent_refusal(
      definition_cid,
      "original-intent",
      current,
      1999L,
      (_, _, _) => Ok(()),
      revoked_binding=Some(changed_binding),
    )
    is Ok((EffectAlreadyEntered, None)),
  )
  assert_true(
    settlement.prepare_unsent_refusal(
      definition_cid,
      "original-intent",
      previous,
      1999L,
      (_, _, _) => Ok(()),
      revoked_binding=Some(changed_binding),
    )
    is Err(ResumeFenceStale),
  )
  let cancelled_run = {
    ..hosted_waiting.run,
    cancellation_head: Some(cancellation_journal_head_fixture),
  }
  let logical_scope = client_request_logical_scope(cancelled_run.request)
  let preview = partial_review.checkpoint.required_artifact_cid
  let correlation = "\"1\""
  let dispatch_key = @effect.prepare_effect_dispatch_key(
    logical_scope, preview, correlation, 128, 16, 4,
  ).unwrap()
  let locator = @effect.prepare_logical_item_locator(
    logical_scope, "program", "unit", "save", correlation, 64, 128, 16, 4,
  ).unwrap()
  let basis = @effect.prepare_effect_ledger_basis(
    logical_scope, locator, dispatch_key, scope, scope, scope, scope, scope, "unavailable",
    scope, scope,
  ).unwrap()
  let (effect_ledger, _) = prepare_effect_ledger_entries(
    client_request_scope_cid(cancelled_run.request),
    preview,
    [{ locator, key: dispatch_key, basis, }],
    None,
  ).unwrap()
  let cancelled : ClientEffectClosedOriginal = {
    ..settlement,
    current: Some((waiting, (cancelled_run, policy, observation))),
    checkpoint: { ..settlement.checkpoint, effect_ledger, },
  }
  fn stop_effect(
    original : ClientEffectClosedOriginal,
    binding : @checkpoint.ResumeBinding,
    claim : @checkpoint.ResumeClaim,
    now : Int64,
  ) {
    original.prepare_unsent_refusal(
      definition_cid,
      "original-intent",
      claim,
      now,
      (_, _, _) => Ok(()),
      stop_binding=Some(binding),
    )
  }
  assert_true(
    stop_effect(cancelled, stop_binding, current, 1999L)
    is Ok((ClosedUnsentEffect({ status: @publication.Cancelled, .. }), Some(_))),
  )
  assert_true(
    stop_effect(cancelled, changed_binding, current, 1999L)
    is Ok((EffectNoLongerResuming, None)),
  )
  for (claim, now) in [(previous, 1999L), (current, 2000L)] {
    assert_true(
      stop_effect(cancelled, stop_binding, claim, now) is Err(ResumeFenceStale),
    )
  }
  let cancelled_uncertain : ClientEffectClosedOriginal = {
    ..cancelled,
    checkpoint: uncertain.checkpoint,
  }
  assert_true(
    stop_effect(cancelled_uncertain, stop_binding, current, 1999L)
    is Ok((EffectAlreadyEntered, None)),
  )
  let proof = first_effect_fixture_rejection_proof(
    partial_review, definition_cid, "reviewer", at, cp_limits,
  )
  let signature = "A".repeat(86) + "=="
  for key in ["review-key", "other-installed-key"] {
    let signed = @checkpoint.seal_prepared_resolution_proof(
      proof, key, signature,
    ).unwrap()
    let selected : ClientEffectResolutionReviewer = {
      registration: { key_id: key, reviewer_id: "reviewer", },
      policy_cid: gate.configuration_cid.unwrap(),
    }
    let mut reads = 0
    fn prepare_actor(
      original : ClientConfiguredResolutionOriginal,
      cid : String,
      actor_mismatch : Bool,
      actor_after_original : Bool,
    ) -> Result[
      ClientEffectResolutionProofChallenge,
      ClientEffectResolutionOriginalIssue,
    ] {
      prepare_client_configured_checkpoint_resolution(
        cid,
        signed,
        None,
        at,
        () => true,
        cp_limits,
        (_, _, _) => true,
        _ => {
          if actor_mismatch {
            Some({
              ..selected,
              registration: { key_id: key, reviewer_id: "other-reviewer", },
            })
          } else {
            Some(selected)
          }
        },
        id => {
          guard id == partial_review.checkpoint.checkpoint_id else {
            return Err(ClientEffectResolutionOriginalIssue::InvalidOriginal)
          }
          reads += 1
          Ok(original)
        },
        issue => issue,
        actor_after_original~,
      )
    }
    fn prepare(original : ClientEffectCheckpointOriginal, cid : String) {
      prepare_actor(EffectResolutionOriginal(original), cid, false, false)
    }
    let candidate = prepare(
      PendingEffect(hosted_waiting),
      partial_review.checkpoint_cid,
    )
    assert_eq(reads, 1)
    if key == "review-key" {
      assert_true(
        prepare(PendingEffect(view), partial_review.checkpoint_cid)
        is Err(InvalidOriginal),
      )
      assert_true(
        prepare(PendingEffect(hosted_waiting), artifact.checkpoint_cid)
        is Err(Resolution(CheckpointBindingMismatch("checkpoint_cid"))),
      )
      assert_eq(reads, 2)
      assert_true(
        prepare_actor(
          EffectResolutionOriginal(PendingEffect(hosted_waiting)),
          partial_review.checkpoint_cid,
          true,
          false,
        )
        is Err(ReviewerRefused),
      )
      assert_eq(reads, 2)
      assert_true(
        prepare_actor(
          EffectResolutionOriginal(PendingEffect(hosted_waiting)),
          partial_review.checkpoint_cid,
          true,
          true,
        )
        is Err(ReviewerActorMismatch),
      )
      assert_eq(reads, 3)
      let challenge = candidate.unwrap()
      assert_eq(
        challenge.proofs(),
        ("reviewer", (key, proof.preimage(), signature), None),
      )
      let verified = challenge
        .verified(() => true, (reviewer_key, cid, provided) => {
          reviewer_key == key &&
          cid == proof.preimage() &&
          provided == signature
        })
        .unwrap()
      let previous = @checkpoint.admit_checkpoint_resolution(
        partial_review,
        signed,
        None,
        {
          key_id: key,
          reviewer_id: "reviewer",
          expected_authority_scope_cid: scope,
          authority_context_cid: configured.authorization_context_cid,
          policy_cid: gate.configuration_cid.unwrap(),
          proof_preimage: proof.preimage(),
        },
        gate.authorities,
        at,
        cp_limits,
      ).unwrap()
      assert_eq(
        verified.attestation_preimage(),
        Some(previous.attestation_preimage),
      )
      let pending = hosted.write_plan().mutations[3]
      let retiring = verified.configured_pending_order().unwrap()
      assert_eq(retiring.namespace_name, pending.target.namespace_name)
      assert_eq(retiring.row.key, pending.target.key)
      assert_eq(retiring.row.body, pending.body)
      let (answer, plan) = verified
        .prepare_configured_journal_decision(
          "host-key",
          signature,
          at,
          cp_limits,
          _ => Ok(()),
          (_, _, _) => Ok(()),
        )
        .unwrap()
      guard answer is AnswerDecision(decision) else {
        fail("expected signed decision")
      }
      assert_eq(plan.guards.length(), 4)
      assert_eq(plan.mutations.length(), 1)
      assert_eq(plan.mutations[0].expected_revision, Some(3L))
      assert_eq(plan.mutations[0].body, decision.rows().1)
      assert_eq(decision.verified.resolution_cid, previous.resolution_cid)
      assert_eq(decision.state.status, @publication.Cancelled)
      let closed_rows = hosted_rows.copy()
      closed_rows[2] = (
        "client_runs",
        { ..waiting, revision: 4L, body: plan.mutations[0].body, },
      )
      let saved_closed = observe_unsupported(closed_rows).unwrap()
      assert_true(saved_closed.can_attach())
      assert_eq(
        saved_closed.checkpoint_status(),
        Ok(Some(checkpoint_journal_status_wire(decision.state, 4L).unwrap())),
      )
      let closed = read_client_effect_checkpoint_original(
          "local",
          scope,
          binding,
          hosted.locator,
          (table, key) => {
            if table == "client_runs" && key == waiting.key {
              Ok(Some({ key, revision: 4L, body: plan.mutations[0].body, }))
            } else {
              inventory_read(hosted_rows, table, key)
            }
          },
          row => {
            decode_client_run_journal_row_with_observation_originals(row.body)
            .map(decoded => (decoded.0, decoded.1, decoded.2, false))
            .map_err(_ => "decode")
          },
          "custody",
          (_, _, _) => Ok(()),
          ExactResumeBinding(configured),
        )
        .unwrap()
        .unwrap()
      let repeated = prepare(closed, partial_review.checkpoint_cid)
        .unwrap()
        .verified(() => true, (_, _, proof_signature) => {
          proof_signature == signature
        })
        .unwrap()
      assert_true(
        repeated.closed_answer()
        is Some(RepeatAnswer(@checkpoint.Rejected, _, cid)) &&
        cid == previous.resolution_cid,
      )
      guard closed is ClosedEffect(closed) else {
        fail("Missing closed Effect")
      }
      let installed_repeat = prepare_actor(
          ClosedEffectResolutionRecord(closed.request, {
            ..closed.checkpoint,
            effect_authorization: None,
          }),
          partial_review.checkpoint_cid,
          false,
          false,
        )
        .unwrap()
        .verified(() => true, (_, _, proof_signature) => {
          proof_signature == signature
        })
        .unwrap()
      assert_true(
        installed_repeat.closed_answer()
        is Some(RepeatAnswer(@checkpoint.Rejected, _, cid)) &&
        cid == previous.resolution_cid,
      )
      let (answer, plan) = verified
        .prepare_configured_journal_decision(
          "host-key",
          signature,
          partial_review.checkpoint.expires_at,
          cp_limits,
          _ => Ok(()),
          (_, _, _) => Ok(()),
        )
        .unwrap()
      assert_true(answer is CloseExpiredCheckpoint)
      let record = decode_client_run_journal_row_with_observation_originals(
          plan.mutations[0].body,
        ).unwrap().0
      let closure = decode_client_checkpoint_journal_row(
        record.checkpoint.unwrap(),
        definition,
        cp_limits,
      ).unwrap()
      assert_true(
        closure.verified_wire is None && closure.resume_intent is None,
      )
      assert_eq(closure.state.status, @publication.Cancelled)
      assert_eq(closure.updated_at, partial_review.checkpoint.expires_at)
    } else {
      assert_true(candidate is Err(Resolution(AuthorityNotPermitted)))
    }
  }
  assert_eq(view.checkpoint.artifact.wire, artifact.wire)
  let summary = @encode.writer(8192, 50, 4)
  assert_true(view.write_summary(summary))
  let body = @encode.finish(summary)
  assert_eq(
    body,
    "{\"checkpointId\":\"saved-effect\",\"checkpointCid\":\"" +
    artifact.checkpoint_cid +
    "\",\"kind\":\"effect_set\",\"phase\":\"commit\",\"subject\":{\"kind\":\"run_unit\",\"runId\":\"first-effect-run\",\"runDefinitionCid\":\"" +
    definition_cid +
    "\"},\"requiredArtifact\":{\"type\":\"effect_set_preview\",\"cid\":\"sha256:" +
    "2".repeat(64) +
    "\"},\"reviewProjectionCid\":\"sha256:" +
    "3".repeat(64) +
    "\",\"requirements\":[\"effect_scope_approved\"],\"createdAt\":\"" +
    at +
    "\",\"expiresAt\":\"" +
    until +
    "\",\"humanSummary\":\"Original Effect\"}",
  )
  let change = waiting_step.write_plan()
  assert_eq(change.guards[0].row.body, claimed_row.body)
  assert_eq(change.mutations.length(), 4)
  let pending = change.mutations[3]
  assert_eq(
    client_pending_checkpoint_locator_key(pending.body),
    Some(cp_location.key),
  )
  assert_true(
    client_pending_checkpoint_locator_key(
      b"[[],[\"client_task_run_materials\",\"foreign\"]]",
    )
    is None,
  )
  let exact_cursor = at + "|" + artifact.checkpoint_cid
  let prefix_cursor = at[0:at.length() - 1].to_owned() +
    "|" +
    artifact.checkpoint_cid
  assert_eq(
    pending.target.key,
    client_checkpoint_pending_page(scope, exact_cursor, 1).unwrap().after_key,
  )
  assert_true(
    client_checkpoint_pending_page(scope, prefix_cursor, 1).unwrap().after_key <
    pending.target.key,
  )
  let indexed : ClientCheckpointPendingRow = {
    order: inventory_row(pending.target.key, pending.body),
    originals: FixedArray::from_array(
      actual_rows.map(pair => {
        let exact : ClientJournalPhysicalExactRow = {
          namespace_name: pair.0,
          row: pair.1,
        }
        exact
      }),
    ),
  }
  let page = client_checkpoint_pending_page(scope, "", 1).unwrap()
  let listing = @encode.writer(8192, 54, 8)
  let reads : Array[(String, String)] = []
  page
  .write(
    listing,
    [indexed],
    _ => {
      read_client_waiting_effect_checkpoint_locator(
        "local",
        scope,
        binding,
        cp_location,
        (table, key) => {
          reads.push((table, key))
          Ok(indexed.read(table, key))
        },
        row => {
          decode_client_run_journal_row_with_observation_originals(row.body)
          .map(decoded => decoded.0)
          .map_err(_ => "decode")
        },
        "custody",
        (_, _, _) => Ok(()),
      ).bind(original => {
        match original.pending_page_original(at) {
          Some(admitted) => Ok(admitted)
          None => Err("expired")
        }
      })
    },
    "custody",
  )
  .unwrap()
  assert_eq(@encode.finish(listing), "{\"items\":[" + body + "]}")
  assert_eq(reads.map(pair => pair.0), [
    "client_runs",
    "client_run_reference_index",
    "client_submitted_intents",
    CLIENT_TASK_MATERIAL_NAMESPACE,
    CLIENT_TASK_MATERIAL_NAMESPACE,
    CLIENT_TASK_MATERIAL_NAMESPACE,
    CLIENT_TASK_MATERIAL_NAMESPACE,
    "client_effect_custody",
  ])
  assert_eq(
    reads
    .filter(pair => pair.0 == CLIENT_TASK_MATERIAL_NAMESPACE)
    .map(pair => pair.1),
    client_task_material_read_keys(client_request_scope_cid(request)),
  )
  assert_true(view.pending_page_original(until) is None)
  let expired_listing = @encode.writer(8192, 54, 8)
  page
  .write(
    expired_listing,
    [indexed],
    _ => Ok(view.pending_index_original().unwrap()),
    "custody",
    observed_at=Some(until),
  )
  .unwrap()
  assert_eq(@encode.finish(expired_listing), "{\"items\":[]}")
  assert_true(
    observe(actual_rows, binding + "foreign", (_, _, _) => Ok(()), None)
    is Err("custody"),
  )
  assert_true(
    observe(actual_rows, binding, (_, _, _) => Err("budget"), None)
    is Err("budget"),
  )
  for
    (table, original) in [
      ("client_runs", waiting),
      ("client_checkpoint_id_index", cp_location),
    ] {
    let changed = actual_rows.map(pair => {
      if pair.0 == table {
        (table, { ..original, revision: original.revision + 1L, })
      } else {
        pair
      }
    })
    assert_true(
      observe(changed, binding, (_, _, _) => Ok(()), None) is Err("custody"),
    )
  }
  // The earlier revision-only replacement was rejected above. A new waiting
  // position carries the actual successor revision in the same ID locator.
  let next_revision = 7L
  let next_locator = client_checkpoint_locator_body(
    view.run.request,
    artifact,
    next_revision,
  ).unwrap()
  let later = actual_rows.map(pair => {
    let (table, row) = pair
    match table {
      "client_runs" => (table, { ..row, revision: next_revision, })
      "client_checkpoint_id_index" => (table, { ..row, body: next_locator, })
      _ => pair
    }
  })
  let later_waiting = observe(later, binding, (_, _, _) => Ok(()), None).unwrap()
  assert_eq(
    client_saved_submission_run_row(later_waiting.submission).unwrap().revision,
    next_revision,
  )
  let decided_at = @values.epoch_milliseconds_timestamp((now + 1).to_int64()).unwrap()
  let resolution = reject_first_effect_fixture(
    artifact, definition_cid, scope, decided_at, cp_limits,
  )
  let cancelled = @checkpoint.issue_waiting_exit_run_state(
    "first-effect-run",
    decided_at,
    view.checkpoint.declared_results,
    [],
    cp_limits,
  ).unwrap()
  let checkpoint = client_checkpoint_journal_row_body({
    ..view.checkpoint,
    updated_at: decided_at,
    state: @checkpoint.admit_run_state_wire(cancelled, cp_limits).unwrap(),
    resolution_cid: Some(resolution.resolution_cid),
    verified_wire: Some(resolution.wire),
  }).unwrap()
  let decided_run = { ..before_decision, checkpoint: Some(checkpoint), }
  let decided = inventory_row(
    key,
    client_run_journal_row_body(
      decided_run,
      local_run_policy_originals=policy,
      run_observation_originals=observation,
    ).unwrap(),
    revision=4L,
  )
  let decided_rows = actual_rows.map(pair => {
    if pair.0 == "client_runs" {
      (pair.0, decided)
    } else {
      pair
    }
  })
  fn observe_decision(row, rows, store, fund) {
    observe_client_decided_effect_checkpoint(
      "local",
      scope,
      store,
      row,
      decided_run,
      (table, id) => inventory_read(rows, table, id),
      (_, _) => Err("unexpected publication read"),
      "custody",
      fund,
    )
  }
  let (inspection, state) = observe_decision(decided, decided_rows, binding, (
    _,
    _,
    _,
  ) => Ok(())).unwrap()
  assert_true(
    client_request_identity_relation(inspection.request, request) == SameRequest,
  )
  assert_true(inspection.checkpoint is Some(entries) && entries.is_empty())
  assert_true(state.contains("\"status\":\"cancelled\""))
  assert_true(state.contains("\"revision\":4"))
  let successor = decode_client_checkpoint_journal_row(
    checkpoint, definition, cp_limits,
  ).unwrap()
  let (later_before, later_body) = later_waiting
    .rewrite_checkpoint(successor, None, None)
    .unwrap()
  assert_eq(later_before.revision, next_revision)
  let later_decided = {
    ..decided,
    revision: next_revision + 1L,
    body: later_body,
  }
  let later_decided_rows = later.map(pair => {
    if pair.0 == "client_runs" {
      (pair.0, later_decided)
    } else {
      pair
    }
  })
  let (_, later_state) = observe_decision(
    later_decided,
    later_decided_rows,
    binding,
    (_, _, _) => Ok(()),
  ).unwrap()
  assert_true(later_state.contains("\"revision\":8"))
  assert_true(
    observe(decided_rows, binding, (_, _, _) => Ok(()), None) is Err("custody"),
  )
  assert_true(
    observe_decision(waiting, actual_rows, binding, (_, _, _) => Ok(()))
    is Err("custody"),
  )
  assert_true(
    observe_decision(decided, decided_rows, binding + "foreign", (_, _, _) => {
      Ok(())
    })
    is Err("custody"),
  )
  assert_true(
    observe_decision(decided, decided_rows, binding, (_, _, _) => Err("budget"))
    is Err("budget"),
  )
  assert_true(
    observe_decision(decided, actual_rows, binding, (_, _, _) => Ok(()))
    is Err("custody"),
  )
  for table in ["client_checkpoint_id_index", "client_effect_custody"] {
    let changed = decided_rows.map(pair => {
      if pair.0 == table {
        (table, { ..pair.1, revision: pair.1.revision + 1L, })
      } else {
        pair
      }
    })
    assert_true(
      observe_decision(decided, changed, binding, (_, _, _) => Ok(()))
      is Err("custody"),
    )
  }
}

///|
// The portable Common fixture checks DATA binding without a physical signer.
fn verify_model_effect_checkpoint_replacement(
  run : ClientRunJournalEncoding,
  capture : ClientEffectCaptureOriginal,
  waiting : ClientCheckpointJournalRecord,
  effect : @checkpoint.SealedCheckpoint,
) -> Unit raise {
  let limits = client_checkpoint_journal_limits()
  let at = effect.checkpoint.created_at
  let expires = effect.checkpoint.expires_at
  let now = @values.timestamp_epoch_milliseconds(at).unwrap()
  let model = @checkpoint.seal_checkpoint(
    {
      ..effect.checkpoint,
      checkpoint_id: "original-model-before-effect",
      phase: @checkpoint.Preflight,
      kind: @checkpoint.ModelInvocation,
      requirements: [@checkpoint.InvocationScopeApproved],
    },
    limits,
  ).unwrap()
  let scope = model.checkpoint.required_artifact_cid
  let (unattested, _) = preflight_resume_test_approval(
    model, "model_invocation", scope, expires, limits,
  )
  // The Journal consumes an already-attested approval. Use the canonical
  // storage envelope with a fixture signature for this transition test.
  guard @json.parse(unattested) is Object(wrapper) &&
    wrapper["resolution"] is Object(resolution) else {
    fail("Original Model approval fixture")
  }
  ignore(resolution.remove("resolution_cid"))
  resolution["resolution_cid"] = Json::string(
    client_effect_read_cid(Json::object(resolution)).unwrap(),
  )
  ignore(wrapper.remove("verified_resolution_cid"))
  wrapper["host_attestation"] = Json::object({
    "scheme": Json::string("ed25519-v1"),
    "host_key_id": Json::string("fixture-model-host"),
    "signature": Json::string("A".repeat(86) + "=="),
  })
  wrapper["verified_resolution_cid"] = Json::string(
    client_effect_read_cid(Json::object(wrapper)).unwrap(),
  )
  let proof = @canonical.stringify_value(
    client_effect_read_value(Json::object(wrapper)).unwrap(),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  let approval = @checkpoint.inspect_stored_checkpoint_decision(proof, limits).unwrap().approval.unwrap()
  let effect_binding = client_effect_waiting_resume_binding(
    run.request,
    capture.materials.prepared,
  )
  let execution_context = @publication.run_publication_execution_context(
    capture.materials.allowed.admission,
  )
  let model_binding = model_checkpoint_resume_binding(execution_context, {
    authorization_context_cid: "sha256:" + "9".repeat(64),
    environment_binding_cid: "sha256:" + "a".repeat(64),
  })
  let reconstructed = model_checkpoint_resume_binding(
    execution_context, effect_binding,
  )
  assert_eq(
    reconstructed.authorization_context_cid,
    model_binding.authorization_context_cid,
  )
  assert_true(
    reconstructed.environment_binding_cid !=
    model_binding.environment_binding_cid,
  )
  let claim : @checkpoint.ResumeClaim = {
    claimant: "original-model-host",
    generation: 1L,
  }
  let lease : ClientModelResumeLease = {
    claim,
    binding: model_binding,
    intent_id: @checkpoint.resume_intent_id(
      model.checkpoint_cid,
      approval.resolution_cid,
      limits,
    ).unwrap(),
    lease_expires_ms: now + 60000L,
    run_revision: 4L,
    checkpoint_cid: model.checkpoint_cid,
    scope_cid: scope,
    resolution_cid: approval.resolution_cid,
    verified_resolution_cid: approval.verified_resolution_cid,
    grant_expires_ms: now + 30000L,
  }
  let original : ClientCheckpointJournalRecord = {
    ..waiting,
    artifact: model,
    state: @checkpoint.admit_run_state_wire(
      @checkpoint.issue_lifecycle_run_state(
        @publication.run_definition_run_id(run.definition).unwrap(),
        @publication.Resuming,
        at,
        waiting.declared_results,
        limits,
      ).unwrap(),
      limits,
    ).unwrap(),
    resolution_cid: Some(approval.resolution_cid),
    verified_wire: Some(proof),
    resume_intent_id: Some(lease.intent_id),
    resume_intent: Some({
      state: @checkpoint.ResumeClaimed,
      claimant: claim.claimant,
      generation: claim.generation,
      lease_expires_ms: lease.lease_expires_ms,
    }),
    binding: model_binding,
    effect_authorization: None,
  }
  let original_wire = client_checkpoint_journal_row_body(original).unwrap()
  assert_true(
    decode_client_checkpoint_journal_row_and_approval(
      original_wire,
      run.definition,
      client_effect_ledger_wire_limits(),
    )
    is Ok(_),
  )
  assert_true(run.effect_material_originals is Some(_))
  let before = inventory_row(
    client_request_scope_cid(run.request),
    encode_effect_checkpoint_on_run(run, None, None, original, None).unwrap(),
    revision=lease.run_revision,
  )
  let locator : ClientJournalPhysicalRow = {
    key: client_checkpoint_locator_key(
      client_request_authority_scope_cid(run.request),
      model.checkpoint.checkpoint_id,
    ),
    revision: 0L,
    body: client_checkpoint_locator_body(run.request, model, 2L).unwrap(),
  }
  let captured = {
    ..capture,
    model_effect_packet_wire: run.effect_material_originals,
  }
  fn replace(
    binding,
    next_binding,
    acknowledged,
    fund : (Int32, Int32, Int32) -> Bool,
  ) {
    prepare_client_checkpoint_replacement(
      before,
      locator,
      claim,
      binding,
      capture.publication.body,
      now,
      effect,
      at,
      fund,
      _ => Ok(()),
      model_lease=Some(acknowledged),
      next_binding=Some(next_binding),
      target_capture=Some((captured, [])),
    )
  }
  let archive_funding = Ref(0)
  prepare_client_checkpoint_archive(
    locator,
    run.request,
    model,
    2L,
    original_wire,
    (_, _, _) => {
      archive_funding.val += 1
      true
    },
  ).unwrap()
  |> ignore
  assert_true(archive_funding.val > 0)
  for refused in [1, archive_funding.val + 1] {
    let funding = Ref(0)
    assert_true(
      replace(model_binding, effect_binding, lease, (_, _, _) => {
        funding.val += 1
        funding.val != refused
      })
      is Err(ReplacementCapacityExceeded),
    )
    assert_eq(funding.val, refused)
  }
  // A refusal never offers a Write. The same original rows still prepare an
  // atomic archive and waiting Effect together when both allocations fit.
  let allow = (_, _, _) => true
  let next = match replace(model_binding, effect_binding, lease, allow) {
    Ok(value) => value
    Err(ReplacementOriginalChanged) =>
      fail("Original Model or Effect binding changed")
    Err(ReplacementLeaseEnded) => fail("Original Model lease ended")
    Err(ReplacementCapacityExceeded) =>
      fail("Checkpoint replacement capacity exceeded")
    Err(ReplacementWaiting(_)) => fail("Next Checkpoint waiting was rejected")
    Err(ReplacementEffect(_)) => fail("Next Effect waiting was rejected")
  }
  let plan = next.write_plan(now).unwrap()
  assert_true(lease.grant_expires_ms < lease.lease_expires_ms)
  assert_true(next.write_plan(lease.grant_expires_ms - 1L) is Ok(_))
  assert_true(
    next.write_plan(lease.grant_expires_ms) is Err(ReplacementLeaseEnded),
  )
  assert_eq(plan.guards.length(), 2)
  let original_guard = plan.guards[0].row
  assert_eq(
    (original_guard.key, original_guard.revision, original_guard.body),
    (before.key, before.revision, before.body),
  )
  let locator_guard = plan.guards[1].row
  assert_eq(
    (locator_guard.key, locator_guard.revision, locator_guard.body),
    (locator.key, locator.revision, locator.body),
  )
  assert_eq(next.next.artifact, effect)
  assert_eq(next.next.binding, effect_binding)
  assert_true(next.next.resolution_cid is None)
  assert_true(next.next.effect_ledger.is_empty())
  assert_true(
    replace(reconstructed, effect_binding, lease, allow)
    is Err(ReplacementOriginalChanged),
  )
  assert_true(
    replace(
      model_binding,
      effect_binding,
      { ..lease, binding: reconstructed, },
      allow,
    )
    is Err(ReplacementOriginalChanged),
  )
  assert_true(
    replace(
      model_binding,
      {
        ..effect_binding,
        environment_binding_cid: reconstructed.environment_binding_cid,
      },
      lease,
      allow,
    )
    is Err(ReplacementOriginalChanged),
  )
}

///|
fn reject_first_effect_fixture(
  artifact : @checkpoint.SealedCheckpoint,
  definition_cid : String,
  scope : String,
  at : String,
  limits : @checkpoint.WireLimits,
) -> @checkpoint.VerifiedResolution {
  let actor = "fixture-reviewer"
  let key = "fixture-reviewer-key"
  let signature = "A".repeat(86) + "=="
  let proof = first_effect_fixture_rejection_proof(
    artifact, definition_cid, actor, at, limits,
  )
  let signed = @checkpoint.seal_prepared_resolution_proof(proof, key, signature).unwrap()
  let admitted = @checkpoint.admit_checkpoint_resolution(
    artifact,
    signed,
    None,
    {
      key_id: key,
      reviewer_id: actor,
      expected_authority_scope_cid: scope,
      authority_context_cid: scope,
      policy_cid: "sha256:" + "5".repeat(64),
      proof_preimage: proof.preimage(),
    },
    [{ key_id: key, reviewer_id: actor, }],
    at,
    limits,
  ).unwrap()
  @checkpoint.seal_verified_resolution(
    admitted, "fixture-host-key", signature, limits,
  ).unwrap()
}

///|
fn first_effect_fixture_rejection_proof(
  artifact : @checkpoint.SealedCheckpoint,
  definition_cid : String,
  actor : String,
  at : String,
  limits : @checkpoint.WireLimits,
) -> @checkpoint.PreparedResolutionProof {
  let unsigned = try {
    let writer = @encode.writer(4096, 64, 8)
    @encode.begin_object(writer)
    for
      (field, item) in [
        ("version", "actql-checkpoint-resolution/0.1"),
        ("actor", actor),
        ("checkpoint_cid", artifact.checkpoint_cid),
        ("checkpoint_id", artifact.checkpoint.checkpoint_id),
        ("decided_at", at),
        ("decision", "rejected"),
        ("required_artifact_cid", artifact.checkpoint.required_artifact_cid),
        ("review_projection_cid", artifact.checkpoint.review_projection_cid),
        ("resolution_id", "fixture-resolution"),
        ("run_definition_cid", definition_cid),
        ("run_id", "first-effect-run"),
      ] {
      @encode.key(writer, field)
      @encode.string_value(writer, item)
    }
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => panic()
  }
  @checkpoint.prepare_resolution_proof(artifact, unsigned, limits).unwrap()
}

///|
fn mutate_first_effect_row_body(body : Bytes) -> Bytes {
  Bytes::from_array(
    Array::makei(body.length(), index => {
      if index == 0 {
        b'!'
      } else {
        body[index]
      }
    }),
  )
}

///|
fn verify_effect_capture_publication_boundary(
  claim : ClientLocalNodeValuesStartStep,
  reservation : ClientLocalNodeValuesStartStep,
  authority : String,
  device : UInt64,
  inode : UInt64,
  at : String,
) -> Unit raise {
  let account = local_scope_test_account()
  let installation = select_client_local_journal_installation(
    account,
    initialization_fixture_account(),
    b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    initialization_fixture_physical(),
    initialization_fixture_body(),
  ).unwrap()
  let store = select_client_local_publication_store(
    installation,
    "local",
    authority,
    authority,
    {
      installation_root: (1UL, 2UL),
      managed_root: (7UL, 8UL),
      database: (device, inode),
    },
  ).unwrap()
  let run = @publication.publication_contract_identity(claim.pending.definition)
  let scope = client_request_authority_scope_cid(claim.pending.request)
  let policy = client_local_node_values_publication_policy_cid()
  let request = @publication.seal_publication_contract(
    "publication_request",
    (
      $|{"namespace_id":"local","authority_scope_cid":"\{scope}","run_definition_cid":"\{run}","inventory":[{"result_definition_cid":"\{authority}","result_name":"main"}],"publication_policy_cid":"\{policy}","publication_target_cid":"\{authority}","requested_at":"\{at}","version":"actql-publication-request/0.1"}
    ),
    4096,
    128,
    16,
  ).unwrap()
  let attempt = @publication.issue_publication_attempt(
    request,
    claim.pending.definition,
    "effect-capture",
    authority,
    None,
    at,
    4096,
    128,
    16,
  ).unwrap()
  let request_cid = @publication.publication_contract_identity(request)
  let attempt_cid = @publication.publication_contract_identity(attempt)
  let index = @publication.seal_publication_contract(
    "public_index_entry",
    (
      $|{"namespace_id":"local","authority_scope_cid":"\{scope}","run_definition_cid":"\{run}","publication_request_cid":"\{request_cid}","publication_attempt_cid":"\{attempt_cid}","invocation_cid":"\{authority}","result_manifest_cid":"\{authority}","run_receipt_cid":"\{authority}","captured_run_cid":"\{authority}","durable_result_binding_cids":["\{authority}"],"committed_at":"\{at}","version":"actql-public-index-entry/0.1"}
    ),
    4096,
    128,
    16,
  ).unwrap()
  let visits = []
  let install = (step : ClientLocalNodeValuesStartStep) => {
    step.install_effect_capture_publisher(
      store,
      request,
      attempt,
      "operator",
      "local-files",
      () => Some(account),
      () => true,
      fact => {
        visits.push(fact.stage)
        true
      },
    )
  }
  assert_true(install(reservation) is Err(ForeignRequest))
  let writer = install(claim).unwrap()
  assert_true(writer.check(request, attempt, authority, Request, None) is Ok(_))
  assert_true(
    writer.check(request, attempt, authority, Commit, Some(index))
    is Err(AccessDenied),
  )
  assert_true(
    writer.check(request, attempt, authority, ReturnCommitted, Some(index))
    is Err(AccessDenied),
  )
  assert_eq(visits, ["request"])
}

///|
test "waiting Effect quotes the whole Prepared cohort within the Run limit" {
  let request = journal_encoding_original().request
  let scope = client_request_logical_scope(request)
  let scope_cid = client_request_scope_cid(request)
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let preview = cid("1")
  fn claim_for(
    index : Int32,
    effect_id : String,
    original_scope,
    original_preview,
  ) -> ClientEffectDispatchClaim {
    let correlation = "\"" + index.to_string() + "\""
    let key = @effect.prepare_effect_dispatch_key(
      original_scope, original_preview, correlation, 128, 16, 4,
    ).unwrap()
    let locator = @effect.prepare_logical_item_locator(
      original_scope, "program", "unit", effect_id, correlation, 64, 128, 16, 4,
    ).unwrap()
    let basis = @effect.prepare_effect_ledger_basis(
      original_scope,
      locator,
      key,
      cid("2"),
      cid("3"),
      cid("4"),
      cid("5"),
      cid("6"),
      "unavailable",
      cid("7"),
      cid("8"),
    ).unwrap()
    { locator, key, basis, }
  }
  let claims = FixedArray::makei(201, index => {
    claim_for(index, "save", scope, preview)
  })
  let quoted : Array[Int32] = []
  let fund = Some((bytes, _, _, held) => {
    if held != 0 {
      return Err(ClientJournalEncodingIssue::CapacityExceeded)
    }
    quoted.push(bytes)
    Ok(())
  })
  assert_true(
    prepare_effect_ledger_entries(
      scope_cid,
      preview,
      [claims[0], claims[0]],
      fund,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    prepare_effect_ledger_entries(scope_cid, "another-preview", claims, fund)
    is Err(ForeignOriginal),
  )
  assert_eq(quoted, [])
  let key = claims[0].key
  let other_scope = @effect.prepare_logical_request_scope(
    client_request_authority_scope_cid(request),
    "foreign-request",
    128,
  ).unwrap()
  for
    altered in [
      claim_for(0, "archive", other_scope, preview),
      claim_for(0, "archive", scope, cid("9")),
      claim_for(1, "archive", scope, preview),
    ] {
    assert_true(
      prepare_effect_ledger_entries(
        scope_cid,
        preview,
        [claims[0], { ..altered, key, }],
        None,
      )
      is Err(ForeignOriginal),
    )
  }
  let (different_members, _) = prepare_effect_ledger_entries(
    scope_cid,
    preview,
    [claims[0], claim_for(0, "archive", scope, preview)],
    None,
  ).unwrap()
  assert_eq(different_members.length(), 2)
  assert_eq(
    different_members[0].dispatch_key_cid,
    different_members[1].dispatch_key_cid,
  )
  assert_not_eq(
    different_members[0].logical_item_locator_cid,
    different_members[1].logical_item_locator_cid,
  )
  let (entries, extent) = prepare_effect_ledger_entries(
    scope_cid, preview, claims, fund,
  ).unwrap()
  assert_eq(entries.length(), 201)
  assert_eq(quoted, [extent])
  assert_eq(
    extent,
    entries
    .iter()
    .fold(init=0, (total, entry) => {
      total + @utf8.encode(entry.wire).length() + 3 * 71 + 2
    }),
  )
  assert_true(entries.all(entry => entry.state is @effect.Prepared))
  assert_true(
    prepare_effect_ledger_entries(
      scope_cid,
      preview,
      claims,
      Some((required, _, _, _) => {
        if required > extent - 1 {
          Err(CapacityExceeded)
        } else {
          Ok(())
        }
      }),
    )
    is Err(Encoding(CapacityExceeded)),
  )
}
