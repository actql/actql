///|
/// Actual producer/receiver Owners from acquisition_runtime_case. This selects
/// the holder connection before any physical borrow is pinned by the older
/// direct executor diagnostic. HTTP acceptance is a separate boundary.
fn retained_consumer_holder_case(
  handoff : @resident.ResidentRetainedTransfer,
  producer_journal : @dispatch_journal.Journal,
  materials : @host.ClientRunMaterials,
  admission : @resident.ResidentRunAdmission,
  configuration : @resident.ResidentSourceComputeConfiguration,
  input : @host.ClientRetainedTaskInput,
  dispatch : @remote.DispatchRequest,
  another_attempt : @remote.DispatchRequest,
  site : @site.ExecutionSite,
  sqlite : @sqlite.Library,
  root_path : String,
  name : String,
  destination_journal : @journal.Journal,
  destination_bytes : Int64,
  current_query : @remote.RemotePollRetainedCurrent,
  cancel_before_start~ : Bool = false,
  cancel_after_borrow~ : Bool = false,
  chain_task~ : Int32? = None,
  chain_context~ : RetainedNativeChainContext? = None,
  output_unavailable~ : Bool = false,
  effect_materials~ : @host.ClientEffectRunMaterials? = None,
  effect_producer~ : @resident.ResidentEffectProducerExecuted? = None,
  provider~ : Bool = false,
  completion_free_review~ : Bool = false,
  mapped_create_write~ : Bool = false,
) -> Unit raise {
  // Every completed resident consumer has durable file custody. Chain cases
  // additionally make the original Source path unavailable to later tasks.
  let at = if effect_materials is Some(_) {
    "2026-10-09T00:00:00.000Z"
  } else {
    "2026-10-05T00:00:00.000Z"
  }
  let source = match chain_task {
    None if effect_materials is None => configuration.source
    None =>
      {
        ..configuration.source,
        database_path: root_path + "/" + name + ".source-must-not-open",
      }
    Some(task) => {
      assert_true(task == 1 || task == 2)
      assert_true(chain_context is Some(_))
      let missing = name + ".source-must-not-open"
      let root = @filesystem.open_root(root_path).unwrap()
      assert_true(root.inspect_generation(missing).unwrap() is None)
      {
        ..configuration.source,
        retained_output_root: Some(root_path),
        database_path: root_path + "/" + missing,
      }
    }
  }
  let configuration = { ..configuration, source, }
  let document = if chain_task is Some(_) {
    retained_native_chain_document
  } else {
    resident_compute_document
  }
  let environment = @host.admit_client_check_environment(
    resident_effect_source_environment,
    resident_effect_source_bundle_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let compilation = materials.compilation
  let wire = match effect_materials {
    Some(_) => {
      let original_dispatch = @host.client_retained_input_producer_dispatch(
        @host.client_retained_task_input_producer(input),
      )
      let original_envelope = producer_journal
        .dispatch_envelope(
          @remote.dispatch_request_attempt_identity(original_dispatch).unwrap(),
        )
        .unwrap()
        .unwrap()
      @remote.remote_poll_dispatch_run_materials(
        @remote.admit_remote_poll_dispatch_json(original_envelope).unwrap(),
      ).unwrap()
    }
    None =>
      @host.issue_client_task_run_materials(
        materials.prepared,
        compilation,
        materials.admission,
        materials.run_definition,
        environment,
        resident_effect_source_environment,
        document,
        None,
      ).unwrap()
  }
  let binding = @host.client_retained_task_input_binding(input)
  let envelope = @remote.remote_poll_dispatch_materials_json(
    dispatch, binding, wire,
  ).unwrap()
  let poll = @remote.admit_remote_poll_dispatch_json(envelope).unwrap()
  // A valid physical receipt cannot bless a foreign checked consumer port.
  let foreign_binding = @remote.prepare_remote_input_binding(
    @remote.remote_input_binding_body(binding).replace(
      old="\"consumer_input_port\":\"x\"",
      new="\"consumer_input_port\":\"other\"",
    ),
    262144,
  ).unwrap()
  assert_false(
    @remote.remote_input_binding_cid(foreign_binding) ==
    @remote.remote_input_binding_cid(binding),
  )
  // The existing envelope issuer refuses mismatched request/input identity
  // before a retained consumer can be prepared or any physical borrow starts.
  assert_true(
    @remote.remote_poll_dispatch_materials_json(dispatch, foreign_binding, wire)
    is Err(_),
  )
  let before = @site.site_status(site)
  let prepare = fn(selected_poll : @remote.RemotePollDispatch, at : String) {
    let limits : @output.NativeRemoteStandardTransferBindingLimits = {
      max_binding_bytes: 262144,
      max_chunks: 100,
      max_manifest_bytes: 4096,
      max_referenced_bytes: 1048576L,
    }
    match effect_materials {
      Some(_) =>
        @resident.prepare_resident_effect_retained_consumer(
          handoff,
          producer_journal,
          admission,
          retained_compute_effect_limits(),
          configuration,
          selected_poll,
          at,
          limits,
        )
      None =>
        @resident.prepare_resident_retained_consumer(
          handoff, producer_journal, admission, selected_poll, at, limits,
        )
    }
  }
  if effect_materials is Some(_) {
    assert_eq(
      @resident.resident_effect_retained_consumer_producer_identity(
        producer_journal,
        admission,
        retained_compute_effect_limits(),
        configuration,
        poll,
        at,
      ).unwrap(),
      @remote.dispatch_request_identity(
        @host.client_retained_input_producer_dispatch(
          @host.client_retained_task_input_producer(input),
        ),
      ),
    )
  }
  if effect_materials is Some(effect) {
    let (effect_environment, effect_environment_cid, effect_document) = if provider {
      resident_provider_environment()
    } else {
      (
        resident_effect_source_environment, resident_effect_source_bundle_cid, resident_native_effect_document,
      )
    }
    let effect_environment_owner = @host.admit_client_check_environment(
      effect_environment,
      effect_environment_cid,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    ).unwrap()
    let changed = @host.prepare_client_effect_request_identity(
      effect.prepared,
      retained_compute_cid("c"),
      "another-effect-caller",
      @host.source_free_caller_input_intent_cid(),
    ).unwrap()
    let changed_wire = if completion_free_review {
      // Deliberately substitute a valid foreign request in a refusal candidate.
      // This is never used as positive original material evidence.
      let candidate = provider_json(wire)
      guard candidate is Object(fields) else {
        fail("material refusal candidate")
      }
      fields["client_request_identity"] = Json::string(
        @host.client_request_identity_record_wire(changed).unwrap(),
      )
      provider_canonical(candidate)
    } else {
      @host.issue_client_effect_run_materials(
        effect.allowed,
        effect.run_definition,
        effect_environment_owner,
        effect_environment,
        effect_document,
        None,
        retained_compute_effect_limits(),
        request=Some(changed),
      ).unwrap()
    }
    let changed_poll = @remote.admit_remote_poll_dispatch_json(
      @remote.remote_poll_dispatch_materials_json(
        dispatch, binding, changed_wire,
      ).unwrap(),
    ).unwrap()
    assert_true(
      prepare(changed_poll, at)
      is Err({ issue: EffectMaterials(Request(IdentityMismatch)), .. }),
    )
    assert_eq(@site.site_status(site), before)
    assert_true(handoff.result() is Ok(_))
  }
  if effect_materials is None {
    let foreign_admission = {
      ..admission,
      source: Some(("connector://other/source#v", "sha256:" + "0".repeat(64))),
    }
    assert_true(
      @resident.resident_retained_consumer_producer_identity(
        foreign_admission, poll, at,
      )
      is Err(@resident.Refused(@resident_protocol.ForeignSource)),
    )
    assert_eq(@site.site_status(site), before)
  }
  let owner = prepare(poll, at).unwrap()
  let duplicate = prepare(poll, at).unwrap()
  assert_true(physical_equal(owner, duplicate))
  if effect_materials is Some(_) {
    assert_true(
      prepare(poll, "2100-01-01T00:00:00.000Z")
      is Err(
        {
          issue: @resident.Host(
            @resident.Refused(@resident_protocol.NotCurrent),
          ),
          ..
        },
      ),
    )
    assert_true(
      @resident.prepare_resident_effect_retained_consumer(
        handoff,
        producer_journal,
        {
          ..admission,
          source: Some(
            ("connector://foreign/source#v", "sha256:" + "0".repeat(64)),
          ),
        },
        retained_compute_effect_limits(),
        configuration,
        poll,
        at,
        {
          max_binding_bytes: 262144,
          max_chunks: 100,
          max_manifest_bytes: 4096,
          max_referenced_bytes: 1048576L,
        },
      )
      is Err(
        {
          issue: @resident.Host(
            @resident.Refused(@resident_protocol.ForeignSource),
          ),
          ..
        },
      ),
    )
  }
  let different = @remote.admit_remote_poll_dispatch_json(
    @remote.remote_poll_dispatch_materials_json(another_attempt, binding, wire).unwrap(),
  ).unwrap()
  assert_true(prepare(different, at) is Err(_))
  assert_eq(@site.site_status(site), before)
  assert_eq(
    destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
    destination_bytes,
  )
  let configuration = {
    ..configuration,
    source: {
      ..configuration.source,
      retained_output_root: Some(
        if output_unavailable {
          root_path + "/missing-output-root"
        } else {
          root_path
        },
      ),
    },
  }
  let (bundles, fixture_active, journal) = retained_runtime_owners(
    sqlite, site, root_path, name,
  )
  assert_true(owner.effect_computation(journal) is None)
  let active = if chain_task is Some(_) {
    let role = "consumer:" + @remote.dispatch_request_identity(dispatch)
    let exact = bundles
      .acquire_active_component(
        @bundle.native_active_runtime_component_cid(fixture_active),
        @bundle.native_active_runtime_target_triple(fixture_active),
        role,
      )
      .unwrap()
    assert_true(
      bundles
      .release(@bundle.native_active_runtime_process_hold_id(fixture_active))
      .unwrap(),
    )
    assert_eq(@bundle.native_active_runtime_process_hold_id(exact), role)
    exact
  } else {
    fixture_active
  }
  // The same existing Site Owner saves the exact envelope before execution.
  journal.retain_dispatch_envelope(dispatch, envelope).unwrap()
  journal.accept(dispatch).unwrap() |> ignore
  let scope = @remote.dispatch_request_execution_scope(dispatch)
  let execution : @resident.ResidentExecution = {
    site,
    active_runtime: active,
    bundles,
    operation_capability_cid: scope[6],
    issuer_capability_cid: scope[7],
    budgets: [
      @remote.prepare_remote_dispatch_budget(1048576L, 1048576L).unwrap(),
    ],
    installed_contracts: configuration.installed_contracts,
    values_body: configuration.values_body,
    fixed_ms: 1L,
    per_row_ms: 0L,
    per_wire_byte_ms: 0L,
    per_pair_ms: 0L,
    source: Some(resident_query_source(configuration)),
    limits: {
      finalization_quantum: 256,
      max_finalization_rounds: 100,
      row_decode: retained_compute_input_limits().wire,
      bridge_max_entries: 100,
      bridge_max_name_bytes: 10000,
      output: {
        output_export: resident_compute_limits(),
        max_manifest_bytes: 4096,
        max_retained_bytes: 1048576L,
        transfer_chunk_target: 4,
      },
    },
  }
  let entries = Ref(0)
  let borrows = Ref(0)
  let run = () => {
    owner.execute(
      journal,
      execution,
      admission,
      configuration,
      retained_compute_input_limits(),
      "original-producer-holder",
      () => at,
      Some(key => {
        if key != @remote.remote_dispatch_attempt_key(dispatch) {
          return false
        }
        entries.val += 1
        true
      }),
      borrow_observe=() => {
        borrows.val += 1
        if cancel_after_borrow {
          // The real destination borrow has been acquired. Persist cancellation
          // in the original Site journal before Runtime can claim this task.
          journal.request_cancellation(dispatch).unwrap() |> ignore
        }
      },
    )
  }
  if cancel_after_borrow {
    assert_true(run() is Err(_))
    assert_true(owner.effect_computation(journal) is None)
    assert_eq(borrows.val, 1)
    assert_eq(entries.val, 0)
    assert_eq(journal.start_claimant(dispatch).unwrap(), None)
    assert_false(
      @remote.remote_runtime_record_startable(
        journal.require(dispatch).unwrap(),
      ),
    )
    // Borrow return and receiver holding reclamation are separate duties.
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      destination_bytes,
    )
    assert_true(owner.close())
    assert_true(owner.close())
    assert_true(handoff.reclaim().unwrap())
    assert_false(handoff.reclaim().unwrap())
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
    // Replaying this owner cannot pin another borrow or enter Compute.
    assert_true(run() is Err(_))
    assert_eq(borrows.val, 1)
    assert_eq(entries.val, 0)
    bundles
    .release(@bundle.native_active_runtime_process_hold_id(active))
    .unwrap()
    |> ignore
    // Exact no-start proof and completed physical cleanup permit the common
    // release transitions. Neither is inferred from cancellation alone.
    journal
    .commit_transition(
      @remote.prepare_begin_remote_release(journal.require(dispatch).unwrap()).unwrap(),
    )
    .unwrap()
    |> ignore
    journal
    .commit_transition(
      @remote.prepare_confirm_remote_release(journal.require(dispatch).unwrap()).unwrap(),
    )
    .unwrap()
    |> ignore
    let revision = @remote.dispatch_record_revision(
      journal.require(dispatch).unwrap(),
    )
    assert_eq(
      @remote.dispatch_record_state_codes(journal.require(dispatch).unwrap())[2],
      2,
    )
    assert_true(owner.close())
    assert_false(handoff.reclaim().unwrap())
    assert_eq(
      @remote.dispatch_record_revision(journal.require(dispatch).unwrap()),
      revision,
    )
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
    assert_true(journal.close())
    assert_true(bundles.close().unwrap())
    return
  }
  if cancel_before_start {
    let cancelled = journal.request_cancellation(dispatch).unwrap()
    let revision = @remote.dispatch_record_revision(cancelled)
    assert_false(@remote.remote_runtime_record_startable(cancelled))
    assert_true(run() is Err(_))
    assert_true(owner.effect_computation(journal) is None)
    assert_eq(entries.val, 0)
    assert_eq(@site.site_status(site), before)
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      destination_bytes,
    )
    assert_true(owner.close())
    assert_true(owner.close())
    assert_eq(
      @remote.dispatch_record_revision(journal.require(dispatch).unwrap()),
      revision,
    )
    if chain_task is Some(task) {
      assert_eq(task, 2)
      assert_eq(journal.start_claimant(dispatch).unwrap(), None)
      assert_true(handoff.reclaim().unwrap())
      assert_false(handoff.reclaim().unwrap())
      assert_eq(
        destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
        0L,
      )
      assert_true(
        bundles
        .release(@bundle.native_active_runtime_process_hold_id(active))
        .unwrap(),
      )
      // No Runtime or borrow was opened. After the actual holder/receiver
      // cleanup, use the common release transitions for this cancelled record.
      journal
      .commit_transition(
        @remote.prepare_begin_remote_release(journal.require(dispatch).unwrap()).unwrap(),
      )
      .unwrap()
      |> ignore
      journal
      .commit_transition(
        @remote.prepare_confirm_remote_release(
          journal.require(dispatch).unwrap(),
        ).unwrap(),
      )
      .unwrap()
      |> ignore
      let (_, _, cleanup, _, _) = @remote.dispatch_record_state(
        journal.require(dispatch).unwrap(),
      )
      assert_true(cleanup is @remote.CleanupReleased)
      assert_eq(entries.val, 0)
    }
    assert_true(journal.close())
    assert_true(bundles.close().unwrap())
    return
  }
  if output_unavailable {
    assert_true(run() is Err(_))
    assert_true(owner.effect_computation(journal) is None)
    assert_eq(entries.val, 1)
    // Missing physical output is not permission to enter Compute again.
    assert_true(run() is Err(_))
    assert_eq(entries.val, 1)
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      destination_bytes,
    )
    assert_true(owner.close())
    assert_true(owner.close())
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      destination_bytes,
    )
    assert_true(journal.close())
    assert_true(bundles.close().unwrap())
    return
  }
  let executed = run().unwrap()
  if chain_task == Some(1) || effect_materials is Some(_) {
    assert_eq(executed.result_definition_cid, None)
  } else {
    assert_true(executed.result_definition_cid is Some(_))
  }
  assert_eq(entries.val, 1)
  assert_eq(
    duplicate
    .execute(
      journal,
      execution,
      admission,
      configuration,
      retained_compute_input_limits(),
      "original-producer-holder",
      () => at,
      Some(_ => {
        entries.val += 1
        true
      }),
    )
    .unwrap().completion.evidence_cid,
    executed.completion.evidence_cid,
  )
  assert_eq(
    run().unwrap().completion.evidence_cid,
    executed.completion.evidence_cid,
  )
  assert_eq(entries.val, 1)
  assert_eq(borrows.val, 1)
  let captured_effect_owner = if effect_materials is Some(_) {
    owner.effect_computation(journal)
  } else {
    None
  }
  if effect_materials is Some(_) {
    assert_true(owner.effect_computation(producer_journal) is None)
    assert_true(
      physical_equal(
        owner.effect_computation(journal).unwrap(),
        duplicate.effect_computation(journal).unwrap(),
      ),
    )
    if completion_free_review {
      native_mapped_create_context_review(
        owner,
        journal,
        effect_producer.unwrap(),
        producer_journal,
        approved_row=mapped_create_write,
        journal_path=Some(root_path + "/" + name + ".runtime/execution.sqlite3"),
      )
    } else if !provider {
      retained_holder_effect_capture(owner, journal, effect_materials.unwrap())
    }
    if !completion_free_review {
      retained_holder_effect_transfer_capture(
        owner,
        journal,
        effect_producer.unwrap(),
        producer_journal,
        input,
        site,
        provider~,
        root_path~,
        name~,
      )
    }
    assert_eq(entries.val, 1)
    assert_eq(borrows.val, 1)
  } else {
    assert_true(owner.effect_computation(journal) is None)
  }
  // Saved-report preparation uses this real completed consumer. Missing
  // Output custody is a refusal, never permission to enter Compute again.
  let delegated : @resident_protocol.ResidentSiteDelegation = {
    coordinator_authority: @remote.dispatch_request_journal_key(dispatch)[0],
    site_key: scope[0],
    runtime_bundle_cid: scope[2],
    connector_registration: scope[3],
    connector_revision: scope[4],
    strategy_revision: scope[5],
    grant_cid: scope[6],
    evidence_issuer_capability_cid: scope[7],
    budget_cids: [@remote.dispatch_request_budget_cid(dispatch)],
  }
  let attempt = @remote.dispatch_request_attempt_identity(dispatch).unwrap()
  let missing_intent = "sha256:" + "e".repeat(64)
  let result = @publication.prepare_result_definition(
    @host.prepared_client_identity(materials.prepared).program_definition_cid,
    "answer",
  ).unwrap()
  let recorded = @publication.prepare_recorded_run_publication(
    materials.admission,
    materials.run_definition,
    result,
  ).unwrap()
  let saved_revision = @remote.dispatch_record_revision(
    journal.require(dispatch).unwrap(),
  )
  let site_before_report = @site.site_status(site)
  let prepare_report = (site, delegation, attempt, current_time, current) => {
    @resident.prepare_resident_recorded_output(
      journal, site, recorded, delegation, attempt, missing_intent, current_time,
      current,
    )
  }
  if effect_materials is Some(_) {
    // This real Effect output has no public Result. The ordinary publication
    // evidence carried by this fixture belongs to a different Run.
    assert_eq(executed.result_definition_cid, None)
    assert_true(
      prepare_report(site, delegated, attempt, () => at, () => true)
      is Err(@resident.Protocol(@remote.DispatchIdentityMismatch)),
    )
  } else {
    if chain_task == Some(1) {
      // The intermediate file is available only as the original retained
      // producer. The final Result's evidence cannot create an Output intent.
      assert_eq(executed.result_definition_cid, None)
    } else {
      assert_eq(
        executed.result_definition_cid,
        Some(@publication.recorded_run_publication_result_cid(recorded)),
      )
    }
    assert_true(
      prepare_report(site, delegated, attempt, () => at, () => true)
      is Err(@resident.Runtime(@runtime.CompletedRestorationPending)),
    )
    assert_true(
      prepare_report(site, delegated, attempt, () => at, () => false)
      is Err(@resident.Refused(@resident_protocol.NotCurrent)),
    )
    assert_true(
      prepare_report(site, delegated, "another-attempt", () => at, () => true)
      is Err(@resident.EnvelopeMissing),
    )
    assert_true(
      prepare_report(
        site,
        { ..delegated, coordinator_authority: "foreign-coordinator", },
        attempt,
        () => at,
        () => true,
      )
      is Err(@resident.Refused(@resident_protocol.NotCurrent)),
    )
    assert_true(
      prepare_report(
        site,
        delegated,
        attempt,
        () => "2100-01-01T00:00:00.000Z",
        () => true,
      )
      is Err(@resident.Refused(@resident_protocol.NotCurrent)),
    )
    let foreign_site = @site.create_site(
      scope[0],
      2,
      scope[2],
      4,
      4,
      1048576L,
      1048576L,
    ).unwrap()
    assert_true(
      prepare_report(foreign_site, delegated, attempt, () => at, () => true)
      is Err(@resident.Refused(@resident_protocol.NotCurrent)),
    )
  }
  assert_eq(
    @remote.dispatch_record_revision(journal.require(dispatch).unwrap()),
    saved_revision,
  )
  assert_eq(@site.site_status(site), site_before_report)
  assert_eq(entries.val, 1)
  assert_eq(borrows.val, 1)
  assert_true(journal.pending_output_intents().unwrap().is_empty())
  // Completion must name the original file custody before it is available for
  // Output. A process-local completion alone cannot survive holder loss.
  let custody = @dispatch_journal.recovered_site_dispatch_file_custody(
    journal.observation(dispatch).unwrap(),
  ).unwrap()
  assert_true(
    @dispatch_journal.native_output_file_custody_matches_request(
      custody, dispatch,
    ),
  )
  let occurrence = @dispatch_journal.native_output_file_custody_occurrence(
    custody,
  )
  let generation = @dispatch_journal.native_output_file_custody_generation(
    custody,
  )
  let file_root = @filesystem.open_root(root_path).unwrap()
  assert_true(file_root.verify_generation("output-" + occurrence, generation))
  let read_back = @dispatch_journal.open_journal(
    sqlite,
    root_path + "/" + name + ".runtime/execution.sqlite3",
    1048576L,
    @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1").unwrap(),
  ).unwrap()
  let durable_custody = @dispatch_journal.recovered_site_dispatch_file_custody(
    read_back.observation(dispatch).unwrap(),
  ).unwrap()
  assert_eq(
    @dispatch_journal.native_output_file_custody_occurrence(durable_custody),
    occurrence,
  )
  assert_eq(
    @dispatch_journal.native_output_file_custody_generation(durable_custody),
    generation,
  )
  assert_eq(
    @dispatch_journal.native_output_file_custody_content_cid(durable_custody),
    @dispatch_journal.native_output_file_custody_content_cid(custody),
  )
  if effect_materials is None && chain_task is None {
    let original_program = @host.prepared_client_identity(materials.prepared).program_definition_cid
    let another_result = @publication.prepare_result_definition(
      original_program, "different",
    ).unwrap()
    let wrong_result = @publication.prepare_recorded_run_publication(
      materials.admission,
      materials.run_definition,
      another_result,
    ).unwrap()
    assert_eq(
      @publication.recorded_run_publication_run_cid(wrong_result),
      @publication.recorded_run_publication_run_cid(recorded),
    )
    assert_resident_recorded_output_result(
      read_back, site, executed, recorded, wrong_result, delegated, attempt, at,
      destination_journal,
    )
    assert_eq(entries.val, 1)
    assert_eq(borrows.val, 1)
  }
  assert_true(read_back.close())
  let receiver_retained = if effect_materials is Some(_) {
    destination_bytes
  } else {
    0L
  }
  {
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      receiver_retained,
    )
    let after_handoff = @site.site_status(site)
    let replay = prepare(poll, at).unwrap()
    assert_true(physical_equal(replay, owner))
    assert_eq(@site.site_status(site), after_handoff)
    assert_eq(entries.val, 1)
  }
  let subject = @dispatch_journal.recovered_site_dispatch_subject(
    journal.observation(dispatch).unwrap(),
  ).unwrap()
  let fields = @remote.remote_managed_output_subject_projection(subject)
  let facts = executed.runtime
    .inspect_output_facts(dispatch, fields[1])
    .unwrap()
  if chain_task is Some(task) {
    let (_, expected_schema, _) = retained_native_chain_expected(task)
    assert_eq(facts.row_count, 3)
    assert_eq(facts.result_schema_cid, expected_schema)
    assert_eq(
      facts.material_generation,
      retained_native_chain_generation(dispatch, task),
    )
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      0L,
    )
    if task == 1 {
      // The middle's actual durable completion and actual output Runtime are
      // the producer of edge (2, 0). The original Source is never substituted.
      let context = chain_context.unwrap()
      let edge = @host.prepare_client_retained_input_edge(
        materials.prepared,
        compilation,
        materials.admission,
        materials.run_definition,
        2,
        0,
      ).unwrap()
      let observed = journal.observation(dispatch).unwrap()
      let evidence = @dispatch_journal.recovered_site_dispatch_evidence(
        observed,
      ).unwrap()
      let producer = @host.prepare_client_retained_input_producer(
        edge,
        journal.require(dispatch).unwrap(),
        evidence,
        subject,
      ).unwrap()
      acquisition_runtime_transfer_consumer(
        materials,
        admission,
        configuration,
        compilation,
        context.caller,
        context.selected,
        executed.runtime,
        journal,
        dispatch,
        producer,
        fields[1],
        site,
        sqlite,
        root_path,
        name + ".middle-output",
        through_consumer_holder=true,
        consumer_task=2,
        chain_context=Some(context),
      )
      assert_true(@host.client_retained_input_producer_available(producer))
      assert_eq(entries.val, 1)
    }
  } else {
    assert_eq(facts.row_count, 1)
    assert_eq(
      facts.result_schema_cid,
      "sha256:" +
      @sha.hex(@utf8.encode(retained_effect_expected_schema(provider))),
    )
  }
  // A live Result reader prevents output-file cleanup. Its independent file
  // custody stays live after the committed handoff retired the input.
  let reader = executed.runtime
    .open_output_reader(dispatch, fields[1], 128)
    .unwrap()
  assert_false(owner.close())
  assert_true(owner.effect_computation(journal) is None)
  assert_true(file_root.verify_generation("output-" + occurrence, generation))
  assert_eq(
    destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
    receiver_retained,
  )
  if effect_materials is None {
    assert_false(handoff.reclaim().unwrap())
    assert_true(
      handoff.current_reply(current_query) is Err(@resident.CleanupPending),
    )
  } else {
    assert_true(handoff.current_reply(current_query) is Ok(_))
  }
  let bytes : Array[Byte] = []
  while true {
    let chunk = reader.next().unwrap()
    for byte in chunk.bytes {
      bytes.push(byte)
    }
    if chunk.eof {
      break
    }
  }
  if chain_task is Some(task) {
    let (expected_rows, _, expected_content) = retained_native_chain_expected(
      task,
    )
    assert_eq(@utf8.decode(Bytes::from_array(bytes)), expected_rows)
    assert_eq("sha256:" + @sha.hex(Bytes::from_array(bytes)), expected_content)
  } else {
    assert_eq(
      @utf8.decode(Bytes::from_array(bytes)),
      retained_effect_expected_rows(provider),
    )
  }
  assert_true(reader.finish().unwrap())
  assert_true(owner.close())
  assert_true(owner.close())
  assert_true(owner.effect_computation(journal) is None)
  if captured_effect_owner is Some(computation) {
    assert_true(computation.effect_materials_for_capture() is None)
  }
  let file_root = @filesystem.open_root(root_path).unwrap()
  assert_false(file_root.verify_generation("output-" + occurrence, generation))
  assert_true(run() is Err(_))
  assert_eq(entries.val, 1)
  let (_, _, cleanup, _, _) = @remote.dispatch_record_state(
    journal.require(dispatch).unwrap(),
  )
  assert_true(cleanup is @remote.CleanupReleased)
  if effect_materials is Some(_) {
    // Borrow return is not receiver cleanup. Its independent owner must
    // confirm reclamation before the receiver reservation is returned.
    assert_eq(
      destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
      destination_bytes,
    )
    assert_true(handoff.reclaim().unwrap())
    assert_false(handoff.reclaim().unwrap())
  }
  // The exact durable file was verified above before input retirement; its
  // reader has now finished and formal output cleanup is independently done.
  assert_eq(
    destination_journal.destination_capacity_usage().unwrap().reserved_bytes,
    0L,
  )
  assert_true(journal.close())
  assert_true(bundles.close().unwrap())
}

///|
/// Both attempts use the same reopened completion and reserved intent. A
/// different Result definition cannot use that intent even with the same Run.
fn assert_resident_recorded_output_result(
  journal : @dispatch_journal.Journal,
  site : @site.ExecutionSite,
  executed : @resident.ResidentExecuted,
  recorded : @publication.RecordedRunPublication,
  wrong_result : @publication.RecordedRunPublication,
  delegation : @resident_protocol.ResidentSiteDelegation,
  attempt : String,
  at : String,
  receiver_journal : @journal.Journal,
) -> Unit raise {
  let request = executed.request
  let original_result = @publication.recorded_run_publication_result_cid(
    recorded,
  )
  assert_true(
    @publication.recorded_run_publication_result_cid(wrong_result) !=
    original_result,
  )
  let intent = @remote.prepare_remote_output_intent(request, {
    store_authority_cid: retained_compute_cid("a"),
    publication_attempt_cid: retained_compute_cid("b"),
    result_definition_cid: original_result,
    ordering_evidence_cid: retained_compute_cid("c"),
    coordinator_authority: delegation.coordinator_authority,
    transfer_attempt: "original-recorded-output",
    transfer_route: @transfer.DirectStream,
    destination_site_key: "direct-destination",
    destination_site_generation: 1,
    transfer_max_bytes: 1048576L,
    transfer_expires_unix_ms: 4102444800000L,
    source_grant_cid: delegation.grant_cid,
    destination_grant_cid: retained_compute_cid("d"),
    route_capability_cid: retained_compute_cid("e"),
    transfer_origin: "https://destination.invalid",
  }).unwrap()
  let wire = @remote.remote_poll_output_json(request, intent).unwrap()
  let output = @remote.admit_remote_poll_output_json(wire).unwrap()
  let plan = @resident.plan_resident_output(
    executed,
    journal,
    delegation.coordinator_authority,
    delegation.site_key,
    @site.site_generation(site),
    output,
  ).unwrap()
  let payload = @remote.remote_output_plan_payload_request(plan)
  let payload_key = @payload.publication_payload_request_identity(payload)
  let payload_wire = @payload.publication_payload_request_json(payload).unwrap()
  let fields : Map[String, Json] = {
    "attempt": Json::string(attempt),
    "dispatch_request_cid": Json::string(
      @remote.dispatch_request_identity(request),
    ),
    "payload_request": Json::string(payload_wire),
    "version": Json::string("actql-resident-output-intent/0.1"),
  }
  journal.reserve_output_report(output).unwrap()
  journal
  .retain_output_intent(payload_key, Json::object(fields).stringify())
  .unwrap()
  let key = @remote.remote_output_intent_identity(intent)
  let prepare = (evidence : @publication.RecordedRunPublication) => {
    @resident.prepare_resident_recorded_output(
      journal,
      site,
      evidence,
      delegation,
      attempt,
      key,
      () => at,
      () => true,
    )
  }
  let revision = @remote.dispatch_record_revision(
    journal.require(request).unwrap(),
  )
  let pending = journal.pending_output_intents().unwrap()
  assert_eq(pending.length(), 1)
  let usage = @site.site_status(site)
  let receiver_usage = receiver_journal.destination_capacity_usage().unwrap()
  assert_true(prepare(recorded) is Ok(_))
  assert_true(
    prepare(wrong_result)
    is Err(@resident.Protocol(@remote.DispatchIdentityMismatch)),
  )
  assert_true(prepare(recorded) is Ok(_))
  let reserved = journal.reserved_output(request, key).unwrap().unwrap()
  assert_eq(
    @remote.remote_poll_output_json(
      request,
      @remote.remote_poll_output_intent(reserved),
    ).unwrap(),
    wire,
  )
  assert_eq(journal.pending_output_intents().unwrap(), pending)
  assert_eq(
    @remote.dispatch_record_revision(journal.require(request).unwrap()),
    revision,
  )
  assert_eq(@site.site_status(site), usage)
  let after = receiver_journal.destination_capacity_usage().unwrap()
  assert_eq(after.reserved_bytes, receiver_usage.reserved_bytes)
  assert_eq(after.reserved_objects, receiver_usage.reserved_objects)
  journal.complete_output_intent(payload_key).unwrap()
}
