///|
struct RetainedCleanupFixture {
  materials : ClientRunMaterials
  edge : ClientRetainedInputEdge
  binding : @remote.RemoteInputBinding
  producer : @remote.DispatchRecord
  producer_evidence : @remote.RemoteExecutionEvidence
  producer_subject : @remote.RemoteManagedOutputSubject
  consumer : @remote.DispatchRecord
  consumer_evidence : @remote.RemoteExecutionEvidence
  consumer_subject : @remote.RemoteManagedOutputSubject
  measurement : @remote.RemoteManagedOutputMeasurement
  transfer : @transfer.RemoteTransferRequest
  transfer_record : @transfer.RemoteTransferRecord
  receipt : @transfer.RemoteTransferDestinationReceipt
}

///|
fn retained_cleanup_fixture(
  route~ : @transfer.RemoteTransferRoute = @transfer.DirectStream,
  destination_use_id~ : String = "direct-destination",
  authority~ : String = "authority-a",
  destination~ : ClientRetainedInputDestination? = None,
  document~ : String = retained_input_program,
) -> RetainedCleanupFixture raise {
  let (prepared, compilation, admission, definition) = retained_input_run(
    "cleanup-run",
    document~,
  )
  let edge = prepare_client_retained_input_edge(
    prepared, compilation, admission, definition, 1, 0,
  ).unwrap()
  let ports = client_retained_input_edge_projection(edge)
  let measurement = @remote.prepare_remote_managed_output_measurement(
    1,
    0,
    0,
    0,
    [1],
    [1],
    [1],
    [1],
    [0],
    [10],
  ).unwrap()
  let manifest = @cleanup_manifest.admit(
    "actql-managed-physical-manifest/0.1",
    client_retained_input_edge_schema_cid(edge),
    retained_input_cid("7"),
    retained_input_cid("8"),
    1,
    [retained_input_cid("9")],
    [8L],
    [1],
    4,
    4096,
    8L,
  ).unwrap()
  let (record, evidence, subject) = retained_input_completed(
    ports[0],
    ports[1],
    1,
    1,
    client_retained_input_edge_schema_cid(edge),
    measurement_cid=@remote.remote_managed_output_measurement_cid(measurement),
    manifest_cid=@cleanup_manifest.manifest_cid(manifest),
    authority~,
  )
  let producer = prepare_client_retained_input_producer(
    edge, record, evidence, subject,
  ).unwrap()
  let facts = @remote.remote_managed_output_subject_projection(subject)
  let target_site = destination.map(value => value.site_key).unwrap_or("site-a")
  let target_generation = destination
    .map(value => value.site_generation)
    .unwrap_or(1)
  let request = @transfer.prepare_request(
    authority,
    "cleanup-transfer",
    route,
    "site-a",
    1,
    target_site,
    target_generation,
    facts[1],
    manifest,
    8L,
    4102444800000L,
    retained_input_cid("a"),
    retained_input_cid("b"),
    retained_input_cid("c"),
  ).unwrap()
  let transfer_record = @transfer.open_record(request)
  @transfer.commit_transition(
    @transfer.prepare_start(transfer_record).unwrap(),
    true,
  ).unwrap()
  |> ignore
  @transfer.commit_transition(
    @transfer.prepare_source_settled(
      transfer_record,
      true,
      route == @transfer.TransferStore,
    ).unwrap(),
    true,
  ).unwrap()
  |> ignore
  @transfer.commit_transition(
    @transfer.prepare_destination_commit(transfer_record).unwrap(),
    true,
  ).unwrap()
  |> ignore
  let receipt = @transfer.prepare_destination_receipt(
    request, "receiver-original",
  ).unwrap()
  let current = install_client_retained_input_owner_current(
    (key, generation, bundle) => {
      (
        key == "site-a" &&
        generation == "1" &&
        bundle == retained_input_cid("a")
      ) ||
      (
        key == target_site &&
        generation == target_generation.to_string() &&
        bundle ==
        destination
        .map(value => value.runtime_bundle_cid)
        .unwrap_or(retained_input_cid("a"))
      )
    },
    () => authority,
    () => 1791200000000L,
    (_, _) => true,
    destination~,
  )
  let input = prepare_client_retained_task_input(
    producer, transfer_record, receipt, destination_use_id, current, 100000,
  ).unwrap()
  let binding = client_retained_task_input_binding(input)
  let (consumer, consumer_evidence, consumer_subject) = retained_input_completed(
    ports[0],
    ports[5],
    1,
    target_generation,
    client_retained_input_edge_schema_cid(edge),
    measurement_cid=@remote.remote_managed_output_measurement_cid(measurement),
    input_binding_cid=@remote.remote_input_binding_cid(binding),
    authority~,
    site_key=target_site,
  )
  {
    materials: {
      prepared,
      compilation: Tasks(compilation),
      admission,
      run_definition: definition,
    },
    edge,
    binding,
    producer: record,
    producer_evidence: evidence,
    producer_subject: subject,
    consumer,
    consumer_evidence,
    consumer_subject,
    measurement,
    transfer: request,
    transfer_record,
    receipt,
  }
}

///|
fn retained_compute_placement_offer(
  bundle : String,
  site_key : String,
  site_generation : Int32,
  duration : Int64,
) -> ClientRemoteTaskPlacementOffer {
  let site = @site.create_site(
    site_key, site_generation, bundle, 4, 4, 1048576L, 1048576L,
  ).unwrap()
  retained_compute_placement_offer_at(site, duration)
}

///|
fn retained_compute_placement_offer_at(
  site : @site.ExecutionSite,
  duration : Int64,
) -> ClientRemoteTaskPlacementOffer {
  let site_key = @site.site_key(site)
  let site_generation = @site.site_generation(site)
  let bundle = @site.site_runtime_revision(site)
  let selection : ClientCapturedSiteRegistration = {
    destination: { site_key, site_generation, runtime_bundle_cid: bundle, },
    connector_registration: "local",
    connector_revision: "local/1",
    strategy_revision: "strategy/1",
    budget_cid: retained_input_cid("3"),
    evidence_issuer_capability_cid: retained_input_cid("4"),
    grant_cid: retained_input_cid("5"),
  }
  let result : ClientRemoteTaskPlacementOffer = {
    key: site_key,
    site: selection,
    capability: @remote.register_remote_execution_capability(
      site,
      bundle,
      "local",
      "local/1",
      "strategy/1",
      retained_input_cid("5"),
    ).unwrap(),
    issuer: @remote.register_remote_evidence_issuer(
      site,
      bundle,
      "local",
      "local/1",
      "strategy/1",
      @remote.remote_managed_output_evidence_kind(),
      retained_input_cid("4"),
    ).unwrap(),
    estimate: @strategy.SiteCandidateAccepted(duration),
  }
  result
}

///|
test "placement skips unadmitted registration before observing the Site" {
  let bundle = retained_input_cid("a")
  let admitted = retained_compute_placement_offer(bundle, "site-a", 7, 2L)
  let former = retained_compute_placement_offer(bundle, "site-a", 6, 1L)
  let wrong_role = {
    ..admitted,
    site: {
      ..admitted.site,
      evidence_issuer_capability_cid: retained_input_cid("7"),
    },
  }
  let observed : Array[Int32] = []
  let borrowed : Array[String] = []
  let (selected, original) = choose_client_captured_site(
    [former, wrong_role, admitted][:],
    (_, generation, _) => {
      observed.push(generation)
      true
    },
    offer => {
      borrowed.push(offer.evidence_issuer_capability_cid)
      Some(offer.grant_cid)
    },
    admit_registration=Some(offer => {
      offer.destination.site_generation == 7 &&
      offer.evidence_issuer_capability_cid == retained_input_cid("4")
    }),
  ).unwrap()
  assert_eq(selected.destination.site_generation, 7)
  assert_eq(original, retained_input_cid("5"))
  assert_eq(observed, [7])
  assert_eq(borrowed, [retained_input_cid("4")])
}

///|
test "placement excludes a faster Site whose runtime is no longer accepting" {
  let bundle = retained_input_cid("a")
  let fast_site = @site.create_site(
    "fast", 4, bundle, 4, 4, 1048576L, 1048576L,
  ).unwrap()
  let live_site = @site.create_site(
    "live", 2, bundle, 4, 4, 1048576L, 1048576L,
  ).unwrap()
  let fast = retained_compute_placement_offer_at(fast_site, 1L)
  let live = retained_compute_placement_offer_at(live_site, 5L)
  let current = (key, generation, runtime) => {
    let site = if key == "fast" { fast_site } else { live_site }
    @site.site_binding_current(site, generation, runtime, key=Some(key))
  }
  let borrowed : Array[String] = []
  let choose = () => {
    choose_client_captured_site([fast, live][:], current, site => {
      let key = site.destination.site_key
      borrowed.push(key)
      Some(key)
    }).map(pair => pair.1)
  }
  assert_eq(choose().unwrap(), "fast")
  borrowed.clear()
  @site.begin_site_teardown(fast_site)
  assert_eq(choose().unwrap(), "live")
  assert_eq(borrowed, ["live"])
  borrowed.clear()
  @site.revoke_site(live_site)
  assert_true(choose() is Err(NoEligibleRemoteSite))
  assert_true(borrowed.is_empty())
}

///|
test "captured dependent dispatch uses the live Transfer at its placed Site" {
  let authority = retained_input_cid("b")
  let bundle = retained_input_cid("a")
  let destination : ClientRetainedInputDestination = {
    site_key: "site-b",
    site_generation: 2,
    runtime_bundle_cid: bundle,
  }
  let final_result =
    #|],"results":{"answer":{"from":{"stage":"compute","result":"rows"}}}}
  let branch_and_results =
    #|,{"id":"second","inputs":{"input":{"result":{"stage":"acquire","result":"rows"}}},"steps":[{"filter":"id > 3","as":"filtered"},{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"compute","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  let document = retained_input_program.replace(
    old=final_result,
    new=branch_and_results,
  )
  let f = retained_cleanup_fixture(
    authority~,
    destination=Some(destination),
    document~,
  )
  let prepared = f.materials.prepared
  let obligations = @strategy.checked_process_task_managed_obligations(
    prepared_client_graph(prepared),
    1,
    1,
  ).unwrap()
  guard f.materials.compilation is Tasks(compilation) else {
    fail("retained fixture must have an original Task compilation")
  }
  let compiled = issue_client_task_compiled_run(
    prepared,
    compilation,
    retained_input_cid("a"),
    retained_input_cid("b"),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  // Keep the original Run Definition and compiler, with a non-sentinel
  // Submission intent as used by the adopted Host.
  let definition = issue_client_compiled_run_definition(
    compiled, "retained-scope", "cleanup-run", "2026-10-05T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = prepare_client_request_identity(
    prepared,
    authority,
    "captured-retained",
    retained_input_cid("d"),
  ).unwrap()
  let materials = issue_original_client_captured_task_run_materials(
    request,
    compiled,
    definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  let producer = prepare_client_retained_input_producer(
    f.edge,
    f.producer,
    f.producer_evidence,
    f.producer_subject,
  ).unwrap()
  let transfer = @transfer.remote_transfer_record_durable_json(
    f.transfer_record,
  ).unwrap()
  let current_transfer = Ref(transfer)
  let destination_live = Ref(true)
  let transfer_reads = Ref(0)
  let authorizations = Ref(0)
  let grant_current = Ref(true)
  let transfer_cid = @transfer.request_cid(f.transfer)
  let withdraw_during_authorization = Ref(false)
  let revoke_destination_during_authorization = Ref(false)
  let site_current = (key, generation, bundles) => {
    bundles == bundle &&
    (
      (key == "site-a" && generation == "1") ||
      (key == "site-b" && generation == "2" && destination_live.val)
    )
  }
  let receipt : ClientRetainedTransferReceipt = {
    read_record: () => {
      transfer_reads.val += 1
      current_transfer.val
    },
    wire: @transfer.destination_receipt_json(f.receipt).unwrap(),
    cid: @transfer.destination_receipt_cid(f.receipt),
    destination_use_id: "direct-destination",
  }
  let transfer_authority : ClientRetainedTransferAuthority = {
    site_current,
    now_unix_ms: () => 1791200000000L,
    authorized: (original_producer, original_transfer) => {
      authorizations.val += 1
      if !physical_equal(original_producer, producer) ||
        @transfer.request_cid(original_transfer) != transfer_cid ||
        !grant_current.val {
        return false
      }
      if withdraw_during_authorization.val {
        current_transfer.val = ""
      }
      if revoke_destination_during_authorization.val {
        destination_live.val = false
      }
      true
    },
    max_chunks: 4,
    max_manifest_bytes: 4096,
    max_referenced_bytes: 8L,
    max_binding_bytes: 100000,
  }
  let coordinator = @remote.create_coordinator_dispatch_journal(authority).unwrap()
  let offers = [
    retained_compute_placement_offer(bundle, "site-a", 1, 1L),
    retained_compute_placement_offer(bundle, "site-b", 2, 4L),
  ]
  let observed_offers : Array[String] = []
  let observe_adopted_site = fn(
    key : String,
    generation : Int32,
    bundles : String,
  ) {
    observed_offers.push(key)
    key == "site-b" && site_current(key, generation.to_string(), bundles)
  }
  let (wrong_destination, _) = plan_client_captured_site_placement(
    materials,
    1,
    offers[:],
    (_, _, _) => true,
    _ => Some(()),
  ).unwrap()
  assert_true(
    prepare_placed_client_site_dispatch(
      wrong_destination,
      coordinator,
      1,
      "foreign-destination",
      producer,
      receipt,
      destination,
      transfer_authority,
      () => authority,
    )
    is Err(RetainedInput(ForeignConsumer)),
  )
  let (placement, _) = plan_client_captured_site_placement(
    materials,
    1,
    offers[:],
    observe_adopted_site,
    _ => Some(()),
  ).unwrap()
  assert_true(placement.accepts_obligations(obligations))
  let source_obligations = @strategy.checked_process_task_managed_obligations(
    prepared_client_graph(prepared),
    0,
    1,
  ).unwrap()
  assert_false(placement.accepts_obligations(source_obligations))
  let producer_site = offers[0].site
  let producer_fixture = retained_coordinator_fixture(placement.edge)
  assert_true(placement.edge.matches_producer(producer_fixture.request))
  let foreign = @remote.create_coordinator_dispatch_journal(
    retained_input_cid("c"),
  ).unwrap()
  assert_true(
    placement.prepare_producer_dispatch(foreign, producer_site, 1)
    is Err(Delivery(@remote.ForeignCoordinator)),
  )
  let file_producer = placement
    .prepare_producer_dispatch(coordinator, producer_site, 1)
    .unwrap()
  let (sibling, _) = plan_client_captured_site_placement(
    materials,
    2,
    offers[:],
    (_, _, _) => true,
    _ => Some(()),
  ).unwrap()
  assert_true(sibling.edge.consumer.node_id != placement.edge.consumer.node_id)
  let same_producer = sibling
    .prepare_producer_dispatch(coordinator, producer_site, 1)
    .unwrap()
  assert_eq(file_producer.wire, same_producer.wire)
  let producer_poll = @remote.admit_remote_poll_dispatch_json(
    file_producer.wire,
  ).unwrap()
  let producer_request = @remote.remote_poll_dispatch_request(producer_poll)
  assert_true(placement.edge.matches_producer(producer_request))
  assert_eq(
    @remote.dispatch_request_obligations_cid(producer_request),
    checked_placed_client_task_obligations_cid(prepared, 0).unwrap(),
  )
  assert_false(
    @remote.dispatch_request_obligations_cid(producer_request) ==
    checked_placed_client_task_obligations_cid(prepared, 1).unwrap(),
  )
  assert_eq(file_producer.destination.site_key, "site-a")
  assert_eq(file_producer.destination.site_generation, 1)
  assert_eq(
    @remote.remote_input_binding_cid(
      @remote.remote_poll_dispatch_input_binding(producer_poll),
    ),
    @remote.remote_input_binding_cid(
      prepare_client_acquisition_task_input(prepared, 0).unwrap().binding,
    ),
  )
  let producer_reads = Ref(0)
  let producer_current = Ref(true)
  let read_producer = () => {
    producer_reads.val += 1
    if producer_current.val {
      Some(producer_fixture.record)
    } else {
      None
    }
  }
  let borrow_producer = () => {
    placement.prepare_retained_producer(
      producer_fixture.request,
      producer_fixture.evidence,
      producer_fixture.subject,
      producer_fixture.measurement,
      producer_fixture.record,
      read_producer,
    )
  }
  assert_true(borrow_producer() is Err(ProducerUnavailable))
  ignore(retained_coordinator_complete(producer_fixture))
  let accepted_producer = borrow_producer().unwrap()
  assert_eq(producer_reads.val, 0)
  assert_true(client_retained_input_producer_available(accepted_producer))
  producer_current.val = false
  assert_false(client_retained_input_producer_available(accepted_producer))
  assert_eq(producer_reads.val, 2)
  let placed = placement.destination()
  assert_eq(
    (placed.site_key, placed.site_generation, placed.runtime_bundle_cid),
    (
      destination.site_key,
      destination.site_generation,
      destination.runtime_bundle_cid,
    ),
  )
  let issue = (authorize_route : (@transfer.RemoteTransferRequest) -> Bool) => {
    prepare_placed_client_site_dispatch(
      placement,
      coordinator,
      1,
      "captured-consumer",
      producer,
      receipt,
      destination,
      transfer_authority,
      () => authority,
      authorize_route=Some(authorize_route),
    )
  }
  let before_rejection = authorizations.val
  assert_true(
    issue(_ => false) is Err(RetainedInput(Input(AuthorizationUnavailable))),
  )
  assert_eq(authorizations.val, before_rejection)
  grant_current.val = false
  assert_true(
    issue(_ => true) is Err(RetainedInput(Input(AuthorizationUnavailable))),
  )
  assert_eq(authorizations.val, before_rejection + 1)
  grant_current.val = true
  let reads_at_placement = transfer_reads.val
  let grants_at_placement = authorizations.val
  let (issued, handoff) = issue(_ => true).unwrap()
  let original_obligations = @remote.dispatch_request_obligations_cid(
    @remote.coordinator_dispatch_admission_request(issued.admission),
  )
  assert_eq(
    original_obligations,
    checked_placed_client_task_obligations_cid(prepared, 1).unwrap(),
  )
  assert_eq(
    original_obligations, "sha256:f17fd6ea5adc7cc03a4f23a699ee70df21bd88becb14518ae02244bee1be4524",
  )
  assert_false(
    original_obligations ==
    checked_placed_client_task_obligations_cid(prepared, 0).unwrap(),
  )
  assert_eq(transfer_reads.val, reads_at_placement + 2)
  assert_eq(authorizations.val, grants_at_placement + 1)
  assert_eq(observed_offers, ["site-a", "site-b"])
  let poll = @remote.admit_remote_poll_dispatch_json(issued.wire).unwrap()
  assert_false(
    placement.edge.matches_producer(@remote.remote_poll_dispatch_request(poll)),
  )
  let scope = @remote.dispatch_request_execution_scope(
    @remote.remote_poll_dispatch_request(poll),
  )
  assert_eq((scope[0], scope[1], scope[2]), ("site-b", "2", bundle))
  assert_eq(
    @remote.remote_input_binding_cid(
      @remote.remote_poll_dispatch_input_binding(poll),
    ),
    @remote.remote_input_binding_cid(f.binding),
  )
  destination_live.val = false
  assert_true(
    issue(_ => true) is Err(RetainedInput(Input(StaleSiteGeneration))),
  )
  assert_eq(observed_offers, ["site-a", "site-b"])
  destination_live.val = true
  current_transfer.val = ""
  assert_true(issue(_ => true) is Err(RetainedInput(Input(ForeignTransfer))))
  let foreign = retained_cleanup_fixture(
    authority=retained_input_cid("f"),
    destination=Some(destination),
  )
  current_transfer.val = @transfer.remote_transfer_record_durable_json(
    foreign.transfer_record,
  ).unwrap()
  assert_true(issue(_ => true) is Err(RetainedInput(Input(ForeignTransfer))))
  current_transfer.val = @transfer.remote_transfer_record_durable_json(
    @transfer.open_record(f.transfer),
  ).unwrap()
  assert_true(
    issue(_ => true) is Err(RetainedInput(Input(TransferNotCommitted))),
  )
  current_transfer.val = transfer
  let reads_before_revocation = transfer_reads.val
  revoke_destination_during_authorization.val = true
  assert_true(
    issue(_ => true) is Err(RetainedInput(Input(StaleSiteGeneration))),
  )
  assert_eq(transfer_reads.val, reads_before_revocation + 1)
  revoke_destination_during_authorization.val = false
  destination_live.val = true
  let grants_before_withdrawal = authorizations.val
  withdraw_during_authorization.val = true
  assert_true(issue(_ => true) is Err(RetainedInput(Input(ForeignTransfer))))
  assert_eq(transfer_reads.val, reads_before_revocation + 3)
  assert_eq(authorizations.val, grants_before_withdrawal + 1)

  let (_, record) = @remote.commit_coordinator_dispatch_intent(
    issued.admission,
    true,
  ).unwrap()
  assert_true(
    handoff.admit_current_consumer(poll, record, "site-b", 2)
    is Err(AuthorizationUnavailable),
  )
  @remote.commit_coordinator_dispatch_transition(
    @remote.prepare_coordinator_site_observation(
      record,
      0,
      0,
      0,
      0,
      false,
      false,
      None,
    ).unwrap(),
    true,
  ).unwrap()
  assert_true(
    handoff.admit_current_consumer(poll, record, "site-b", 2) is Ok(_),
  )
  assert_true(
    handoff.admit_current_consumer(poll, record, "site-b", 1)
    is Err(InvalidBinding),
  )
  assert_true(
    handoff.admit_current_consumer(poll, record, "site-a", 1)
    is Err(InvalidBinding),
  )
  assert_eq(transfer_reads.val, reads_before_revocation + 3)
  assert_eq(authorizations.val, grants_before_withdrawal + 1)
}

///|
test "unplaced retained dispatch keeps the producer's exact runtime bundle" {
  let authority = retained_input_cid("c")
  let f = retained_cleanup_fixture(authority~)
  let run = f.materials
  guard run.compilation is Tasks(compilation) else {
    fail("fixture must have an original task compilation")
  }
  let caller = prepare_source_free_client_request_identity(
    run.prepared,
    authority,
    "original-receiver",
  ).unwrap()
  let producer = prepare_client_retained_input_producer(
    f.edge,
    f.producer,
    f.producer_evidence,
    f.producer_subject,
  ).unwrap()
  let checked_bundles : Array[String] = []
  let current = install_client_retained_input_owner_current(
    (_, _, bundle) => {
      checked_bundles.push(bundle)
      true
    },
    () => authority,
    () => 1791200000000L,
    (_, _) => true,
  )
  let input = prepare_client_retained_task_input(
    producer,
    f.transfer_record,
    f.receipt,
    "direct-destination",
    current,
    100000,
  ).unwrap()
  let bundle = retained_input_cid("a")
  let selection : ClientValuesSiteSelection = {
    site_key: "site-a",
    site_generation: 1,
    runtime_bundle_cid: bundle,
    connector_registration: "local",
    connector_revision: "local/1",
    strategy_revision: "strategy/1",
    obligations_cid: retained_input_cid("2"),
    budget_cid: retained_input_cid("3"),
    evidence_issuer_capability_cid: retained_input_cid("4"),
    grant_cid: retained_input_cid("5"),
  }
  let issue = selected => {
    prepare_client_retained_task_dispatch(
      run.prepared,
      compilation,
      run.admission,
      run.run_definition,
      caller,
      1,
      1,
      "checked-receiver",
      selected,
      input,
      current,
    )
  }
  assert_true(issue(selection) is Ok(_))
  assert_true(
    issue({ ..selection, runtime_bundle_cid: retained_input_cid("f"), })
    is Err(ForeignConsumer),
  )
  assert_eq(checked_bundles, [bundle, bundle])
}

///|
fn retained_cleanup_admit(
  f : RetainedCleanupFixture,
  max_binding_bytes~ : Int32 = 100000,
) -> Result[ClientRetainedInputCleanup, ClientRetainedTaskInputIssue] {
  prepare_client_retained_input_cleanup(
    f.binding,
    f.producer,
    f.producer_evidence,
    f.producer_subject,
    f.measurement,
    f.consumer,
    f.consumer_evidence,
    f.consumer_subject,
    f.measurement,
    max_binding_bytes,
    4,
    4096,
    8L,
  )
}

///|
test "retained cleanup restores the exact completed receiver without current execution authority" {
  let f = retained_cleanup_fixture()
  assert_true(
    @remote.restore_remote_runtime_completed_custody(
      f.producer,
      f.producer_evidence,
      f.producer_subject,
      f.measurement,
    )
    is Ok(_),
  )
  assert_true(
    @remote.restore_remote_runtime_completed_custody(
      f.consumer,
      f.consumer_evidence,
      f.consumer_subject,
      f.measurement,
    )
    is Ok(_),
  )
  let value = match retained_cleanup_admit(f) {
    Ok(value) => value
    Err(ProducerUnavailable) => fail("completed custody refused")
    Err(ForeignTransfer) => fail("original transfer refused")
    Err(InvalidBinding) => fail("original binding refused")
    Err(_) => fail("unexpected cleanup refusal")
  }
  assert_eq(
    @transfer.request_cid(client_retained_input_cleanup_transfer(value)),
    @transfer.request_cid(f.transfer),
  )
  assert_eq(
    client_retained_input_cleanup_receipt_cid(value),
    @transfer.destination_receipt_cid(f.receipt),
  )
  assert_eq(
    client_retained_input_cleanup_reader_id(value),
    @remote.dispatch_request_identity(
      @remote.dispatch_record_request(f.consumer),
    ),
  )
  // This value is an address for the physical cleanup Owner, not proof of stop,
  // borrow return, receiver reclamation, capacity return or formal release.
  assert_false(@remote.remote_runtime_record_released(f.consumer))
}

///|
test "retained cleanup refuses substituted producer attempt generation or binding" {
  let f = retained_cleanup_fixture()
  let (run, task) = @remote.dispatch_request_task_scope(
    @remote.dispatch_record_request(f.producer),
  )
  for
    (foreign_run, attempt, generation) in [
      (retained_input_cid("f"), 1, 1),
      (run, 2, 1),
      (run, 1, 2),
    ] {
    let (producer, producer_evidence, producer_subject) = retained_input_completed(
      foreign_run,
      task,
      attempt,
      generation,
      @remote.remote_managed_output_subject_projection(f.producer_subject)[4],
      measurement_cid=@remote.remote_managed_output_measurement_cid(
        f.measurement,
      ),
    )
    assert_true(
      retained_cleanup_admit({
        ..f,
        producer,
        producer_evidence,
        producer_subject,
      })
      is Err(_),
    )
  }
  let binding = @remote.prepare_remote_input_binding("{}", 100000).unwrap()
  assert_true(retained_cleanup_admit({ ..f, binding, }) is Err(InvalidBinding))
}

///|
test "retained cleanup refuses unconfirmed completion measurement" {
  let f = retained_cleanup_fixture()
  let measurement = @remote.prepare_remote_managed_output_measurement(
    1,
    1,
    0,
    0,
    [1],
    [1],
    [1],
    [1],
    [0],
    [10],
  ).unwrap()
  assert_true(
    retained_cleanup_admit({ ..f, measurement, }) is Err(ProducerUnavailable),
  )
}

///|
test "retained cleanup keeps the same address after both task releases" {
  let f = retained_cleanup_fixture()
  let original = retained_cleanup_admit(f).unwrap()
  for record in [f.producer, f.consumer] {
    @remote.commit_dispatch_transition(
      @remote.prepare_begin_remote_release(record).unwrap(),
      true,
    ).unwrap()
    assert_true(retained_cleanup_admit(f) is Ok(_))
    @remote.commit_dispatch_transition(
      @remote.prepare_confirm_remote_release(record).unwrap(),
      true,
    ).unwrap()
  }
  let before = [
    @remote.dispatch_record_revision(f.producer),
    @remote.dispatch_record_revision(f.consumer),
  ]
  for _ in 0..<2 {
    let restored = retained_cleanup_admit(f).unwrap()
    assert_eq(
      @transfer.request_cid(client_retained_input_cleanup_transfer(restored)),
      @transfer.request_cid(client_retained_input_cleanup_transfer(original)),
    )
    assert_eq(
      client_retained_input_cleanup_receipt_cid(restored),
      client_retained_input_cleanup_receipt_cid(original),
    )
    assert_eq(
      client_retained_input_cleanup_reader_id(restored),
      client_retained_input_cleanup_reader_id(original),
    )
  }
  assert_eq(
    [
      @remote.dispatch_record_revision(f.producer),
      @remote.dispatch_record_revision(f.consumer),
    ],
    before,
  )
  assert_true(@remote.remote_runtime_record_released(f.producer))
  assert_true(@remote.remote_runtime_record_released(f.consumer))
}

///|
fn retained_cleanup_route(
  f : RetainedCleanupFixture,
) -> ClientRetainedTaskRoute {
  admit_client_retained_task_route(
    f.binding,
    f.edge,
    @remote.dispatch_record_request(f.consumer),
    100000,
    4,
    4096,
    8L,
  ).unwrap()
}

///|
fn retained_cleanup_address(
  f : RetainedCleanupFixture,
  route : ClientRetainedTaskRoute,
  consumer : @remote.DispatchRecord,
) -> Result[ClientRetainedInputCleanup, ClientRetainedTaskInputIssue] {
  prepare_client_retained_input_cleanup_for_route(
    route,
    f.producer,
    f.producer_evidence,
    f.producer_subject,
    f.measurement,
    consumer,
  )
}

///|
/// Protocol records only. These fixtures do not prove Native physical stop,
/// reader return, capacity release, or successful Source/Compute execution.
fn retained_cleanup_accepted(
  request : @remote.DispatchRequest,
) -> @remote.DispatchRecord {
  let site = @site.create_site(
    "site-a",
    1,
    retained_input_cid("a"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  let journal = @remote.create_site_dispatch_journal(
    site, "actql-remote-site/0.1",
  ).unwrap()
  @remote.commit_dispatch_acceptance(
    @remote.prepare_dispatch_acceptance(journal, request).unwrap(),
    true,
  ).unwrap().1
}

///|
test "historical cleanup address survives consumer outcomes and release without changing records" {
  for outcome in ["accepted", "failed", "cancelled", "completed"] {
    let f = retained_cleanup_fixture()
    let route = retained_cleanup_route(f)
    let request = @remote.dispatch_record_request(f.consumer)
    let consumer = if outcome == "completed" {
      f.consumer
    } else {
      retained_cleanup_accepted(request)
    }
    if outcome == "failed" {
      @remote.commit_dispatch_transition(
        @remote.prepare_mark_execution_unknown(consumer).unwrap(),
        true,
      ).unwrap()
      @remote.commit_dispatch_transition(
        @remote.prepare_reconcile_failed_execution(consumer).unwrap(),
        true,
      ).unwrap()
    } else if outcome == "cancelled" {
      @remote.commit_dispatch_transition(
        @remote.prepare_confirm_execution_cancelled(consumer).unwrap(),
        true,
      ).unwrap()
    }
    let producer = prepare_client_retained_input_producer(
      f.edge,
      f.producer,
      f.producer_evidence,
      f.producer_subject,
    ).unwrap()
    @remote.commit_dispatch_transition(
      @remote.prepare_begin_remote_release(f.producer).unwrap(),
      true,
    ).unwrap()
    // Historical address admission works while producer release is pending.
    assert_true(retained_cleanup_address(f, route, consumer) is Ok(_))
    assert_false(client_retained_input_producer_available(producer))
    @remote.commit_dispatch_transition(
      @remote.prepare_confirm_remote_release(f.producer).unwrap(),
      true,
    ).unwrap()
    assert_false(client_retained_input_producer_available(producer))
    assert_true(
      @remote.restore_remote_runtime_completed_custody(
        f.producer,
        f.producer_evidence,
        f.producer_subject,
        f.measurement,
      )
      is Err(_),
    )
    for phase in 0..<3 {
      if phase == 1 {
        @remote.commit_dispatch_transition(
          @remote.prepare_begin_remote_release(consumer).unwrap(),
          true,
        ).unwrap()
      } else if phase == 2 {
        @remote.commit_dispatch_transition(
          @remote.prepare_confirm_remote_release(consumer).unwrap(),
          true,
        ).unwrap()
      }
      let before_producer = @remote.dispatch_record_durable_json(f.producer).unwrap()
      let before_consumer = @remote.dispatch_record_durable_json(consumer).unwrap()
      for _ in 0..<2 {
        let address = retained_cleanup_address(f, route, consumer).unwrap()
        assert_eq(
          @transfer.request_cid(client_retained_input_cleanup_transfer(address)),
          @transfer.request_cid(f.transfer),
        )
        assert_eq(
          client_retained_input_cleanup_receipt_cid(address),
          @transfer.destination_receipt_cid(f.receipt),
        )
        assert_eq(
          client_retained_input_cleanup_reader_id(address),
          @remote.dispatch_request_identity(request),
        )
      }
      assert_eq(
        @remote.dispatch_record_durable_json(f.producer).unwrap(),
        before_producer,
      )
      assert_eq(
        @remote.dispatch_record_durable_json(consumer).unwrap(),
        before_consumer,
      )
    }
    // The completed-only constructor may recover its original cleanup after
    // release, but an accepted/failed/cancelled consumer is not completion.
    let completed_cleanup = retained_cleanup_admit({ ..f, consumer, })
    if outcome == "completed" {
      assert_true(completed_cleanup is Ok(_))
    } else {
      assert_true(completed_cleanup is Err(ProducerUnavailable))
    }
  }
}

///|
test "historical cleanup address requires original producer durable evidence and measurement" {
  let f = retained_cleanup_fixture()
  let route = retained_cleanup_route(f)
  let consumer = retained_cleanup_accepted(
    @remote.dispatch_record_request(f.consumer),
  )
  let unconfirmed = retained_cleanup_accepted(
    @remote.dispatch_record_request(f.producer),
  )
  assert_true(
    retained_cleanup_address({ ..f, producer: unconfirmed, }, route, consumer)
    is Err(ProducerUnavailable),
  )
  let changed = @remote.prepare_remote_managed_output_measurement(
    1,
    1,
    0,
    0,
    [1],
    [1],
    [1],
    [1],
    [0],
    [10],
  ).unwrap()
  assert_true(
    retained_cleanup_address({ ..f, measurement: changed, }, route, consumer)
    is Err(ProducerUnavailable),
  )
  let (run, task) = @remote.dispatch_request_task_scope(
    @remote.dispatch_record_request(f.producer),
  )
  let (replacement, evidence, subject) = retained_input_completed(
    run,
    task,
    1,
    1,
    client_retained_input_edge_schema_cid(f.edge),
    measurement_cid=@remote.remote_managed_output_measurement_cid(changed),
    manifest_cid=@transfer.request_manifest(f.transfer).manifest_cid,
  )
  // Same dispatch request, but another durable evidence tuple cannot replace
  // the history bound by the original accepted input body.
  assert_eq(
    @remote.dispatch_request_identity(
      @remote.dispatch_record_request(replacement),
    ),
    @remote.dispatch_request_identity(
      @remote.dispatch_record_request(f.producer),
    ),
  )
  assert_true(
    retained_cleanup_address({ ..f, producer: replacement, }, route, consumer)
    is Err(ProducerUnavailable),
  )
  assert_true(
    retained_cleanup_address(
      {
        ..f,
        producer: replacement,
        producer_evidence: evidence,
        producer_subject: subject,
        measurement: changed,
      },
      route,
      consumer,
    )
    is Err(InvalidBinding),
  )
}

///|
test "historical cleanup address refuses substituted consumer attempt run and accepted binding" {
  let f = retained_cleanup_fixture()
  let route = retained_cleanup_route(f)
  let (run, task) = @remote.dispatch_request_task_scope(
    @remote.dispatch_record_request(f.consumer),
  )
  let wrong_binding = @remote.prepare_remote_input_binding("{}", 100000).unwrap()
  for
    (selected_run, attempt, binding_cid) in [
      (run, 2, @remote.remote_input_binding_cid(f.binding)),
      (retained_input_cid("f"), 1, @remote.remote_input_binding_cid(f.binding)),
      (run, 1, @remote.remote_input_binding_cid(wrong_binding)),
    ] {
    let (consumer, _, _) = retained_input_completed(
      selected_run,
      task,
      attempt,
      1,
      client_retained_input_edge_schema_cid(f.edge),
      input_binding_cid=binding_cid,
    )
    assert_true(
      retained_cleanup_address(f, route, consumer) is Err(InvalidBinding),
    )
  }
  assert_true(
    retained_cleanup_address(f, route, f.producer) is Err(InvalidBinding),
  )
}

///|
test "cleanup route keeps checked edge admission across completed release" {
  let f = retained_cleanup_fixture()
  let altered = @remote.prepare_remote_input_binding(
    @remote.remote_input_binding_body(f.binding).replace(
      old="\"consumer_input_port\":\"input\"",
      new="\"consumer_input_port\":\"other\"",
    ),
    100000,
  ).unwrap()
  assert_false(
    @remote.remote_input_binding_cid(altered) ==
    @remote.remote_input_binding_cid(f.binding),
  )
  let (run, task) = @remote.dispatch_request_task_scope(
    @remote.dispatch_record_request(f.consumer),
  )
  let (consumer, _, _) = retained_input_completed(
    run,
    task,
    1,
    1,
    client_retained_input_edge_schema_cid(f.edge),
    input_binding_cid=@remote.remote_input_binding_cid(altered),
  )
  assert_true(
    admit_client_retained_task_route(
      altered,
      f.edge,
      @remote.dispatch_record_request(consumer),
      100000,
      4,
      4096,
      8L,
    )
    is Err(InvalidBinding),
  )
  assert_true(
    retained_cleanup_admit(f, max_binding_bytes=0) is Err(InvalidBinding),
  )
  @remote.commit_dispatch_transition(
    @remote.prepare_begin_remote_release(f.consumer).unwrap(),
    true,
  ).unwrap()
  let malformed = @remote.prepare_remote_input_binding("{}", 100000).unwrap()
  assert_true(
    retained_cleanup_admit({ ..f, binding: malformed, }, max_binding_bytes=0)
    is Err(InvalidBinding),
  )
}

///|
test "historical cleanup address preserves direct receiver profile restrictions" {
  for
    (selected_route, destination_use_id) in [
      (@transfer.TransferStore, "direct-destination"),
      (@transfer.DirectStream, "another-destination-use"),
    ] {
    let f = retained_cleanup_fixture(route=selected_route, destination_use_id~)
    let route = retained_cleanup_route(f)
    assert_true(
      retained_cleanup_address(f, route, f.consumer) is Err(ForeignTransfer),
    )
    assert_true(retained_cleanup_admit(f) is Err(ForeignTransfer))
  }
}

///|
fn retained_source_cleanup_admit(
  f : RetainedCleanupFixture,
) -> Result[ClientRetainedSourceCleanup, ClientRetainedTaskInputIssue] {
  prepare_client_retained_source_cleanup(
    f.materials,
    f.binding,
    f.producer,
    f.producer_evidence,
    f.producer_subject,
    f.measurement,
    f.consumer,
    f.consumer_evidence,
    f.consumer_subject,
    f.measurement,
    100000,
    4,
    4096,
    1024L,
  )
}

///|
test "retained source cleanup binds the sole checked consumer after release" {
  let f = retained_cleanup_fixture()
  let permit = retained_source_cleanup_admit(f).unwrap()
  let requests = client_retained_source_cleanup_requests(permit)
  assert_eq(
    @remote.dispatch_request_identity(requests.0),
    @remote.dispatch_request_identity(
      @remote.dispatch_record_request(f.producer),
    ),
  )
  for record in [f.producer, f.consumer] {
    @remote.commit_dispatch_transition(
      @remote.prepare_begin_remote_release(record).unwrap(),
      true,
    ).unwrap()
    @remote.commit_dispatch_transition(
      @remote.prepare_confirm_remote_release(record).unwrap(),
      true,
    ).unwrap()
  }
  let revisions = [
    @remote.dispatch_record_revision(f.producer),
    @remote.dispatch_record_revision(f.consumer),
  ]
  for _ in 0..<2 {
    verify_client_retained_source_cleanup_observation(
      permit,
      f.producer,
      f.producer_evidence,
      f.producer_subject,
      f.measurement,
      f.consumer,
      f.consumer_evidence,
      f.consumer_subject,
      f.measurement,
      100000,
      4,
      4096,
      1024L,
    ).unwrap()
  }
  assert_eq(
    [
      @remote.dispatch_record_revision(f.producer),
      @remote.dispatch_record_revision(f.consumer),
    ],
    revisions,
  )
  assert_false(@remote.remote_runtime_record_startable(f.producer))
  assert_false(@remote.remote_runtime_record_startable(f.consumer))
}

///|
test "retained source cleanup refuses a foreign Run and producer Result retention" {
  let f = retained_cleanup_fixture()
  let (prepared, compilation, admission, definition) = retained_input_run(
    "foreign-cleanup-run",
  )
  assert_true(
    retained_source_cleanup_admit({
      ..f,
      materials: {
        prepared,
        compilation: Tasks(compilation),
        admission,
        run_definition: definition,
      },
    })
    is Err(InvalidBinding),
  )
  let retained_producer_program = retained_input_program.replace(
    old="\"results\":{\"answer\":{\"from\":{\"stage\":\"compute\",\"result\":\"rows\"}}}",
    new="\"results\":{\"producer\":{\"from\":{\"stage\":\"acquire\",\"result\":\"rows\"}},\"answer\":{\"from\":{\"stage\":\"compute\",\"result\":\"rows\"}}}",
  )
  let prepared = multi_source_prepared(retained_producer_program)
  assert_eq(prepared_client_result_count(prepared), 2)
  assert_true(
    retained_source_cleanup_admit({
      ..f,
      materials: { ..f.materials, prepared, },
    })
    is Err(InvalidBinding),
  )
}

///|
test "retained source cleanup refuses a physical address with substituted logical edge" {
  let f = retained_cleanup_fixture()
  guard f.materials.compilation is Tasks(compilation) else {
    fail("task compilation required")
  }
  let edge = prepare_client_retained_input_edge(
    f.materials.prepared,
    compilation,
    f.materials.admission,
    f.materials.run_definition,
    1,
    0,
  ).unwrap()
  let body = @remote.remote_input_binding_body(f.binding).replace(
    old="\"consumer_logical_cid\":\"" + edge.consumer.logical_cid + "\"",
    new="\"consumer_logical_cid\":\"" + retained_input_cid("f") + "\"",
  )
  let binding = @remote.prepare_remote_input_binding(body, 100000).unwrap()
  assert_false(
    @remote.remote_input_binding_cid(binding) ==
    @remote.remote_input_binding_cid(f.binding),
  )
  let ports = client_retained_input_edge_projection(edge)
  let (consumer, consumer_evidence, consumer_subject) = retained_input_completed(
    ports[0],
    ports[5],
    1,
    1,
    client_retained_input_edge_schema_cid(edge),
    measurement_cid=@remote.remote_managed_output_measurement_cid(f.measurement),
    input_binding_cid=@remote.remote_input_binding_cid(binding),
  )
  let changed = { ..f, binding, consumer, consumer_evidence, consumer_subject, }
  assert_true(retained_cleanup_admit(changed) is Ok(_))
  assert_true(retained_source_cleanup_admit(changed) is Err(InvalidBinding))
}
///|
test "placement observes current Resident admission before borrowing a Site" {
  let bundle = retained_input_cid("a")
  let fast = retained_compute_placement_offer(bundle, "site-a", 4, 1L)
  let slow = retained_compute_placement_offer(bundle, "site-b", 4, 10L)
  let slow = {
    ..slow,
    estimate: @strategy.SiteCandidateEstimated(
      @strategy.RESIDENT_NATIVE_COMPUTE_FIXED_MS,
      @strategy.DefaultSiteComputeEstimate,
    ),
  }
  let authority = "coordinator"
  let stale_scope = {
    ..fast.site.site_admission_scope(authority),
    site_generation: 3,
  }
  let old_query = @remote.prepare_remote_site_admission_query(
    stale_scope, "fast", 100L,
  ).unwrap()
  let old_reply = @remote.remote_site_admission_observation_json(
    old_query, true,
  ).unwrap()
  let fast_query = @remote.prepare_remote_site_admission_query(
    fast.site.site_admission_scope(authority),
    "fast",
    100L,
  ).unwrap()
  let slow_query = @remote.prepare_remote_site_admission_query(
    slow.site.site_admission_scope(authority),
    "slow",
    100L,
  ).unwrap()
  let yes_slow = @remote.remote_site_admission_observation_json(
    slow_query, true,
  ).unwrap()
  let loaned : Array[String] = []
  let select = (now, fast_reply) => {
    choose_client_captured_site(
      [fast, slow][:],
      (_, _, _) => true,
      site => {
        loaned.push(site.destination.site_key)
        Some(())
      },
      admit_registration=Some(site => {
        let (query, reply) = if site.destination.site_key == "site-a" {
          (fast_query, fast_reply)
        } else {
          (slow_query, yes_slow)
        }
        @remote.remote_site_admission_query_matches(
          query,
          site.site_admission_scope(authority),
          now,
        ) &&
        @remote.admit_remote_site_admission_observation_json(query, reply, now) ==
        Ok(true)
      }),
    )
  }
  assert_eq(select(99L, old_reply).unwrap().0.destination.site_key, "site-b")
  assert_eq(loaned, ["site-b"])
  loaned.clear()
  assert_true(select(100L, old_reply) is Err(NoEligibleRemoteSite))
  assert_true(loaned.is_empty())
}
