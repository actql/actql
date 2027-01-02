///|
let installed_query_tasks_document : String =
  #|{"version":"actql/0.1","id":"same-original-query-join","stages":[{"id":"left","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"right","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"joined","inputs":{"left":{"result":{"stage":"left","result":"rows"}},"right":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"max_output_rows":4},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"rows":{"from":{"stage":"joined","result":"rows"}}}}

///|
test "File Request keeps selected Query routes and treats invalid protocols as terminal" {
  let protocols = (
    original_row_query_contract_fixture, original_row_evidence_contract_fixture,
  )
  for (query, evidence) in [protocols, ("{}", "{}")] {
    let (parent, input, prepared, request) = request_whole_source_fixture(
      text=installed_query_tasks_document,
    )
    let ({ direct, .. }, reads) = reserve_request_file_source_inputs(
      parent, input, request,
    ).unwrap()
    assert_true(
      reads.length() == 2 &&
      reads.all(read => read is @sourceviews.QueryRoute(_)),
    )
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_count(direct),
      2,
    )
    assert_true(
      @publication_host.client_direct_acquisition_occurrences_match_program(
        direct, prepared,
      ),
    )
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_at(direct, 0),
      Some((0, 0, 0)),
    )
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_at(direct, 1),
      Some((1, 0, 1)),
    )
    if query == protocols.0 {
      let (_, original) = admit_request_query_acquisition_contracts_for_original(
        parent,
        input,
        prepared,
        direct,
        reads[:],
        query,
        evidence,
      )
      assert_true(physical_equal(direct, original))
    } else {
      let entered = Ref(false)
      let result : Result[Unit, ClientRequestNativeFileSourceIssue] = collect_request_native_query_capture_inputs(
        parent,
        input,
        prepared,
        direct,
        reads[:],
        query,
        evidence,
        _ => {
          entered.val = true
          Ok(((), []))
        },
        issue => issue,
      )
      assert_true(
        result is Err(NativeFileQueryContracts(ModelSource(InvalidContracts))),
      )
      assert_false(entered.val)
    }
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
fn checked_query_reads_for_test(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
) -> Array[@sourceviews.SourceAcquisitionRoute] raise ClientRequestProgramPlanIssue {
  let reads = []
  for
    index in 0..<@publication_host.client_direct_acquisition_occurrence_count(
      direct,
    ) {
    reads.push(
      select_request_source_input_at(
        prepared,
        direct,
        index,
        CheckedRoute,
        None,
        _ => (),
      ),
    )
  }
  reads
}

///|
fn[I] admit_test_query_contracts(
  owner : ClientRequestPreparation[I],
  input : I,
  query : String,
  evidence : String,
) -> (
  @planning.QueryEvidenceContracts,
  @publication_host.ClientDirectAcquisitionOccurrences,
) raise ClientRequestProgramPlanIssue {
  let prepared = owner.compiled_program.unwrap()
  let direct = installed_direct_occurrences_owned(Pure(prepared)).unwrap()
  let reads = checked_query_reads_for_test(prepared, direct)
  admit_request_query_acquisition_contracts_for_original(
    owner,
    input,
    prepared,
    direct,
    reads[:],
    query,
    evidence,
  )
}

///|
// Actual Request/check/Query acquisitions and managed RowRun originals. The
// existing explicit component admission is not a physical Native/Account grant.
priv struct InstalledQueryTasksFixture {
  parent : ClientRequestPreparation[Array[Int32]]
  owner : ClientInstalledManagedRun
  plan : ClientInstalledManagedCapturePlan
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue]
  captures : Array[@row_source_host.RowSourceCapture]
  acquire : (
    Int32,
    (
      ClientInstalledPendingSourceSlot,
      ClientInstalledManagedRun,
      @resources.Ledger,
    )?,
  ) -> @row_source_host.RowSourceCapture raise
  refuse_page : (
    ClientInstalledPendingSourceSlot,
    ClientInstalledManagedRun,
    @resources.Ledger,
    Bytes,
  ) -> Unit raise
  controls : @resources.CapacityReservation
  ledger : @resources.Ledger
  verify_hooks : Array[Ref[(() -> Unit)?]]
  provider_pages : Array[Ref[Bytes?]]
}

///|
fn installed_query_tasks_fixture(
  document~ : String = installed_query_tasks_document,
  declared~ : @row_source_host.RowDeclaration? = None,
  request_protocols~ : Bool = false,
  original_filter~ : Bool = false,
  retained_provider~ : Bool = false,
  compiled_body~ : Bool = false,
  pending~ : Bool = false,
  query_rows~ : Array[String]? = None,
  installed_input~ : @row_source_host.RowInputLimits? = None,
  file_query_page~ : @row_source_host.RowPageLimits? = None,
) -> InstalledQueryTasksFixture raise {
  let declaration = if original_filter {
    installed_usage_table_declaration()
  } else {
    declared.unwrap_or_else(pure_provider_declaration)
  }
  let environment = pure_provider_environment(
    declaration,
    numeric_profile_cid=if original_filter {
      Some(
        "sha256:d771391b2e4f3e52a3cf48810571a09c6c272df64fbb77c245dfabcf456be5df",
      )
    } else {
      None
    },
  )
  let (parent, prepared, input) = if original_filter {
    let view = declaration.views[0]
    let wire : Json = {
      "environmentCid": Json::string(
        @checked.checking_environment_cid(environment),
      ),
      "aliases": [
        {
          "name": "snowflake.usage_30d",
          "sourceRef": Json::string(view.source_ref),
          "sourceViewContractCid": Json::string(view.view_cid),
          "schemaContractCid": Json::string(view.carrier_schema_cid),
        },
      ],
    }
    let publication = @source_publication.prepare_published_query_environment(
      environment,
      wire.stringify(),
    ).unwrap()
    let captured : Json = {
      "format": "sql",
      "text": "SELECT account_id, trend FROM snowflake.usage_30d WHERE trend = 'down'",
    }
    let captured = captured.stringify()
    let (parent, input) = native_driver_parent(captured)
    assert_true(
      prepare_request_native_source_computation(
        parent,
        input,
        request_native_test_value(captured),
        native_json_reader,
        environment,
        publication,
        [],
        @publication_host.client_standard_program_preparation_limits(),
        @publication_host.client_standard_effect_computation_limits(),
      )
      is Pure,
    )
    (parent, parent.compiled_program.unwrap(), input)
  } else {
    let (parent, child, _, input) = registration_parent_fixture(
      text=document,
      environment=Some(environment),
    )
    guard finish_program_check_preparation(child) is @checked.Checked(_) else {
      fail("original Query fixture must check")
    }
    let prepared = compile_program_check_preparation(
      child,
      @publication_host.client_standard_program_preparation_limits(),
    )
    assert_true(
      physical_equal(
        continue_request_program_preparation(parent, input).unwrap(),
        prepared,
      ),
    )
    (parent, prepared, input)
  }
  reserve_request_program_plan(parent, input).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "same-original-query-join",
  ).unwrap()
  let count = @publication_host.prepared_client_captured_prefix_count(prepared)
  let assets = @publication_host.client_local_product_assets()
  let (registry, values, fragment, ordered) = if original_filter {
    (assets.registry, assets.values, Some(assets.fragment), assets.ordered)
  } else {
    (
      source_query_original_registry,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
    )
  }
  let contracts = prepare_installed_sequence_contracts(
    registry, values, fragment, ordered,
  ).unwrap()
  let original_protocols = if request_protocols || original_filter {
    let (protocols, direct) = admit_test_query_contracts(
      parent, input, original_row_query_contract_fixture, original_row_evidence_contract_fixture,
    )
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_count(direct),
      count,
    )
    assert_true(
      @publication_host.client_direct_acquisition_occurrences_match_program(
        direct, prepared,
      ),
    )
    Some(protocols)
  } else {
    None
  }
  let acquisitions = Array::makei(count, stage => {
    let registered_rows : ClientQueryRowBound? = installed_input.map(limits => {
      source_ref: declaration.views[0].source_ref,
      max_rows: installed_query_max_rows(limits, file_query_page),
    })
    let requirement = match
      prepare_local_query_requirement(
        prepared,
        stage,
        0,
        contracts,
        values,
        fragment,
        ordered,
        registered_rows~,
      ) {
      Ok(value) => value
      Err(_) =>
        fail(
          "could not prepare the original Query requirement for stage \{stage}",
        )
    }
    match original_protocols {
      None =>
        @row_source_host.prepare_row_acquisition(
          declaration,
          requirement,
          original_row_query_contract_fixture,
          original_row_evidence_contract_fixture,
          read_limits=None,
        ).unwrap()
      Some(protocols) =>
        @row_source_host.prepare_declared_row_acquisition_with_contracts(
          @row_source_host.prepare_row_source(requirement, declaration).unwrap(),
          declaration.connector_registration,
          protocols,
          file_query_page~,
          read_limits=None,
        ).unwrap()
    }
  })
  // Reuse the existing trusted-declared JSON reader fixture's recipe. This
  // is a component supplier declaration, not Native file or transport proof.
  let provider = if retained_provider {
    Some(
      installed_json_source_reader_capacity(
        source_reader_test_limits(),
        declaration.views[0].fields.length(),
        3,
      ).unwrap(),
    )
  } else {
    None
  }
  let supplied = query_rows.map(rows => @utf8.encode("[" + rows.join(",") + "]"))
  let page_bytes = supplied.map(bytes => bytes.length()).unwrap_or(4096)
  let page_rows = query_rows.map(rows => rows.length()).unwrap_or(3)
  let factory = _ => []
  let plan = prepare_installed_managed_capture_plan(
    prepared,
    request,
    acquisitions.map(acquisition => {
      match provider {
        Some(original) =>
          installed_provider_row_capture_capacity(acquisition, Some(original)).unwrap()
        None => installed_row_capture_capacity(acquisition).unwrap()
      }
    }),
    Array::make(count, page_bytes.to_int64()),
    Array::make(count, page_bytes.to_int64()),
    contracts,
    values,
    fragment,
    ordered,
    retained_output=!original_filter,
    provider_factory=factory,
  ).unwrap()
  if compiled_body {
    prepare_request_capture_module_body(
      parent,
      input,
      plan,
      manifests=request_program_module_manifests(),
      compilation_limits=request_program_compilation_limits(parent, input),
      provider_factory=factory,
    )
    assert_true(plan.compilation is Some(_))
  } else {
    complete_request_capture_preparation(parent, input, plan).unwrap()
  }
  let owner = begin_request_capture_managed_run(parent, request).unwrap()
  let captures = []
  let provider_pages : Array[Ref[Bytes?]] = []
  let verify_hooks : Array[Ref[(() -> Unit)?]] = Array::makei(count, _ => {
    Ref(None)
  })
  let open_read = fn(
    index : Int32,
    slot : (
      ClientInstalledPendingSourceSlot,
      ClientInstalledManagedRun,
      @resources.Ledger,
    )?,
  ) raise {
    let original = match slot {
      Some((slot, original, ledger)) => {
        assert_eq(slot.occurrence, index)
        assert_true(physical_equal(ledger, parent.ledger))
        begin_installed_original_source_read(
          original,
          prepared,
          request,
          declaration,
          slot.occurrence,
          coordinates=Some((slot.subject.stage, slot.subject.input, slot.task)),
        ).unwrap()
      }
      None =>
        begin_installed_original_source_read(
          owner, prepared, request, declaration, index,
        ).unwrap()
    }
    guard original is OriginalQueryRead(read, _, acquisition, _) else {
      fail("selected original Query read")
    }
    assert_true(physical_equal(acquisition, acquisitions[index]))
    let hook = verify_hooks[index]
    let verify = _ => {
      if hook.val is Some(call) {
        hook.val = None
        call()
      }
      true
    }
    let transfer = page_bytes.to_int64()
    let nonce = "query-original-" + index.to_string()
    let source = if retained_provider {
      start_installed_original_source_rows(
        original,
        parent.ledger,
        nonce,
        verify,
        transfer,
        transfer,
        response_capacity=false,
      ).unwrap()
    } else {
      start_component_query_rows(
        read, acquisition, nonce, verify, transfer, transfer,
      ).unwrap()
    }
    @row_source_host.begin_row_run(source, page_bytes, page_rows, page_rows).unwrap()
    (source, acquisition)
  }
  let retain_page = fn(source, acquisition, page) {
    let original_page : Ref[Bytes?] = Ref(Some(page))
    provider_pages.push(original_page)
    let responses = @row_source_host.borrow_row_run_responses(
      source, acquisition,
    ).unwrap()
    // Witness release of the component's actual page root only.
    @row_source_host.bind_row_run_response_borrow_cleanup(responses, () => {
      original_page.val is None
    }).unwrap()
    original_page
  }
  let refuse_page = fn(
    slot : ClientInstalledPendingSourceSlot,
    original : ClientInstalledManagedRun,
    ledger : @resources.Ledger,
    page : Bytes,
  ) raise {
    let (source, acquisition) = open_read(
      slot.occurrence,
      Some((slot, original, ledger)),
    )
    let original_page = retain_page(source, acquisition, page)
    let outcome = @row_source_host.accept_row_run_page(source, page)
    original_page.val = None
    assert_true(outcome is Err(Source(_)))
  }
  let acquire = fn(index, slot) raise {
    let (source, acquisition) = open_read(index, slot)
    let page = supplied.unwrap_or_else(() => {
      @utf8.encode(
        if original_filter {
          // Schema-directed int64 wire after Native's document projection.
          // This page is scan DATA, not a fabricated filtered output.
          "[{\"account_id\":\"001Acme\",\"active_users\":\"4\",\"trend\":\"down\"},{\"account_id\":\"001Globex\",\"active_users\":\"12\",\"trend\":\"flat\"}]"
        } else if index == 0 {
          "[{\"id\":1},{\"id\":2}]"
        } else {
          "[{\"id\":2},{\"id\":3}]"
        },
      )
    })
    if retained_provider {
      retain_page(source, acquisition, page) |> ignore
    }
    @row_source_host.accept_row_run_page(source, page).unwrap() |> ignore
    @row_source_host.finish_row_run(source).unwrap()
    let before_capture = @resources.ledger_usage(parent.ledger)
    @row_source_host.begin_row_capture(source).unwrap()
    let mut complete = false
    let quantum = if supplied is Some(_) { 1024 } else { 1 }
    for _ in 0..<1000 {
      if @row_source_host.advance_row_capture(source, quantum).unwrap().0 {
        complete = true
        break
      }
    }
    assert_true(complete)
    let capture = @row_source_host.capture_row_run(source).unwrap()
    captures.push(capture)
    if retained_provider {
      let after_capture = @resources.ledger_usage(parent.ledger)
      // The declared provider's original Row token must coexist with the
      // suffix. Completed acquisition does not retire its remaining debt.
      assert_eq(
        after_capture.live_reservations,
        before_capture.live_reservations,
      )
      // Both fixture pages deliver two rows before residual filtering.
      // Their roots stay on the same reservation through cleanup.
      let roots = @execution.execution_capacity_inventory_add(
        0L,
        CursorRootSlots,
        2L,
        1,
      ).unwrap()
      assert_eq(
        after_capture.reserved_execution_bytes,
        before_capture.reserved_execution_bytes + roots,
      )
      assert_eq(
        after_capture.reserved_retention_bytes + after_capture.held_bytes,
        before_capture.reserved_retention_bytes + before_capture.held_bytes,
      )
    }
    capture
  }
  let (setup, _, _) = if pending {
    open_installed_managed_pending_capture_host(
      owner,
      prepared,
      request,
      keyed=None,
    )
  } else {
    for index in 0..<count {
      acquire(index, None) |> ignore
    }
    open_installed_managed_capture_host(
      owner,
      prepared,
      request,
      captures.map(capture => {
        @row_source_host.row_capture_source(capture).unwrap()
      }),
    )
  }
  let capacity = installed_captured_local_tasks_control_capacity(plan.graph).unwrap()
  let controls = @resources.reserve_capacity(
    parent.ledger,
    @execution.execution_capacity_retained_bytes(capacity),
    @execution.execution_capacity_execution_bytes(capacity),
  ).unwrap()
  {
    parent,
    owner,
    plan,
    setup,
    captures,
    acquire,
    refuse_page,
    controls,
    ledger: parent.ledger,
    verify_hooks,
    provider_pages,
  }
}

///|
test "registered Query row bounds and installed File page limits are independent" {
  for ceiling in [1, 101, 10000] {
    let page : @row_source_host.RowPageLimits = {
      max_bytes: 1048576,
      max_nodes: 1048576,
      max_depth: 32,
      max_rows: ceiling,
    }
    for
      (installed, rows, page_rows) in [
        (None, ceiling, 1),
        (Some(page), ceiling + 1, ceiling),
      ] {
      let value = installed_query_tasks_fixture(
        document=checked_file_placement_document,
        pending=true,
        request_protocols=true,
        installed_input=Some(
          installed_row_input_policy(
            rows,
            page.max_bytes,
            page.max_nodes,
            page.max_depth,
            page_rows,
          ),
        ),
        file_query_page=installed,
      )
      let acquisition = prepared_installed_managed_capture_acquisition(
        value.plan,
        0,
      ).unwrap()
      let limits = @row_source_host.row_query_acquisition_completion_limits(
        acquisition,
      )
      assert_eq(limits.execution.rows.max_rows, ceiling)
      let run = @row_source_host.start_row_acquisition(acquisition, "page", _ => {
        true
      }).unwrap()
      let result = @row_source_host.begin_row_run_with_page_limits(
        run, page, ceiling,
      )
      if installed is Some(_) {
        result.unwrap()
        let unbound = @row_source_host.start_row_acquisition(
          acquisition,
          "unbound",
          _ => true,
        ).unwrap()
        assert_true(
          @row_source_host.begin_row_run_with_page_limits(
            unbound,
            { ..page, max_nodes: page.max_nodes - 1, },
            ceiling,
          )
          is Err(Source(InvalidPage)),
        )
        @row_source_host.close_row_run(unbound)
      } else {
        assert_true(result is Err(Source(InvalidPage)))
      }
      @row_source_host.close_row_run(run)
      close_installed_query_tasks_fixture(value)
    }
  }
}

///|
fn close_installed_query_tasks_fixture(
  value : InstalledQueryTasksFixture,
) -> Unit raise {
  assert_true(physical_equal(value.parent.ledger, value.ledger))
  @resources.settle_capacity(value.ledger, value.controls).unwrap()
  for original in value.provider_pages {
    original.val = None
  }
  retire_installed_query_task_reads(value)
  retire_installed_managed_run(value.owner).unwrap()
  let usage = @resources.ledger_usage(value.ledger)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.held_bytes, 0L)
}

///|
fn retire_installed_query_task_reads(
  value : InstalledQueryTasksFixture,
) -> Unit {
  for index = value.owner.reads.length() - 1; index >= 0; index = index - 1 {
    if value.owner.reads[index] is Some(read) {
      retire_installed_source_read(read).unwrap()
    }
  }
}

///|
fn installed_query_task_placement_offer(
  key : String,
  cid : String,
  milliseconds : Int64,
) -> @publication_host.ClientRemoteTaskPlacementOffer {
  let site = @test_site.create_site(key, 4, cid, 2, 2, 1048576L, 1048576L).unwrap()
  {
    key,
    site: {
      destination: {
        site_key: key,
        site_generation: 4,
        runtime_bundle_cid: cid,
      },
      connector_registration: "local",
      connector_revision: "local/1",
      strategy_revision: "strategy/1",
      budget_cid: cid,
      evidence_issuer_capability_cid: cid,
      grant_cid: cid,
    },
    capability: @remote_site.register_remote_execution_capability(
      site, cid, "local", "local/1", "strategy/1", cid,
    ).unwrap(),
    issuer: @remote_site.register_remote_evidence_issuer(
      site,
      cid,
      "local",
      "local/1",
      "strategy/1",
      @remote_site.remote_managed_output_evidence_kind(),
      cid,
    ).unwrap(),
    estimate: @strategy.SiteCandidateAccepted(milliseconds),
  }
}

///|
fn installed_query_task_placement_materials(
  value : InstalledQueryTasksFixture,
) -> (
  @publication.PublicationContract,
  @publication_host.ClientCapturedTaskRunMaterials,
) raise {
  let prepared = value.plan.prepared
  let request = value.plan.request
  let compilation = @publication_host.issue_prepared_client_task_compilation(
    prepared,
    request_program_module_manifests(),
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    1000,
    1000000,
    100000,
    100,
  ).unwrap()
  let (compiled, definition, _) = prepare_file_named_result_definition(
    prepared, request, compilation, "2099-01-01T00:00:00.000Z",
  )
  let materials = @publication_host.issue_original_client_captured_task_run_materials(
    request,
    compiled,
    definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  (definition, materials)
}

///|
let checked_file_placement_document : String =
  #|{"version":"actql/0.1","id":"placed-file-work","stages":[{"id":"capture","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"filter":"id > 0","as":"filtered"},{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},{"id":"compute","inputs":{"rows":{"result":{"stage":"capture","result":"rows"}}},"steps":[{"filter":"id > 1","as":"filtered"},{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"compute","result":"rows"}}}}

///|
async test "placed Query compute reserves its selected task's original Transfer budget" {
  let value = installed_query_tasks_fixture(
    document=checked_file_placement_document,
    pending=true,
  )
  let (definition, materials) = installed_query_task_placement_materials(value)
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let subject = @publication_host.client_direct_acquisition_occurrence_subject(
    value.plan.direct_occurrences.unwrap(),
    0,
  ).unwrap()
  assert_eq(@strategy.next_captured_task(run), Some(0))
  let capture = (value.acquire)(
    0,
    Some(({ task: 0, occurrence: 0, subject, }, value.owner, value.ledger)),
  )
  complete_installed_pending_source_capture(
    value.owner,
    run,
    0,
    0,
    OriginalRows(capture),
  ).unwrap()
  let original = @row_source_host.row_capture_source(capture).unwrap()
  let acquisition = prepared_installed_managed_capture_acquisition(
    value.plan,
    0,
  ).unwrap()
  let bounds = @row_source_host.row_query_acquisition_completion_limits(
    acquisition,
  )
  let export_limits = client_adopted_source_transfer_export_limits(
    original,
    acquisition,
    bounds.retention.retained_wire_bytes,
    4096,
  ).unwrap()
  assert_eq(
    export_limits.max_rows,
    @query.captured_source_row_count(original).unwrap(),
  )
  assert_eq(export_limits.schema.max_fields, 1)
  assert_eq(
    export_limits.payload_wire.max_bytes,
    Int32::min(
      bounds.retention.retained_wire_bytes,
      bounds.retention.measurement.max_bytes,
    ),
  )
  assert_eq(
    export_limits.max_batch_bytes,
    Int32::min(export_limits.payload_wire.max_bytes, 4096),
  )
  assert_true(
    client_adopted_source_transfer_export_limits(original, acquisition, 0, 4096)
    is Err(Export(Wire(InvalidLimits))),
  )
  let exported = @publication_host.prepare_acquired_task_publication_export(
    run, 0, original, export_limits,
  ).unwrap()
  let parts = []
  while exported.next().unwrap() is Some(part) {
    parts.push(part)
  }
  parts.push(exported.finish().unwrap())
  assert_eq(parts.join(""), "[{\"id\":1},{\"id\":2}]")
  assert_eq(
    @query.captured_source_relation_row_count(
      exported.captured_source_identity(original).unwrap(),
    ),
    export_limits.max_rows,
  )
  exported.cancel()
  let slot = @strategy.next_captured_task(run).unwrap()
  let statistics = installed_site_transfer_statistics(value.owner, run, slot).unwrap()
  let captured = @query.captured_source_statistics(original).unwrap()
  assert_eq(statistics.rows, captured.rows)
  assert_eq(statistics.canonical_wire_bytes, captured.canonical_wire_bytes)
  assert_true(installed_site_transfer_statistics(value.owner, run, 0) is None)
  let cid = "sha256:" + "a".repeat(64)
  let offers = [
    installed_query_task_placement_offer("unbound-site", cid, 1L),
    installed_query_task_placement_offer("placed-site", cid, 2L),
  ]
  value.owner.publication_definition = Some(definition)
  let capacity : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: 10,
    max_value_bytes: 100,
    common_fragment: None,
  }
  let before_quote = @resources.ledger_usage(value.ledger)
  assert_true(
    prepare_installed_site_compute_request(
      run,
      slot,
      { ..capacity, max_rows: 1, },
      100,
      10000,
    )
    is Ok(None),
  )
  let compute = prepare_installed_site_compute_request(
      run, slot, capacity, 100, 10000,
    )
    .unwrap()
    .unwrap()
  // Exercise the checked Site selection before creating any local registration.
  let offer = {
    ..offers[1],
    estimate: @strategy.SiteCandidateEstimated(
      2L,
      @strategy.DefaultSiteComputeEstimate,
    ),
  }
  let authority = "fixture-coordinator"
  let admission_query = @remote_site.prepare_remote_site_admission_query(
    offer.site.site_admission_scope(authority),
    "fixture-placement",
    100L,
  ).unwrap()
  let plan_site = (offer, now) => {
    plan_checked_installed_captured_site(
      value.owner,
      materials,
      definition,
      slot,
      [offer][:],
      (_, _, _) => true,
      site => Some(site),
      admit_registration=Some(site => {
        @remote_site.remote_site_admission_query_matches(
          admission_query,
          site.site_admission_scope(authority),
          now,
        )
      }),
    )
  }
  assert_true(
    plan_site(
      { ..offer, estimate: @strategy.SiteCandidateMissingDuration, },
      1L,
    )
    is Err(Placement(NoEligibleRemoteSite)),
  )
  assert_true(plan_site(offer, 100L) is Err(Placement(NoEligibleRemoteSite)))
  let (checked_run, producer, planned, receiver) = plan_site(offer, 1L).unwrap()
  assert_true(physical_equal(checked_run, run))
  assert_eq(producer, 0)
  assert_true(planned.destination() == receiver.destination)
  assert_true(receiver.destination == offer.site.destination)
  assert_true(
    planned.accepts_obligations(
      @connector.managed_fixed_compute_request_obligations(compute),
    ),
  )
  assert_eq(@resources.ledger_usage(value.ledger), before_quote)
  assert_eq(@strategy.next_captured_task(run), Some(slot))

  let budget = @remote_site.prepare_remote_dispatch_budget(40L, 20L).unwrap()
  let offers = offers.map(offer => {
    ..offer,
    site: {
      ..offer.site,
      budget_cid: @remote_site.remote_dispatch_budget_cid(budget),
    },
  })
  let plan_placement = (request, register) => {
    plan_installed_coordinator_file_placement(
      value.owner,
      materials,
      definition,
      slot,
      request,
      offers[:],
      (_, _, _) => true,
      register,
      _ => true,
    )
  }
  assert_true(
    plan_placement(compute, _ => None) is Err(Placement(NoEligibleRemoteSite)),
  )
  let visited : Array[String] = []
  let adopted_budget = (site : @publication_host.ClientCapturedSiteRegistration) => {
    let destination = site.destination
    visited.push(destination.site_key)
    if destination.site_key == "placed-site" &&
      destination.site_generation == 4 &&
      destination.runtime_bundle_cid == cid {
      Some(budget)
    } else {
      None
    }
  }
  let selected = plan_placement(compute, adopted_budget).unwrap()
  assert_eq(visited, ["unbound-site", "placed-site"])
  assert_eq(selected.destination().site_key, "placed-site")
  assert_eq(@resources.ledger_usage(value.ledger), before_quote)
  assert_eq(@strategy.next_captured_task(run), Some(slot))

  let output = installed_placed_completion(value.owner, run, slot).unwrap()
  assert_true(
    physical_equal(
      @execution.completion_preparation_owner(output.preparation),
      @connector.managed_fixed_compute_request_owner(compute),
    ),
  )
  assert_true(
    @strategy.captured_task_target(run, slot) is Some(target) &&
    output.target == target,
  )
  assert_eq(
    output.max_wire_bytes,
    value.plan.capacity_plan.exports.wire.max_bytes,
  )
  assert_eq(
    output.wire.max_bytes,
    value.plan.capacity_plan.imports.row.max_bytes,
  )
  assert_true(
    output.max_entries <= value.plan.capacity_plan.metadata.completion_entries,
  )
  assert_true(
    output.max_name_bytes <= value.plan.capacity_plan.metadata.name_bytes,
  )
  assert_true(
    @execution.prepare_trusted_output_port(
      output.preparation,
      output.target,
      output.max_entries,
      output.max_name_bytes,
      (_ : Unit) => None,
    )
    is Ok(_),
  )
  assert_true(
    @execution.prepare_trusted_output_port(
      output.preparation,
      output.target,
      output.max_entries,
      output.max_name_bytes - 1,
      (_ : Unit) => None,
    )
    is Err(Limit),
  )
  assert_true(installed_placed_completion(value.owner, run, 0) is None)
  let original_rows =
    #|[{"id":1},{"id":2}]
  let transfer_bytes = @utf8.encode(original_rows).length().to_int64()
  let starts = Ref(0)
  let retention_returned = Ref(false)
  let execution_capacity : @connector.ExecutionCapacity = {
    transfer_bytes,
    retained_bytes: 0L,
    scratch_bytes: 0L,
    execution_bytes: 0L,
  }
  let stop_checks = Ref(0)
  let stop_confirmed = Ref(false)
  let hooks : @connector.ExecutionLifecycleOperations[@strategy.RunIssue] = {
    cancel: () => (),
    dispose: () => (),
    settled: () => (),
    retention_released: () => retention_returned.val,
    scratch_released: () => stop_confirmed.val,
    released: () => (),
    ready: () => Err(@strategy.MissingOutput),
  }
  let make_task = (placement : InstalledCapturedSitePlacement, request, advance) => {
    placement.coordinator_values_task(
      request,
      execution_capacity,
      hooks,
      () => Err(@strategy.MissingOutput),
      advance,
      () => {
        stop_checks.val += 1
        stop_confirmed.val
      },
      _ => Fenced,
    )
  }
  let before = @resources.ledger_usage(value.ledger)
  let no_advance : async (InstalledCapturedSiteExecution) -> Result[
    InstalledPlacedValuesProgress,
    LocalValuesExecutionIssue,
  ] noraise = fn(_) { abort("a declined placement cannot advance") }
  let owner = @connector.managed_fixed_compute_request_owner(compute)
  let stronger = @execution.prepare_managed_obligations(
    owner,
    [
      {
        domain: LogicalRelation,
        subject: TaskOutput,
        occurrence: None,
        need: EstablishedBy(BeforePublication),
      },
    ],
    LogicalContentAddressed,
    LogicalContentIdentity,
    1,
  ).unwrap()
  let foreign_obligations = @connector.prepare_managed_fixed_compute_request_for_bindings(
    owner,
    @strategy.graph_task_input_origins(@strategy.captured_dag_graph(run), slot).unwrap(),
    @connector.managed_fixed_compute_request_bindings(compute),
    capacity,
    stronger,
  ).unwrap()
  assert_true(
    make_task(selected, foreign_obligations, no_advance)
    is Err(ForeignRegistration),
  )
  let unsupported = plan_placement(foreign_obligations, adopted_budget).unwrap()
  assert_true(
    make_task(unsupported, foreign_obligations, no_advance) is Ok(None),
  )
  assert_eq(starts.val, 0)
  assert_eq(@strategy.next_captured_task(run), Some(slot))
  assert_eq(@resources.ledger_usage(value.ledger), before)
  let observed : Ref[InstalledCapturedSiteExecution?] = Ref(None)
  let task = make_task(selected, compute, original => {
      if observed.val is Some(previous) {
        guard physical_equal(previous, original) else { return Err(Fenced) }
      } else {
        starts.val += 1
      }
      observed.val = Some(original)
      Ok(AwaitingPlacedEvidence)
    })
    .unwrap()
    .unwrap()
  assert_eq(starts.val, 0)
  assert_eq(@resources.ledger_usage(value.ledger), before)
  assert_true((task.advance)() is Ok(AwaitingPlacedEvidence))
  assert_true((task.advance)() is Ok(AwaitingPlacedEvidence))
  let started = observed.val.unwrap()
  assert_eq(starts.val, 1)
  let reserved = @resources.ledger_usage(value.ledger)
  assert_eq(
    reserved.reserved_transfer_bytes,
    before.reserved_transfer_bytes + transfer_bytes,
  )
  assert_eq(reserved.attempts, before.attempts)
  assert_eq(@strategy.next_captured_task(run), None)
  guard started.borrow_acquisition_for_transfer(value.owner)
    is Some((0, borrowed, capture)) else {
    fail("the running placed task must still borrow its exact received input")
  }
  assert_true(physical_equal(borrowed, original))
  assert_true(
    @row_source_host.row_capture_query_snapshot_ref(capture) is Some(_),
  )
  assert_eq(
    @row_source_host.row_capture_query_snapshot_ref(capture),
    @row_source_host.row_capture_query_snapshot_ref(value.captures[0]),
  )
  let limits = client_node_publication_limits_original(
    65536,
    value.plan.capacity_plan,
  ).unwrap()
  let source_stream = @publication_host.prepare_acquired_task_publication_export(
    run, 0, borrowed, limits,
  ).unwrap()
  let content = StringBuilder()
  while source_stream.next().unwrap() is Some(chunk) {
    content.write_string(chunk)
  }
  content.write_string(source_stream.finish().unwrap())
  assert_eq(content.to_string(), original_rows)
  let offered_bytes = source_stream.content_bytes().unwrap().to_int64()
  assert_eq(offered_bytes, transfer_bytes)
  assert_eq(value.captures.length(), 1)
  assert_eq(@resources.ledger_usage(value.ledger), reserved)
  assert_true(
    prepare_installed_site_compute_request(run, slot, capacity, 100, 10000)
    is Err(TaskNotCurrent),
  )
  assert_true(make_task(selected, compute, no_advance) is Err(TaskNotCurrent))
  assert_eq(starts.val, 1)
  assert_true(started.charge_transfer(offered_bytes + 1L) is Err(TransferLimit))
  assert_eq(@resources.ledger_usage(value.ledger), reserved)
  started.charge_transfer(offered_bytes).unwrap()
  @strategy.begin_task_execution_use(run, started.execution()).unwrap()
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts + 1)
  assert_eq(
    @resources.ledger_usage(value.ledger).transferred_bytes,
    before.transferred_bytes + transfer_bytes,
  )
  (task.close)()
  assert_true(started.borrow_acquisition_for_transfer(value.owner) is None)
  assert_true(started.charge_transfer(1L) is Err(ClosedReservation))
  let stopped = @resources.ledger_usage(value.ledger)
  assert_false((task.reclaim)())
  assert_eq(@resources.ledger_usage(value.ledger), stopped)
  stop_confirmed.val = true
  assert_false((task.reclaim)())
  assert_eq(stop_checks.val, 2)
  retention_returned.val = true
  assert_true((task.reclaim)())
  assert_true((task.reclaim)())
  assert_eq(stop_checks.val, 2)
  assert_eq(starts.val, 1)
  close_installed_query_tasks_fixture(value)
}

///|
async test "Coordinator reserves one checked File slot and waits for the original stop and release" {
  let value = installed_query_tasks_fixture(
    document=checked_file_placement_document,
    pending=true,
  )
  let (definition, materials) = installed_query_task_placement_materials(value)
  assert_true(value.owner.publication_definition is None)
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let subject = @publication_host.client_direct_acquisition_occurrence_subject(
    value.plan.direct_occurrences.unwrap(),
    0,
  ).unwrap()
  let capture = (value.acquire)(
    0,
    Some(({ task: 0, occurrence: 0, subject, }, value.owner, value.ledger)),
  )
  complete_installed_pending_source_capture(
    value.owner,
    run,
    0,
    0,
    OriginalRows(capture),
  ).unwrap()
  let slot = @strategy.next_captured_task(run).unwrap()
  let limits : @connector.FixedComputeCapacity = {
    contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
    max_rows: 10,
    max_value_bytes: 100,
    common_fragment: None,
  }
  let request = prepare_installed_site_compute_request(
      run, slot, limits, 100, 10000,
    )
    .unwrap()
    .unwrap()
  let foreign_request = prepare_installed_site_compute_request(
      run, slot, limits, 100, 10000,
    )
    .unwrap()
    .unwrap()
  let budget = @remote_site.prepare_remote_dispatch_budget(40L, 20L).unwrap()
  let initial = installed_query_task_placement_offer(
    "placed-site",
    "sha256:" + "a".repeat(64),
    2L,
  )
  let offer : @publication_host.ClientRemoteTaskPlacementOffer = {
    ..initial,
    site: {
      ..initial.site,
      budget_cid: @remote_site.remote_dispatch_budget_cid(budget),
    },
    estimate: @strategy.SiteCandidateEstimated(2L, DefaultSiteComputeEstimate),
  }
  let authority = "fixture-coordinator"
  let now = Ref(1L)
  let query = @remote_site.prepare_remote_site_admission_query(
    offer.site.site_admission_scope(authority),
    "fixture-checked-slot",
    100L,
  ).unwrap()
  let plan = (offer, adopted_budget, run_definition) => {
    plan_installed_coordinator_file_placement(
      value.owner,
      materials,
      run_definition,
      slot,
      request,
      [offer][:],
      (key, generation, cid) => {
        key == initial.site.destination.site_key &&
        generation == initial.site.destination.site_generation &&
        cid == initial.site.destination.runtime_bundle_cid
      },
      _ => Some(adopted_budget),
      site => {
        @remote_site.remote_site_admission_query_matches(
          query,
          site.site_admission_scope(authority),
          now.val,
        )
      },
    )
  }
  let before = @resources.ledger_usage(value.ledger)
  assert_true(
    plan(
      { ..offer, estimate: @strategy.SiteCandidateMissingDuration, },
      budget,
      definition,
    )
    is Err(Placement(NoEligibleRemoteSite)),
  )
  assert_true(
    plan(
      offer,
      @remote_site.prepare_remote_dispatch_budget(41L, 20L).unwrap(),
      definition,
    )
    is Err(Placement(NoEligibleRemoteSite)),
  )
  let (foreign_definition, _) = installed_query_task_placement_materials(value)
  assert_true(plan(offer, budget, foreign_definition) is Err(ForeignRun))
  let selected = plan(offer, budget, definition).unwrap()
  let stop_observed = Ref(false)
  let return_observed = Ref(false)
  let lifecycle = []
  let hooks : @connector.ExecutionLifecycleOperations[@strategy.RunIssue] = {
    cancel: () => lifecycle.push("cancel"),
    dispose: () => lifecycle.push("dispose"),
    settled: () => lifecycle.push("settled"),
    retention_released: () => return_observed.val,
    scratch_released: () => stop_observed.val,
    released: () => lifecycle.push("released"),
    ready: () => Err(@strategy.MissingOutput),
  }
  let capacity : @connector.ExecutionCapacity = {
    transfer_bytes: 19L,
    retained_bytes: 40L,
    execution_bytes: 20L,
    scratch_bytes: 20L,
  }
  let active : Ref[InstalledCapturedSiteExecution?] = Ref(None)
  let advance : async (InstalledCapturedSiteExecution) -> Result[
    InstalledPlacedValuesProgress,
    LocalValuesExecutionIssue,
  ] noraise = fn(execution) {
    guard execution.current() else { return Err(Fenced) }
    if active.val is Some(previous) {
      guard physical_equal(previous, execution) else { return Err(Fenced) }
    }
    active.val = Some(execution)
    Ok(AwaitingPlacedEvidence)
  }
  let prepare = (original, capacity) => {
    selected.coordinator_values_task(
      original,
      capacity,
      hooks,
      () => Err(@strategy.MissingOutput),
      advance,
      () => stop_observed.val,
      _ => Fenced,
    )
  }
  assert_true(prepare(foreign_request, capacity) is Err(ForeignRegistration))
  assert_true(
    prepare(request, { ..capacity, retained_bytes: 41L, }) is Ok(None),
  )
  let stale = prepare(request, capacity).unwrap().unwrap()
  now.val = 100L
  assert_true((stale.advance)() is Err(Fenced))
  assert_true((stale.reclaim)())
  assert_true(active.val is None)
  assert_eq(@resources.ledger_usage(value.ledger), before)
  assert_eq(@strategy.next_captured_task(run), Some(slot))
  now.val = 99L
  let task = prepare(request, capacity).unwrap().unwrap()
  assert_true((task.advance)() is Ok(AwaitingPlacedEvidence))
  assert_true((task.advance)() is Ok(AwaitingPlacedEvidence))
  let reserved = @resources.ledger_usage(value.ledger)
  assert_eq(reserved.attempts, before.attempts)
  assert_eq(
    reserved.reserved_transfer_bytes,
    before.reserved_transfer_bytes + 19L,
  )
  assert_eq(
    reserved.reserved_retention_bytes,
    before.reserved_retention_bytes + 40L,
  )
  assert_eq(
    reserved.reserved_execution_bytes,
    before.reserved_execution_bytes + 20L,
  )
  assert_true(prepare(request, capacity) is Err(TaskNotCurrent))
  let started = active.val.unwrap()
  assert_true(
    started.borrow_acquisition_for_transfer(value.owner) is Some((0, source, _)) &&
    physical_equal(
      source,
      @row_source_host.row_capture_source(capture).unwrap(),
    ),
  )
  started.charge_transfer(19L).unwrap()
  @strategy.begin_task_execution_use(run, started.execution()).unwrap()
  (task.close)()
  assert_false(started.current())
  assert_eq(lifecycle, ["cancel", "dispose"])
  assert_false((task.reclaim)())
  stop_observed.val = true
  assert_false((task.reclaim)())
  assert_eq(lifecycle, ["cancel", "dispose", "settled"])
  return_observed.val = true
  assert_true((task.reclaim)())
  assert_true((task.reclaim)())
  assert_eq(lifecycle, ["cancel", "dispose", "settled", "released"])
  let released = @resources.ledger_usage(value.ledger)
  assert_eq(released.transferred_bytes, before.transferred_bytes + 19L)
  assert_eq(released.reserved_transfer_bytes, before.reserved_transfer_bytes)
  assert_eq(released.reserved_retention_bytes, before.reserved_retention_bytes)
  assert_eq(released.reserved_execution_bytes, before.reserved_execution_bytes)
  close_installed_query_tasks_fixture(value)
}

///|
test "installed plural Query continuation joins SAME original captures exactly once" {
  let value = installed_query_tasks_fixture()
  let left = value.captures[0]
  let right = value.captures[1]
  let left_source = @row_source_host.row_capture_source(left).unwrap()
  let right_source = @row_source_host.row_capture_source(right).unwrap()
  assert_false(physical_equal(left, right))
  assert_eq(
    @row_source_host.row_capture_schema_columns(left, left_source),
    Some(1),
  )
  assert_eq(
    @row_source_host.row_capture_schema_columns(right, right_source),
    Some(1),
  )
  assert_true(
    @row_source_host.row_capture_schema_columns(right, left_source) is None,
  )
  let limits = original_keyed_content_workspace().export_limits
  let identity = @query.identify_captured_source_relation(
    left_source,
    4,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.max_batch_bytes,
  ).unwrap()
  let requirement = value.plan.captures[0].requirement
  let logical = @publication_host.issue_captured_source_input_logical(
    value.plan.graph,
    left_source,
    identity,
    requirement,
  ).unwrap()
  let facts = @planning.query_source_evidence_fact_values(
    @planning.query_requirement_source_evidence_facts(requirement).unwrap(),
  )
  let acquisition = prepared_installed_managed_capture_acquisition(
    value.plan,
    0,
  ).unwrap()
  let authority = "sha256:" + "a".repeat(64)
  let observed_at = "2026-11-15T00:00:01.000Z"
  @row_source_host.issue_row_source_evidence(
    acquisition,
    left,
    identity,
    logical,
    authority,
    facts[3],
    observed_at,
  ).unwrap()
  |> ignore
  assert_true(
    @row_source_host.issue_row_source_evidence(
      acquisition,
      right,
      identity,
      logical,
      authority,
      facts[3],
      observed_at,
    )
    is Err(SourceEvidence(ObservationMismatch)),
  )
  let before = @resources.ledger_usage(value.ledger)
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  assert_eq(@strategy.next_captured_task(run), Some(2))
  let driven = []
  let ready = Ref(true)
  let execution = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
    drive_task=Some((index, operations) => {
      driven.push(index)
      (operations.execute)().map_err(issue => Driver(issue))
    }),
    cleanup_ready=Some(() => ready.val),
  ).unwrap()
  assert_eq(driven, [2])
  assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts + 1)
  assert_true(@strategy.captured_task_completed(run, 2))
  ready.val = false
  assert_false(execution.close())
  assert_true(@strategy.captured_task_completed(run, 2))
  ready.val = true
  assert_true(execution.close())
  assert_true(
    value.captures.all(capture => {
      @row_source_host.row_capture_source(capture) is Ok(_)
    }),
  )
  retire_installed_source_read(value.owner.reads[0].unwrap()).unwrap()
  assert_true(@row_source_host.row_capture_source(left) is Err(Unavailable))
  assert_true(
    @row_source_host.row_capture_source(right) is Ok(source) &&
    physical_equal(source, right_source),
  )
  close_installed_query_tasks_fixture(value)
}

///|
// Keep each export's peak and retained deltas on its original ledger token.
fn grow_unit_export_fixture_capacity(
  ledger : @resources.Ledger,
  token : @resources.CapacityReservation,
  current : Ref[(Int64, Int64)],
  quote : @execution.ExecutionCapacity,
) -> Result[Unit, @resources.LedgerIssue] {
  let (retained, execution) = current.val
  let next = (
    retained + @execution.execution_capacity_retained_bytes(quote),
    Int64::max(
      execution,
      retained + @execution.execution_capacity_execution_bytes(quote),
    ),
  )
  @resources.grow_capacity_reservation(ledger, token, next.0, next.1).map(_ => {
    current.val = next
  })
}

///|
test "a completed Query Unit exports its pinned Result to the original receiver" {
  let expected = Array::makei(100, index => {
    "{\"id\":" + (index + 1).to_string() + "}"
  })
  let value = installed_query_tasks_fixture(
    document=installed_query_tasks_document.replace(
      old="\"max_output_rows\":4",
      new="\"max_output_rows\":100",
    ),
    query_rows=Some(expected),
    installed_input=Some(
      installed_row_input_policy(100, 65536, 400000, 32, 100),
    ),
  )
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let pins = @strategy.pin_captured_completed_unit_results(run, 0, 1, 1000).unwrap()
  // The second live borrow shares the task's pin allowance with the first.
  let alternate = @strategy.pin_captured_completed_unit_results(run, 0, 2, 1000).unwrap()
  let original = @strategy.captured_completed_unit_result_at(pins, 0).unwrap()
  assert_false(
    @strategy.captured_any_result_borrow_requires_managed_export(original),
  )
  let exported = Ref(None)
  let reservation = @resources.reserve_capacity(value.ledger, 0L, 0L).unwrap()
  let reserved = Ref((0L, 0L))
  let increases = Ref(0)
  let capacity_refused = Ref(false)
  let receiver = Ref(None)
  let before = @resources.ledger_usage(value.ledger)
  let expect = @strategy.next_captured_task(run).unwrap()
  let graph = @strategy.captured_dag_graph(run)
  let edge = @strategy.graph_data_at(graph, 0).unwrap()
  assert_eq(@strategy.data_edge_consumer(edge), expect)
  assert_eq(@strategy.data_edge_producer(edge), 0)
  let step = @strategy.graph_task_interval(graph, expect).unwrap().first
  let operand = @graph.checked_operand_provenance(graph, expect, step, 0).unwrap()
  let other_port = @graph.checked_operand_provenance(graph, expect, step, 1).unwrap()
  assert_eq(operand.operand_edge(graph, expect), Some(0))
  let proof_units = @strategy.captured_result_read_history_units(graph).unwrap()
  assert_eq(@execution.preparation_representation_cost(proof_units), Some(336L))
  let scope = prepare_retained_file_fixture_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    64,
    1000,
    () => true,
    prepare_task=Some((task, selected) => {
      guard task == expect && exported.val is None else { return Err(Fenced) }
      let open_result = (unit, fund) => {
        prepare_local_unit_result_export(
          selected,
          value.owner,
          value.plan.request,
          unit,
          pins,
          0,
          64,
          1000,
          fund,
        )
      }
      let one_short = capacity => {
        let retained = @execution.execution_capacity_retained_bytes(capacity)
        let available = @resources.ledger_limits(value.ledger).retained_bytes -
          before.held_bytes -
          before.reserved_retention_bytes
        guard available >= retained &&
          @resources.reserve_capacity(
            value.ledger,
            available - retained + 1L,
            0L,
          )
          is Ok(blocker) else {
          return false
        }
        let blocked = @resources.ledger_usage(value.ledger)
        let attempt = grow_unit_export_fixture_capacity(
          value.ledger,
          reservation,
          reserved,
          capacity,
        )
        let unchanged = @resources.ledger_usage(value.ledger) == blocked
        let released = @resources.settle_capacity(value.ledger, blocker)
          is Ok(_)
        // The blocker legitimately records a new peak. Every live counter
        // must return to its original value after the refusal and release.
        capacity_refused.val = attempt is Err(RetentionLimit) &&
          unchanged &&
          released &&
          @resources.ledger_usage(value.ledger) ==
          { ..before, peak_retention_bytes: blocked.peak_retention_bytes, }
        false
      }
      guard open_result(1, _ => {
          abort("a foreign Unit cannot reserve Result capacity")
        })
        is Err(ForeignOriginal) &&
        open_result(0, one_short) is Err(Capacity) &&
        capacity_refused.val else {
        return Err(MissingOutput)
      }
      let funded = capacity => {
        let before_growth = reserved.val
        if grow_unit_export_fixture_capacity(
            value.ledger,
            reservation,
            reserved,
            capacity,
          )
          is Err(_) {
          return false
        }
        if reserved.val != before_growth {
          increases.val += 1
        }
        true
      }
      guard open_result(0, funded) is Ok(result) else {
        return Err(MissingOutput)
      }
      exported.val = Some(result)
      guard result.handoff() is Some(handoff) &&
        @strategy.retain_captured_completed_unit_result_input(
          handoff, 0, 128, 4096,
        )
        is Ok((_, read)) &&
        @strategy.captured_completed_unit_result_input_matches(handoff, 0, read) &&
        @strategy.captured_completed_unit_result_export_original(
          handoff, pins, 0,
        )
        is Some(_) &&
        @strategy.captured_completed_unit_result_export_original(
          handoff, alternate, 0,
        )
        is None &&
        @strategy.retain_captured_completed_unit_result_input(
          handoff, 1, 128, 4096,
        )
        is Err(ForeignCandidate) else {
        return Err(MissingOutput)
      }
      let lent = @execution.producer_read_original_output(read).unwrap()
      let matches = @strategy.captured_operand_completion_matches(
        run, operand, task, lent,
      )
      let mismatches = @strategy.captured_operand_completion_matches(
        run, other_port, task, lent,
      )
      receiver.val = Some((handoff, read, lent, matches, mismatches))
      Ok(())
    }),
  ).unwrap()
  let execution = drive_local_task_execution_scope(scope).unwrap()
  assert_eq(execution.rows().unwrap(), expected)
  let (handoff, read, lent, matches, mismatches) = receiver.val.unwrap()
  assert_true(matches)
  assert_false(mismatches)
  assert_true(
    @strategy.captured_completed_unit_result_input_retained(handoff, 0, read),
  )
  assert_true(
    @strategy.captured_operand_completion_matches(run, operand, expect, lent),
  )
  assert_false(
    @strategy.captured_operand_completion_matches(run, other_port, expect, lent),
  )
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts + 1)
  let result = exported.val.unwrap()
  assert_eq(
    @execution.completed_relation_export_fixed_measurement(result.receipt).row_count,
    100,
  )
  assert_true(increases.val > 1)
  result.close()
  assert_true(result.handoff() is None)
  assert_false(
    @strategy.captured_completed_unit_result_input_retained(handoff, 0, read),
  )
  assert_true(@strategy.release_captured_completed_unit_results(pins))
  assert_true(@strategy.release_captured_completed_unit_results(alternate))
  @resources.settle_capacity(value.ledger, reservation).unwrap()
  assert_true(execution.close())
  close_installed_query_tasks_fixture(value)
}

///|
test "saved Query receipts prepare the original Compute receiver" {
  let value = installed_query_tasks_fixture()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let prepared_tasks = []
  let scope = prepare_retained_file_fixture_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    1,
    10000,
    () => true,
    prepare_task=Some((task, selection) => {
      guard local_task_preparation_matches(selection, run, task) &&
        @strategy.captured_task_completed(run, 0) &&
        @strategy.captured_task_completed(run, 1) else {
        return Err(MissingOutput)
      }
      prepared_tasks.push(task)
      Ok(())
    }),
  ).unwrap()
  let execution = drive_local_task_execution_scope(scope).unwrap()
  assert_eq(prepared_tasks, [2])
  assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
  assert_true(execution.close())
  close_installed_query_tasks_fixture(value)
}

///|
test "installed Query driver refusal retains original Source and task cleanup" {
  let value = installed_query_tasks_fixture()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let before = @resources.ledger_usage(value.ledger).attempts
  let ready = Ref(false)
  let driven = []
  let failure = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
    drive_task=Some((index, operations) => {
      driven.push(index)
      match (operations.advance)(1) {
        Ok(progress) if progress.work == 1L && !progress.complete => Err(Fenced)
        Ok(_) => Err(UnsupportedGraph)
        Err(issue) => Err(Driver(issue))
      }
    }),
    cleanup_ready=Some(() => ready.val),
  ).unwrap_err()
  assert_eq(driven, [2])
  assert_true(local_values_execution_failure_issue(failure) is Fenced)
  assert_true(local_values_execution_failure_cleanup_pending(failure))
  assert_false(retry_local_values_execution_failure_cleanup(failure))
  ready.val = true
  for _ in 0..<1000 {
    if retry_local_values_execution_failure_cleanup(failure) {
      break
    }
  }
  assert_false(local_values_execution_failure_cleanup_pending(failure))
  assert_eq(driven, [2])
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before + 1)
  assert_false(@strategy.captured_task_completed(run, 2))
  assert_true(
    value.captures.all(capture => {
      @row_source_host.row_capture_source(capture) is Ok(_)
    }),
  )
  close_installed_query_tasks_fixture(value)
}

///|
test "installed plural Query continuation refuses reordered missing and foreign originals before compute" {
  for variant in ["reordered", "missing", "request", "current"] {
    let value = installed_query_tasks_fixture()
    let captures = match variant {
      "reordered" => [value.captures[1], value.captures[0]]
      "missing" => [value.captures[0]]
      _ => value.captures
    }
    let request = if variant == "request" {
      @publication_host.prepare_source_free_client_request_identity(
        value.plan.prepared,
        "sha256:" + "a".repeat(64),
        "same-original-query-join",
      ).unwrap()
    } else {
      value.plan.request
    }
    let before = @resources.ledger_usage(value.ledger)
    let driven = Ref(false)
    let failure = execute_installed_captured_local_tasks_guarded(
      value.owner,
      value.plan.prepared,
      request,
      value.setup,
      captures,
      1,
      10000,
      () => variant != "current",
      drive_task=Some((_, _) => {
        driven.val = true
        Err(Fenced)
      }),
    ).unwrap_err()
    assert_true(
      local_values_execution_failure_issue(failure) is UnsupportedGraph ||
      local_values_execution_failure_issue(failure) is Fenced,
    )
    assert_true(retry_local_values_execution_failure_cleanup(failure))
    assert_false(driven.val)
    assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts)
    close_installed_query_tasks_fixture(value)
  }
}

///|
test "installed plural Query continuation control quote is exact and one-short refuses both dimensions" {
  let value = installed_query_tasks_fixture()
  let quote = installed_captured_local_tasks_control_capacity(value.plan.graph).unwrap()
  // The continuation must pay for the current guard, Plan option and
  // exactly two captured Sources in addition to the same common loop.
  let base = local_tasks_control_capacity(value.plan.graph).unwrap()
  assert_eq(@strategy.graph_captured_prefix(value.plan.graph), 2)
  let extra = @execution.preparation_representation_cost({
    record_headers: 4L,
    reference_slots: 21L,
    scalar_words: 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let expected = @execution.execution_capacity_retained_bytes(base) + extra
  assert_eq(@execution.execution_capacity_retained_bytes(quote), expected)
  assert_eq(@execution.execution_capacity_execution_bytes(quote), expected)
  for missing in ["none", "retained", "execution"] {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 0,
      holdings: 0,
      transfer_bytes: 0L,
      retained_bytes: expected - (if missing == "retained" { 1L } else { 0L }),
      execution_bytes: expected - (if missing == "execution" { 1L } else { 0L }),
    }).unwrap()
    match @resources.reserve_capacity(ledger, expected, expected) {
      Ok(reservation) => {
        assert_eq(missing, "none")
        @resources.settle_capacity(ledger, reservation).unwrap()
      }
      Err(_) => assert_true(missing != "none")
    }
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  close_installed_query_tasks_fixture(value)
}

///|
test "installed plural Query continuation retains its finite input snapshot across callback mutation" {
  let value = installed_query_tasks_fixture()
  let checks = Ref(0)
  let execution = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => {
      checks.val += 1
      value.captures.clear()
      true
    },
  ).unwrap()
  assert_true(checks.val > 0)
  assert_eq(value.captures.length(), 0)
  assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
  assert_true(execution.close())
  close_installed_query_tasks_fixture(value)
}

///|
test "installed plural Query continuation fences earlier reader retirement from a later Source callback" {
  let value = installed_query_tasks_fixture()
  let retired = Ref(false)
  value.verify_hooks[1].val = Some(() => {
    retire_installed_source_read(value.owner.reads[0].unwrap()).unwrap()
    retired.val = true
  })
  let before = @resources.ledger_usage(value.ledger)
  let failure = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
  ).unwrap_err()
  assert_true(retired.val)
  assert_true(local_values_execution_failure_issue(failure) is UnsupportedGraph)
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  close_installed_query_tasks_fixture(value)
}

///|
test "installed plural Query continuation fences earlier DAG port retirement from a later Source callback" {
  let value = installed_query_tasks_fixture()
  let dag = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let row_run = value.owner.reads[0].unwrap().run.unwrap()
  let retired = Ref(false)
  let row_live = Ref(false)
  value.verify_hooks[1].val = Some(() => {
    @strategy.close_captured_task_output(dag, 0)
    retired.val = true
    row_live.val = @row_source_host.check_row_query_capture_run(
      value.captures[0],
      row_run,
    )
  })
  let before = @resources.ledger_usage(value.ledger)
  let current = installed_captured_local_tasks_current(
    value.owner,
    value.plan,
    value.plan.prepared,
    value.plan.request,
    dag,
    value.captures,
  )
  assert_true(retired.val)
  assert_true(row_live.val)
  assert_false(current)
  value.verify_hooks[1].val = None
  let failure = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
  ).unwrap_err()
  assert_true(retired.val)
  assert_true(row_live.val)
  assert_true(local_values_execution_failure_issue(failure) is UnsupportedGraph)
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  close_installed_query_tasks_fixture(value)
}

///|
test "installed plural Query continuation refuses duplicate capture custody before compute" {
  let value = installed_query_tasks_fixture()
  let before = @resources.ledger_usage(value.ledger)
  let failure = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    [value.captures[0], value.captures[0]],
    1,
    10000,
    () => true,
  ).unwrap_err()
  assert_true(local_values_execution_failure_issue(failure) is UnsupportedGraph)
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  close_installed_query_tasks_fixture(value)
}

///|
test "installed filtered SQL read keeps its actual checked acquisition route" {
  let prepared = set_output_expression_prepared(
    text="SELECT id FROM records WHERE id > 1",
  )
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "actual-filtered-read-route",
  ).unwrap()
  let route = test_select_installed_source_input(prepared, request, 0, 0)
  let graph = @publication_host.prepared_client_graph(prepared)
  println(
    "actual-filtered-read-route=" +
    @debug.to_string(
      (
        @strategy.graph_task_count(graph),
        @strategy.graph_captured_prefix(graph),
        @strategy.graph_result_task(graph, 0),
        route is @sourceviews.QueryRoute(_),
      ),
    ),
  )
  assert_true(route is @sourceviews.QueryRoute(_))
  assert_eq(
    @publication_host.prepared_client_captured_prefix_count(prepared),
    1,
  )
  assert_true(@strategy.graph_result_count(graph) == 1)
}

///|
// Node-admitted common driver diagnostic only. Query scan/capture and the
// receiving LocalDispatch/FixedCompute suffix retain their actual originals;
// no Native file, Account, physical cleanup or installed CLI is simulated.
fn installed_original_filter_driver_case(
  retained_provider : Bool,
  compiled_body~ : Bool = false,
) -> Unit raise {
  let value = installed_query_tasks_fixture(
    original_filter=true,
    retained_provider~,
    compiled_body~,
  )
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  assert_eq(@strategy.graph_captured_prefix(value.plan.graph), 1)
  assert_eq(@strategy.next_captured_task(run), Some(1))
  let result = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
  )
  match result {
    Ok(execution) => {
      let rows = execution.rows().unwrap()
      assert_eq(rows, ["{\"account_id\":\"001Acme\",\"trend\":\"down\"}"])
      assert_true(execution.close())
      close_installed_query_tasks_fixture(value)
    }
    Err(failure) => {
      // Retain the actual closed typed cause from this original attempt.
      let original = local_values_execution_failure_issue(failure)
      let cleaned = retry_local_values_execution_failure_cleanup(failure)
      if cleaned {
        close_installed_query_tasks_fixture(value)
      }
      let cause = match original {
        Driver(Configuration(original))
        | Driver(Preparation(Candidate(original)))
        | Driver(Preparation(Execution(original)))
        | Driver(Execution(Compute(original))) =>
          match original {
            UnsupportedInputShape => "FixedCompute.UnsupportedInputShape"
            InputUnavailable => "FixedCompute.InputUnavailable"
            ForeignPreparation => "FixedCompute.ForeignPreparation"
            ForeignRequest(_) => "FixedCompute.ForeignRequest"
            ForeignCapability(_) => "FixedCompute.ForeignCapability"
            CapabilityClosed => "FixedCompute.CapabilityClosed"
            ComputeUnsupported => "FixedCompute.ComputeUnsupported"
            NotSelected => "FixedCompute.NotSelected"
            InvalidLimits => "FixedCompute.InvalidLimits"
            CapacityContract => "FixedCompute.CapacityContract"
            CommonInputRows => "FixedCompute.CommonInputRows"
            ModelItemLimit => "FixedCompute.ModelItemLimit"
            ModelRetentionLimit => "FixedCompute.ModelRetentionLimit"
            ModelExecutionLimit => "FixedCompute.ModelExecutionLimit"
            ModelAdditionalRequestRefused =>
              "FixedCompute.ModelAdditionalRequestRefused"
            ComputeAuthorizationDenied =>
              "FixedCompute.ComputeAuthorizationDenied"
            ModelInputEgressRejected(_) =>
              "FixedCompute.ModelInputEgressRejected"
            CommonFragmentUnsupported =>
              "FixedCompute.CommonFragmentUnsupported"
            LogicalIdentityUnsupported =>
              "FixedCompute.LogicalIdentityUnsupported"
            PlanningLimit => "FixedCompute.PlanningLimit"
            NegativeQuantity => "FixedCompute.NegativeQuantity"
            ControlWorkLimit => "FixedCompute.ControlWorkLimit"
            Execution(_) => "FixedCompute.Execution"
            GraphPropertyConflict => "FixedCompute.GraphPropertyConflict"
            GraphEndpointConflict => "FixedCompute.GraphEndpointConflict"
            GraphDeltaRejected(_) => "FixedCompute.GraphDeltaRejected"
            GraphWorkLimit => "FixedCompute.GraphWorkLimit"
            GraphWorkspaceLimit => "FixedCompute.GraphWorkspaceLimit"
            GraphOutputLimit => "FixedCompute.GraphOutputLimit"
            GraphNumericPropertyInput =>
              "FixedCompute.GraphNumericPropertyInput"
            GraphSubgraphSelectionRejected =>
              "FixedCompute.GraphSubgraphSelectionRejected"
            GraphDuplicateNodeKey => "FixedCompute.GraphDuplicateNodeKey"
            GraphDuplicateEdgeKey => "FixedCompute.GraphDuplicateEdgeKey"
            Cost(_) => "FixedCompute.Cost"
            Guard(_) => "FixedCompute.Guard"
            SerializationRowLimit => "FixedCompute.SerializationRowLimit"
            SerializationByteLimit => "FixedCompute.SerializationByteLimit"
          }
        Driver(Preparation(_)) => "Driver.Preparation"
        Driver(Execution(_)) => "Driver.Execution"
        Driver(ExecutionCapacityRefusal(_, _, _, _)) =>
          "Driver.ExecutionCapacityRefusal"
        Driver(_) => "Driver.Unclassified"
        _ => "LocalExecution.Unclassified"
      }
      fail("original filter Local driver: " + cause)
    }
  }
}

///|
test "installed original readonly filter executes SAME Query capture and Local driver" {
  installed_original_filter_driver_case(false)
}

///|
test "installed original readonly filter retains declared provider beside Local driver" {
  installed_original_filter_driver_case(true)
}

///|
test "installed original readonly filter retains compiled body and provider beside Local driver" {
  installed_original_filter_driver_case(true, compiled_body=true)
}

///|
test "installed Query protocols are admitted on SAME Request before complete finite captures" {
  let value = installed_query_tasks_fixture(request_protocols=true)
  let before = @resources.ledger_usage(value.ledger)
  let execution = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
  ).unwrap()
  assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts + 1)
  assert_true(execution.close())
  close_installed_query_tasks_fixture(value)
}

///|
test "installed Query port-only cleanup preserves original Source custody until caller retirement" {
  let value = installed_query_tasks_fixture()
  let row = value.owner.reads[0].unwrap().run.unwrap()
  let before = @resources.ledger_usage(value.ledger)
  assert_true(
    retire_installed_query_capture_ports(
      value.owner,
      value.plan.prepared,
      value.plan.request,
    ),
  )
  assert_true(
    @row_source_host.check_row_query_capture_run(value.captures[0], row),
  )
  assert_true(@row_source_host.row_capture_source(value.captures[0]) is Ok(_))
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts)
  // Source holding and native physical cleanup are separate from DAG ports.
  assert_true(@resources.ledger_usage(value.ledger).held_bytes > 0L)
  close_installed_query_tasks_fixture(value)
}

///|
test "installed Query capture ports finish only after their original Source return" {
  let value = installed_query_tasks_fixture()
  let dag = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  for index, capture in value.captures {
    @row_source_host.retain_row_capture_task(capture, dag, index).unwrap()
  }
  let before = @resources.ledger_usage(value.ledger)
  assert_true(@strategy.retire_captured_task_consumers(dag))
  assert_true(@strategy.captured_task_retirement_pending(dag))
  assert_false(
    retire_installed_query_capture_ports(
      value.owner,
      value.plan.prepared,
      value.plan.request,
    ),
  )
  assert_eq(@resources.ledger_usage(value.ledger).held_bytes, before.held_bytes)
  for read in value.owner.reads {
    @row_source_host.close_accounted_row_run(read.unwrap().run.unwrap()).unwrap()
  }
  assert_true(
    retire_installed_query_capture_ports(
      value.owner,
      value.plan.prepared,
      value.plan.request,
    ),
  )
  assert_false(@strategy.captured_task_retirement_pending(dag))
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts)
  close_installed_query_tasks_fixture(value)
}

///|
test "installed Query retains admitted protocol trees after returning parser capacity" {
  let (parent, input, prepared, _) = request_whole_source_fixture(
    text=installed_query_tasks_document,
  )
  let capacity = parent.program_capacity.unwrap()
  let (before_r, before_e) = @resources.preparation_capacity_working_extents(
    capacity, input,
  ).unwrap()
  let (contracts, direct) = admit_test_query_contracts(
    parent, input, original_row_query_contract_fixture, original_row_evidence_contract_fixture,
  )
  let (quote, protocol_quote) = request_query_acquisition_constructor_capacity(
    prepared,
    direct,
    checked_query_reads_for_test(prepared, direct)[:],
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
  ).unwrap()
  let protocols_retained = @row_source_host.row_acquisition_contracts_retained_capacity(
    original_row_query_contract_fixture.length(),
    original_row_evidence_contract_fixture.length(),
    contracts,
  ).unwrap()
  let returned_r = @execution.execution_capacity_retained_bytes(protocol_quote) -
    protocols_retained
  let returned_e = @execution.execution_capacity_execution_bytes(protocol_quote) -
    protocols_retained
  assert_true(
    protocols_retained > 0L && returned_e > returned_r && returned_r > 0L,
  )
  assert_true(@planning.query_evidence_contract_usage(contracts).1 > 0)
  let retained = @execution.execution_capacity_retained_bytes(quote)
  let execution = @execution.execution_capacity_execution_bytes(quote)
  assert_true(execution - returned_e > retained - returned_r)
  assert_eq(
    @resources.preparation_capacity_working_extents(capacity, input).unwrap(),
    (before_r + retained - returned_r, before_e + execution - returned_e),
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Native Query returns finished writers after retaining the original capture requirements" {
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  for complete in [true, false] {
    let (parent, input, prepared, request) = request_whole_source_fixture(
      text=installed_query_tasks_document,
    )
    guard reserve_request_file_source_inputs(parent, input, request)
      is Ok(({ direct, .. }, reads)) &&
      reads.all(route => route is @sourceviews.QueryRoute(_)) else {
      fail("the checked Query occurrences are already selected")
    }
    let capacity = parent.program_capacity.unwrap()
    let funded = Ref((0L, 0L))
    let captured = Ref([])
    let result : Result[Array[ClientInstalledCaptureCapacity], String] = collect_request_native_query_capture_inputs(
      parent,
      input,
      prepared,
      direct,
      reads[:],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      protocols => {
        assert_true(parent.phase == Selecting) catch {
          _ => return Err("phase")
        }
        funded.val = @resources.preparation_capacity_working_extents(
          capacity, input,
        ).unwrap()
        let declaration = pure_provider_declaration()
        let captures = Array::makei(2, index => {
          guard reads[index] is @sourceviews.QueryRoute(query) else {
            abort("original Query")
          }
          let requirement = prepare_selected_local_query_occurrence_requirement(
            prepared,
            direct,
            index,
            query,
            contracts,
            contracts.original.values_body,
            contracts.original.fragment_body,
            contracts.original.ordered_body,
            None,
          ).unwrap()
          let selected = @row_source_host.prepare_row_source(
            requirement, declaration,
          ).unwrap()
          let acquisition = @row_source_host.prepare_declared_row_acquisition_with_contracts(
            selected,
            declaration.connector_registration,
            protocols,
            read_limits=None,
          ).unwrap()
          installed_row_capture_capacity(acquisition).unwrap()
        })
        captured.val = captures
        if complete {
          Ok((captures, captures))
        } else {
          Err("collector")
        }
      },
      _ => "request",
    )
    let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
    if complete {
      let captures = result.unwrap()
      assert_true(physical_equal(captures, captured.val))
      let (r, e) = request_query_finished_capture_capacity(
        prepared,
        direct,
        reads[:],
        captures,
      ).unwrap()
      assert_true(r > 0L && e > r)
      assert_eq(after, (funded.val.0 - r, funded.val.1 - e))
      for capture in captures {
        assert_true(
          @encode.document_bytes(
            @planning.query_requirement_document(capture.requirement),
          ) >
          0,
        )
      }
    } else {
      assert_true(result is Err("collector"))
      assert_eq(after, funded.val)
    }
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "installed Query protocol constructor refuses one-short before contract admission on each axis" {
  for axis in 0..<2 {
    for shortage in [0L, 1L] {
      let declaration = pure_provider_declaration()
      let (parent, child, _, input) = registration_parent_fixture(
        text=installed_query_tasks_document,
        environment=Some(pure_provider_environment(declaration)),
      )
      guard finish_program_check_preparation(child) is @checked.Checked(_) else {
        fail("checked original required")
      }
      let prepared = compile_program_check_preparation(
        child,
        @publication_host.client_standard_program_preparation_limits(),
      )
      continue_request_program_preparation(parent, input).unwrap() |> ignore
      reserve_request_program_plan(parent, input).unwrap()
      // Select the SAME checked direct Query shape. No occurrence/contract
      // is reconstructed from scalar coordinates or copied wire metadata.
      let direct = installed_direct_occurrences_owned(Pure(prepared)).unwrap()
      if @publication_host.client_direct_acquisition_occurrence_count(direct) ==
        0 {
        abort_request_preparation_after_cleanup(parent).unwrap()
        fail("direct Query fixture required")
      }
      let (quote, _) = request_query_acquisition_constructor_capacity(
        prepared,
        direct,
        checked_query_reads_for_test(prepared, direct)[:],
        "{}",
        "{}",
      ).unwrap()
      let retained = @execution.execution_capacity_retained_bytes(quote)
      let execution = @execution.execution_capacity_execution_bytes(quote)
      assert_true(retained < execution)
      let bytes = if axis == 0 { retained } else { execution }
      let limits = @resources.ledger_limits(parent.ledger)
      let usage = @resources.ledger_usage(parent.ledger)
      let available = if axis == 0 {
        limits.retained_bytes -
        usage.held_bytes -
        usage.reserved_retention_bytes
      } else {
        limits.execution_bytes - usage.reserved_execution_bytes
      }
      assert_true(available >= bytes)
      let blocker = @resources.reserve_capacity(
        parent.ledger,
        if axis == 0 {
          available - bytes + shortage
        } else {
          0L
        },
        if axis == 1 {
          available - bytes + shortage
        } else {
          0L
        },
      ).unwrap()
      let result = Ok(admit_test_query_contracts(parent, input, "{}", "{}")) catch {
        issue => Err(issue)
      }
      if shortage == 0L {
        assert_true(result is Err(ModelSource(InvalidContracts)))
      } else if axis == 0 {
        assert_true(
          result is Err(Preparation(Capacity(Resource(RetentionLimit)))),
        )
      } else {
        assert_true(
          result is Err(Preparation(Capacity(Resource(ExecutionLimit)))),
        )
      }
      @resources.settle_capacity(parent.ledger, blocker).unwrap()
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
      assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    }
  }
}

///|
test "File Query streams the declared placement document before residual and returns the same reservation" {
  check_projected_file_identity(18000, 18000, i => 9 - i % 9)
}

///|
test "File Query sizes identity writers after filtering 4097 captured rows to four" {
  check_projected_file_identity(
    4097,
    4,
    i => i + 904,
    document=checked_file_placement_document.replace(
      old="id > 0",
      new="id > 4996",
    ),
    expected=Some(
      (
        #|{"sort":"relation","value":[{"id":4997},{"id":4998},{"id":4999},{"id":5000}]}
      ),
    ),
  )
}

///|
fn check_projected_file_identity(
  count : Int32,
  result_rows : Int32,
  id_at : (Int32) -> Int32,
  document~ : String = checked_file_placement_document,
  expected~ : String? = None,
) -> Unit raise {
  let declaration = @row_source_host.generate_row_declaration(
    "pure-provider",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        fields: [
          { name: "id", value_type: "number", nullable: false, },
          { name: "key", value_type: "string", nullable: false, },
        ],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
  ).unwrap()
  let rows = Array::makei(count, i => {
    "{\"id\":" +
    id_at(i).to_string() +
    ",\"key\":\"" +
    (i + 1).to_string() +
    "\"}"
  })
  let body = @utf8.encode(
    "{\"files/placement_fixture\":{\"records\":{\"key\":[\"key\"],\"rows\":[" +
    rows.join(",") +
    "]}}}",
  )
  if count == 18000 {
    assert_eq(body.length(), 402958)
  }
  let input = installed_projected_file_input_policy({
    max_rows: 4096,
    max_bytes: 1048576,
    max_nodes: 4096,
    max_depth: 32,
  })
  let contract = @row_source_host.prepare_relation_document_contract(
    declaration,
    "records",
    "key",
    input.page,
  ).unwrap()
  let (page, contract, _) = @row_source_host.prepare_relation_document_query_projection(
    contract,
    None,
    input.max_rows,
    16777216,
    max_bytes=input.page.max_bytes,
  ).unwrap()
  let value = installed_query_tasks_fixture(
    document~,
    declared=Some(declaration),
    pending=true,
    request_protocols=true,
    installed_input=Some(input),
    file_query_page=Some(page),
  )
  let acquisition = prepared_installed_managed_capture_acquisition(
    value.plan,
    0,
  ).unwrap()
  let bytes = body.length().to_int64()
  let ledger = @resources.create_ledger({
    planning_work: 0,
    attempts: 1,
    holdings: 1,
    transfer_bytes: bytes,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
  let run = @row_source_host.start_accounted_provider_row_acquisition(
    acquisition,
    @execution.execution_capacity(bytes * 4L, bytes * 4L),
    "placement",
    _ => true,
    ledger,
    bytes,
    bytes,
  ).unwrap()
  @row_source_host.begin_row_run_with_page_limits(run, page, page.max_rows).unwrap()
  let borrow = @row_source_host.borrow_row_run_responses(run, acquisition).unwrap()
  let returned = Ref(false)
  @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
    returned.val
  }).unwrap()
  @row_source_host.begin_row_run_response_attempt(borrow).unwrap()
  let charge = @row_source_host.charge_row_run_page(run, body).unwrap()
  let before = @resources.ledger_usage(ledger)
  assert_eq(
    @row_source_host.accept_charged_projected_relation_input(
      borrow,
      charge,
      16777216,
      contract,
      body,
      ["files/placement_fixture", "records", "rows"],
      Some(["files/placement_fixture", "records", "key"]),
      page,
    ).unwrap(),
    count,
  )
  let peak = @resources.ledger_usage(ledger)
  if count == 18000 {
    assert_true(peak.reserved_retention_bytes > before.reserved_retention_bytes)
  }
  let (capture, _, _, funded, retired) = retire_query_file_capture(
    run, borrow, ledger, returned,
  )
  // The projected parser and this provider have equal charges on both axes.
  let released = funded.reserved_retention_bytes -
    retired.reserved_retention_bytes
  assert_true(released > 0L)
  assert_eq(retired, {
    ..funded,
    reserved_retention_bytes: funded.reserved_retention_bytes - released,
    reserved_execution_bytes: funded.reserved_execution_bytes - released,
  })
  let read = @row_source_host.row_capture_original_read(capture).unwrap()
  assert_eq(@execution.supplied_relation_read_row_count(read), count)
  let source = @row_source_host.row_capture_source(capture).unwrap()
  assert_eq(@query.captured_source_row_count(source), Some(result_rows))
  let bounds = @row_source_host.row_query_acquisition_completion_limits(
    acquisition,
  )
  let limits = client_adopted_source_transfer_export_limits(
    source,
    acquisition,
    bounds.retention.retained_wire_bytes,
    @query.CAPTURED_SOURCE_MAX_DEPENDENCY_BODY_BYTES,
  ).unwrap()
  assert_eq(limits.max_rows, result_rows)
  let slots = @query.captured_source_cell_identity_workspace_slots(
    source,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
  ).unwrap()
  let scan = @query.start_captured_source_cell_identity(
    source,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.logical_wire,
    limits.schema,
    limits.values.max_work,
    slots,
    limits.max_batch_bytes,
  ).unwrap()
  @query.drive_captured_source_cell_identity(
    scan,
    _ => Ok(()),
    () => "capacity",
    _ => "identity",
  ).unwrap()
  let identity = @query.finish_captured_source_cell_identity(scan).unwrap()
  assert_eq(@query.captured_source_relation_row_count(identity), result_rows)
  assert_true(
    @query.captured_source_relation_identity_matches_source(identity, source),
  )
  if expected is Some(wire) {
    let (logical, _) = @query.captured_source_relation_dependency_bodies(
      identity, source,
    ).unwrap()
    assert_eq(logical, wire)
  }
  let columns = @row_source_host.row_acquisition_columns(acquisition)
  let id = columns.search("id").unwrap()
  let key = columns.search("key").unwrap()
  for index in 0..<count {
    assert_true(
      @execution.supplied_relation_read_cell(read, index, id)
      is Some(@admitted.Number(number)) &&
      number == id_at(index).to_double(),
    )
    assert_true(
      @execution.supplied_relation_read_cell(read, index, key)
      is Some(@admitted.Text(text)) &&
      text == (index + 1).to_string(),
    )
  }
  assert_eq(@resources.ledger_usage(ledger), retired)
  assert_true(
    retired.reserved_retention_bytes + retired.held_bytes <
    peak.reserved_retention_bytes,
  )
  @row_source_host.close_accounted_row_run(run).unwrap()
  let closed = @resources.ledger_usage(ledger)
  assert_eq(closed.attempts, 1)
  assert_eq(closed.transferred_bytes, bytes)
  assert_eq(closed.held_bytes, 0L)
  assert_eq(closed.live_reservations, 0)
  assert_eq(closed.reserved_retention_bytes, 0L)
  assert_eq(closed.reserved_execution_bytes, 0L)
  close_installed_query_tasks_fixture(value)
}

///|
test "original provider RowRun funds the charged reply independently on both axes" {
  let (parent, _, prepared, _) = request_whole_source_fixture(
    text=installed_query_tasks_document,
  )
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let requirement = prepare_local_query_requirement(
    prepared,
    0,
    0,
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let acquisition = @row_source_host.prepare_row_acquisition(
    pure_provider_declaration(),
    requirement,
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    read_limits=None,
  ).unwrap()
  let provider = installed_json_source_reader_capacity(
    source_reader_test_limits(),
    1,
    3,
  ).unwrap()
  let body = b"[{\"id\":1}]"
  let bytes = body.length().to_int64()
  let reply = @execution.add_execution_capacity(
    provider,
    @execution.execution_capacity(bytes, bytes).unwrap(),
  ).unwrap()
  let combined = @row_source_host.row_acquisition_provider_capacity(
    acquisition,
    Some(reply),
  ).unwrap()
  for (r_short, e_short) in [(0L, 0L), (1L, 0L), (0L, 1L)] {
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 1,
      transfer_bytes: bytes,
      retained_bytes: @execution.execution_capacity_retained_bytes(combined) -
      r_short,
      execution_bytes: @execution.execution_capacity_execution_bytes(combined) -
      e_short +
      bytes,
    }).unwrap()
    let run = @row_source_host.start_accounted_provider_row_acquisition(
      acquisition,
      Some(provider),
      "charged-reply-growth",
      _ => true,
      ledger,
      bytes,
      bytes,
    ).unwrap()
    @row_source_host.begin_row_run(run, body.length(), 3, 3).unwrap()
    let borrow = @row_source_host.borrow_row_run_responses(run, acquisition).unwrap()
    let received = Ref(Some(body))
    @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
      received.val is None
    }).unwrap()
    @row_source_host.begin_row_run_response_attempt(borrow).unwrap()
    let charge = @row_source_host.charge_row_run_page(
      run,
      received.val.unwrap(),
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let result = @row_source_host.grow_row_run_response_capacity(borrow, reply)
    assert_eq(before.attempts, 1)
    assert_eq(before.transferred_bytes, bytes)
    assert_true(
      @row_source_host.row_run_response_charge_current(borrow, charge),
    )
    if r_short == 1L {
      assert_true(
        result is Err(PhysicalCapacity(refusal)) &&
        refusal.dimension is RetentionLimit &&
        refusal.requested == refusal.available + 1L,
      )
      assert_eq(@resources.ledger_usage(ledger), before)
    } else if e_short == 1L {
      assert_true(
        result is Err(PhysicalCapacity(refusal)) &&
        refusal.dimension is ExecutionLimit &&
        refusal.requested == refusal.available + 1L,
      )
      assert_eq(@resources.ledger_usage(ledger), before)
    } else {
      result.unwrap()
      let usage = @resources.ledger_usage(ledger)
      assert_eq(
        usage.reserved_execution_bytes,
        before.reserved_execution_bytes + bytes,
      )
      assert_eq(
        usage.reserved_retention_bytes,
        before.reserved_retention_bytes + bytes,
      )
    }
    assert_true(@row_source_host.close_accounted_row_run(run) is Err(_))
    received.val = None
    @row_source_host.close_accounted_row_run(run).unwrap()
    let closed = @resources.ledger_usage(ledger)
    assert_eq(closed.attempts, 1)
    assert_eq(closed.transferred_bytes, bytes)
    assert_eq(closed.live_reservations, 0)
  }
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "installed JOIN SQL read keeps the complete checked direct acquisition prefix" {
  let prepared = set_output_expression_prepared(
    text="SELECT l.id FROM records l JOIN records r ON l.id = r.id",
  )
  let graph = @publication_host.prepared_client_graph(prepared)
  // The public selector's second argument is work, not an item count.
  // Use the SAME installed bounded selector as the actual Native caller.
  let direct = installed_direct_occurrences_owned(Pure(prepared)).unwrap()
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  assert_true(count > 0)
  // Repeated aliases of one logical Source may share a capture. The actual
  // checked prefix, not SQL alias count, determines the original inventory.
  assert_eq(count, @strategy.graph_captured_prefix(graph))
  guard @strategy.graph_result_task(graph, 0) is Some(result) else {
    fail("original Result task required")
  }
  assert_true(result >= @strategy.graph_captured_prefix(graph))
  for index in 0..<count {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      )
      is Some((_, _, task)) else {
      fail("original direct occurrence required")
    }
    assert_eq(task, index)
  }
}

///|
test "the shared scope covers all slots but does not redispatch captured inputs" {
  let value = installed_query_tasks_fixture()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let calls : Array[Int32] = []
  let scope = open_local_cooperative_task_scope(
    run,
    () => true,
    _ => abort("the blocking port was supplied"),
    () => (),
    () => true,
    execute_immediate=index => {
      calls.push(index)
      Err(MissingOutput)
    },
  )
  assert_eq(scope.first, 0)
  assert_true(@strategy.captured_task_completed(run, 0))
  assert_true(@strategy.captured_task_completed(run, 1))
  guard drive_local_task_execution_scope(scope) is Err(failure) else {
    fail("a refused task cannot finish the scope")
  }
  assert_true(local_values_execution_failure_issue(failure) is MissingOutput)
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(calls, [2])
  assert_eq(@strategy.next_captured_task(run), Some(2))
  close_installed_query_tasks_fixture(value)
}

///|
async test "cooperative Source waits return both captures to their checked JOIN slots" {
  check_pending_query_sources(refuse_right=false)
  check_pending_query_sources(refuse_right=false, offer_retained_site=true)
}

///|
async test "a refused cooperative Source does not start its dependent JOIN" {
  check_pending_query_sources(refuse_right=true)
}

///|
async test "a refusal after both Query Sources returns both originals without starting Compute" {
  check_pending_query_sources(refuse_right=false, refuse_join=true)
}

///|
async test "a returned Query Source cannot start Compute after cancellation while waiting" {
  check_pending_query_source_cancellation(after_occurrence=1)
}

///|
async test "a first Query Source cancellation prevents the second physical acquisition" {
  check_pending_query_source_cancellation(after_occurrence=0)
}

///|
async fn check_pending_query_source_cancellation(
  after_occurrence~ : Int32,
) -> Unit {
  let value = installed_query_tasks_fixture(
    pending=true,
    retained_provider=true,
  )
  let dag = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let current = Ref(true)
  let after_source_attempts = Ref(0)
  let receipts : Array[(Int32, Int64)] = []
  let physical : Array[Int32] = []
  let selected : Array[Int32] = []
  let cleanups : Array[@resources.LedgerUsage] = []
  observe_installed_managed_run_cleanup(value.owner, usage => {
    cleanups.push(usage)
  })
  let scope = prepare_installed_pending_source_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    1,
    10000,
    () => current.val,
    async fn(slot, original, ledger) noraise {
      guard physical_equal(original, value.owner) &&
        physical_equal(ledger, value.ledger) &&
        physical_equal(original.request, value.plan.request) &&
        selected.last() == Some(slot.task) else {
        return Err(MissingOutput)
      }
      let capture = try! (value.acquire)(
        slot.occurrence,
        Some((slot, original, ledger)),
      )
      physical.push(slot.occurrence)
      if slot.occurrence == 0 {
        guard original.reads[slot.occurrence] is Some(read) &&
          read.acquisition is Some(acquisition) &&
          read.ledger is Some(child) &&
          value.plan.captures[slot.occurrence].provider is Some((_, provider)) else {
          return Err(MissingOutput)
        }
        let before = @resources.ledger_usage(child)
        let duplicate = start_installed_source_read_provider_rows(
          read,
          acquisition,
          Some(provider),
          "query-original-" + slot.occurrence.to_string(),
          _ => true,
          4096L,
          4096L,
        )
        guard before.live_reservations > 0 &&
          before.held_bytes > 0L &&
          duplicate is Err(AlreadyStarted) &&
          before == @resources.ledger_usage(child) else {
          return Err(MissingOutput)
        }
      }
      if slot.occurrence == after_occurrence {
        // The selected physical wait has a valid capture to return. The
        // original scope loses currentness before that return is observed.
        @async.pause()
        let usage = @resources.ledger_usage(ledger)
        guard @row_source_host.row_capture_source(capture) is Ok(_) &&
          usage.held_bytes > 0L else {
          return Err(MissingOutput)
        }
        after_source_attempts.val = usage.attempts
        current.val = false
      }
      Ok((OriginalRows(capture), 7L + 3L * slot.occurrence.to_int64()))
    },
    _ => MissingOutput,
    capture_received=(slot, entered_at) => {
      receipts.push((slot.occurrence, entered_at))
      Ok(())
    },
    cleanup_ready=Some(() => {
      for original in value.owner.reads {
        if original is Some(read) &&
          retire_installed_source_read(read) is Err(_) {
          return false
        }
      }
      true
    }),
    keyed=None,
    scheduled_model=None,
    prepare_source_predecessors=None,
    prepare_task=None,
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = task => {
    selected.push(task)
    Ok(())
  }
  let committed : Array[Int32] = []
  let notified : Array[Int32] = []
  let after_commit : async (Int32) -> Bool noraise = async fn(task) noraise {
    // Exercise the same stop between committed tasks as an entry Step.
    // The next Source is ready, but has no Read until this loan returns.
    guard task == 0 &&
      @strategy.captured_task_completed(dag, task) &&
      @strategy.next_captured_task(dag) == Some(1) &&
      installed_pending_source_capture_original(value.owner, task) is Some(left) &&
      physical_equal(left, value.captures[0]) &&
      value.owner.reads[task] is Some(read) &&
      read.ledger is Some(child) else {
      return false
    }
    let before = @resources.ledger_usage(child)
    @async.pause()
    guard before.live_reservations > 0 &&
      before.held_bytes > 0L &&
      before == @resources.ledger_usage(child) &&
      physical == [0] &&
      selected == [0] &&
      value.owner.reads[1] is None &&
      !@strategy.captured_task_completed(dag, 1) else {
      return false
    }
    committed.push(task)
    true
  }
  let result = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => true,
    observe_task=Some((task, elapsed) => {
      if elapsed is Some(_) {
        notified.push(task)
      }
    }),
    after_commit=Some(after_commit),
  )
  assert_eq(committed, if after_occurrence == 0 { [] } else { [0] })
  assert_eq(notified, committed)
  assert_eq(receipts, if after_occurrence == 0 { [] } else { [(0, 7L)] })
  guard result is Err((failure, None)) else {
    fail("the stopped scope cannot return a Compute Result")
  }
  assert_true(local_values_execution_failure_issue(failure) is Fenced)
  let next = after_occurrence + 1
  assert_eq(selected, if after_occurrence == 0 { [0] } else { [0, 1] })
  assert_eq(physical, selected)
  if after_occurrence == 0 {
    assert_true(value.owner.reads[1] is None)
  }
  assert_eq(value.captures.length(), next)
  assert_true(@strategy.captured_task_completed(dag, after_occurrence))
  assert_false(@strategy.captured_task_completed(dag, next))
  assert_eq(@strategy.next_captured_task(dag), Some(next))
  assert_true(after_source_attempts.val > 0)
  assert_eq(
    @resources.ledger_usage(value.ledger).attempts,
    after_source_attempts.val,
  )
  assert_false(retry_local_values_execution_failure_cleanup(failure))
  assert_true(cleanups.is_empty())
  assert_true(
    @resources.ledger_usage_has_pending_resources(
      @resources.ledger_usage(value.ledger),
    ),
  )
  for original in value.provider_pages {
    original.val = None
  }
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  close_installed_query_tasks_fixture(value)
  retire_installed_managed_run(value.owner).unwrap()
  assert_eq(cleanups.length(), 1)
  assert_true(
    @row_source_host.row_capture_source(value.captures[0]) is Err(Unavailable),
  )
  assert_eq(cleanups[0].attempts, after_source_attempts.val)
  assert_false(@resources.ledger_usage_has_pending_resources(cleanups[0]))
}

///|
async test "retrying cleanup after two Query captures returns the original retained child" {
  check_retry_query_cleanup(false)
}

///|
async test "retrying cleanup after a rejected second Query page preserves the charged reply" {
  check_retry_query_cleanup(true)
}

///|
async fn check_retry_query_cleanup(refuse_right : Bool) -> Unit {
  let value = installed_query_tasks_fixture(
    pending=true,
    retained_provider=true,
  )
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let closed : Array[Int32] = []
  let left_pending : Array[@resources.LedgerUsage] = []
  let cleanups : Array[@resources.LedgerUsage] = []
  observe_installed_managed_run_cleanup(value.owner, usage => {
    cleanups.push(usage)
  })
  let attempts_after_acquisition = Ref(0)
  let bytes_after_acquisition = Ref(0L)
  let rejected_page = b"{\"errors\":[\"refused second Query\"]}"
  let rejected_page_charge = Ref(0L)
  let scope = prepare_installed_pending_source_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    1,
    10000,
    () => true,
    fn(slot, original, ledger) {
      if refuse_right && slot.occurrence == 1 {
        let before = @resources.ledger_usage(ledger).transferred_bytes
        try! (value.refuse_page)(slot, original, ledger, rejected_page)
        let usage = @resources.ledger_usage(ledger)
        rejected_page_charge.val = usage.transferred_bytes - before
        attempts_after_acquisition.val = usage.attempts
        bytes_after_acquisition.val = usage.transferred_bytes
        return Err(MissingOutput)
      }
      let capture = try! (value.acquire)(
        slot.occurrence,
        Some((slot, original, ledger)),
      )
      if slot.occurrence == 1 {
        // This provider has returned its original page. The left provider
        // keeps its original page until the same close can be confirmed.
        value.provider_pages[1].val = None
      }
      Ok((OriginalRows(capture), ()))
    },
    _ => MissingOutput,
    cleanup_ready=Some(() => {
      for index = value.owner.reads.length() - 1; index >= 0; index = index - 1 {
        if !closed.contains(index) && value.owner.reads[index] is Some(read) {
          if retire_installed_source_read(read) is Err(_) {
            left_pending.push(@resources.ledger_usage(value.ledger))
            return false
          }
          closed.push(index)
        }
      }
      true
    }),
    capture_received=(_, _) => Ok(()),
    keyed=None,
    scheduled_model=None,
    prepare_source_predecessors=None,
    prepare_task=None,
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = task => {
    if task == 2 {
      guard installed_pending_source_capture_original(value.owner, 0)
        is Some(left) &&
        installed_pending_source_capture_original(value.owner, 1) is Some(right) &&
        physical_equal(left, value.captures[0]) &&
        physical_equal(right, value.captures[1]) else {
        return Err(())
      }
      let usage = @resources.ledger_usage(value.ledger)
      attempts_after_acquisition.val = usage.attempts
      bytes_after_acquisition.val = usage.transferred_bytes
      return Err(())
    }
    Ok(())
  }
  let result = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => true,
  )
  guard result is Err((failure, task)) else {
    fail("the original scope must stop before completing Compute")
  }
  if refuse_right {
    assert_true(task is None)
    assert_true(local_values_execution_failure_issue(failure) is MissingOutput)
    assert_eq(rejected_page_charge.val, rejected_page.length().to_int64())
  } else {
    assert_true(task is Some(_))
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
  }
  assert_true(@strategy.captured_task_completed(run, 0))
  assert_eq(@strategy.captured_task_completed(run, 1), !refuse_right)
  assert_false(@strategy.captured_task_completed(run, 2))
  assert_true(attempts_after_acquisition.val > 0)
  assert_false(retry_local_values_execution_failure_cleanup(failure))
  assert_false(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(closed, [1])
  assert_true(left_pending.length() >= 2)
  for usage in left_pending {
    assert_eq(usage.attempts, attempts_after_acquisition.val)
    assert_eq(usage.transferred_bytes, bytes_after_acquisition.val)
    assert_true(usage.held_bytes > 0L)
  }
  assert_true(cleanups.is_empty())
  value.provider_pages[0].val = None
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(closed, [1, 0])
  for capture in value.captures {
    assert_true(
      @row_source_host.row_capture_source(capture) is Err(Unavailable),
    )
  }
  assert_true(cleanups.is_empty())
  close_installed_query_tasks_fixture(value)
  assert_eq(cleanups.length(), 1)
  assert_eq(cleanups[0].attempts, attempts_after_acquisition.val)
  assert_eq(cleanups[0].transferred_bytes, bytes_after_acquisition.val)
  assert_eq(cleanups[0].held_bytes, 0L)
  assert_false(@resources.ledger_usage_has_pending_resources(cleanups[0]))
}

///|
test "a catalog receipt stays on its Source Read until the original provider returns" {
  let value = installed_query_tasks_fixture(pending=true)
  let selected = value.plan.captures[0]
  let acquisition = selected.acquisition.unwrap()
  let provider = @row_source_host.start_accounted_row_acquisition(
    acquisition,
    "original-catalog-receipt",
    _ => true,
    value.ledger,
    4096L,
    4096L,
  ).unwrap()
  @row_source_host.begin_row_run(provider, 4096, 2, 2).unwrap()
  @row_source_host.accept_row_run_page(provider, b"[{\"id\":1}]").unwrap()
  |> ignore
  @row_source_host.finish_row_run(provider).unwrap()
  @row_source_host.begin_row_capture(provider).unwrap()
  let mut finished = false
  for _ in 0..<1000 {
    if @row_source_host.advance_row_capture(provider, 256).unwrap().0 {
      finished = true
      break
    }
  }
  assert_true(finished)
  let captured = @row_source_host.capture_row_run(provider).unwrap()
  let source = @row_source_host.row_capture_source(captured).unwrap()
  value.plan.captures[0] = {
    ..selected,
    acquisition: None,
    query_placement: QueryAtSource,
  }
  let lend = () => {
    let reservation = @resources.reserve_attempt(value.ledger, 0L, 8L, 0L).unwrap()
    let holding = @resources.retain_allocation(value.ledger, reservation, 8L).unwrap()
    @resources.settle_reservation(value.ledger, reservation).unwrap()
    holding
  }
  let original = lend()
  let foreign = lend()
  let dag = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let before = @resources.ledger_usage(value.ledger)
  let receipt = BorrowedInput(selected.requirement, source, original)
  assert_true(
    check_installed_pending_source_receipt(value.owner, dag, 0, receipt)
    is Ok(_),
  )
  let read = value.owner.reads[0].unwrap()
  assert_false(@strategy.captured_task_completed(dag, 0))
  assert_true(
    installed_pending_source_receipt_original(value.owner, 0)
    is Some(BorrowedInput(_, input, holding)) &&
    physical_equal(input, source) &&
    physical_equal(holding, original),
  )
  assert_true(
    check_installed_pending_source_receipt(
      value.owner,
      dag,
      0,
      BorrowedInput(selected.requirement, source, foreign),
    )
    is Err(PendingCaptureRead),
  )
  complete_installed_pending_source_capture(value.owner, dag, 0, 0, receipt).unwrap()
  assert_true(@strategy.captured_task_source_original_matches(dag, 0, source))
  assert_eq(@resources.ledger_usage(value.ledger), before)
  @strategy.stop_captured_dag(dag)
  assert_true(@strategy.retire_captured_task_consumers(dag))
  assert_true(retire_installed_source_read(read) is Err(CleanupPending))
  assert_true(@resources.holding_available(value.ledger, original))
  @resources.release_allocation(value.ledger, original).unwrap()
  @resources.release_allocation(value.ledger, foreign).unwrap()
  @row_source_host.close_accounted_row_run(provider).unwrap()
  retire_installed_source_read(read).unwrap()
  assert_true(installed_pending_source_receipt_original(value.owner, 0) is None)
  close_installed_query_tasks_fixture(value)
}

///|
async test "the pending DAG refuses a capture outside its selected Read on the same Ledger" {
  let value = installed_query_tasks_fixture(pending=true)
  let acquisition = prepared_installed_managed_capture_acquisition(
    value.plan,
    0,
  ).unwrap()
  let foreign = @row_source_host.start_accounted_row_acquisition(
    acquisition,
    "foreign-to-the-installed-read",
    _ => true,
    value.ledger,
    4096L,
    4096L,
  ).unwrap()
  @row_source_host.begin_row_run(foreign, 4096, 3, 3).unwrap()
  @row_source_host.accept_row_run_page(foreign, @utf8.encode("[{\"id\":2}]")).unwrap()
  |> ignore
  @row_source_host.finish_row_run(foreign).unwrap()
  @row_source_host.begin_row_capture(foreign).unwrap()
  for _ in 0..<1000 {
    if @row_source_host.advance_row_capture(foreign, 1).unwrap().0 {
      break
    }
  }
  let capture = @row_source_host.capture_row_run(foreign).unwrap()
  let acquired : Array[Int32] = []
  let scope = prepare_installed_pending_source_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    1,
    10000,
    () => true,
    (slot, original, ledger) => {
      guard physical_equal(original, value.owner) &&
        physical_equal(ledger, value.ledger) else {
        return Err(UnsupportedGraph)
      }
      acquired.push(slot.occurrence)
      if slot.occurrence == 0 {
        Ok((OriginalRows(capture), ()))
      } else {
        Err(Fenced)
      }
    },
    issue => {
      if issue is PendingCaptureRead {
        MissingOutput
      } else {
        UnsupportedGraph
      }
    },
    capture_received=(_, _) => Ok(()),
    keyed=None,
    scheduled_model=None,
    prepare_source_predecessors=None,
    prepare_task=None,
  ).unwrap()
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  let result = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => true,
  )
  @row_source_host.close_accounted_row_run(foreign).unwrap()
  guard result is Err((failure, None)) else {
    fail("the original Read must own the returned capture")
  }
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(acquired, [0])
  assert_true(local_values_execution_failure_issue(failure) is MissingOutput)
  close_installed_query_tasks_fixture(value)
}

///|
async test "Query receipt recording refusal stops before completion notification and later work" {
  let value = installed_query_tasks_fixture(pending=true)
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let recorded : Array[Int32] = []
  @strategy.install_managed_strategy_recorder(run, (current, task, receipt) => {
    guard physical_equal(current, run) &&
      receipt is QuerySource(_, { filter: 0, select: 1, }) &&
      !@strategy.captured_task_completed(run, task) else {
      return Err(ForeignCapture)
    }
    recorded.push(task)
    Err(@strategy.managed_strategy_recording_refused())
  }).unwrap()
  let acquired : Array[Int32] = []
  let scope = prepare_installed_pending_source_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    1,
    10000,
    () => true,
    (slot, owner, ledger) => {
      acquired.push(slot.occurrence)
      let capture = try! (value.acquire)(
        slot.occurrence,
        Some((slot, owner, ledger)),
      )
      Ok((OriginalRows(capture), ()))
    },
    _ => MissingOutput,
    capture_received=(_, _) => Ok(()),
    keyed=None,
    scheduled_model=None,
    prepare_source_predecessors=None,
    prepare_task=None,
  ).unwrap()
  let selected : Array[Int32] = []
  let completed : Array[Int32] = []
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = task => {
    selected.push(task)
    Ok(())
  }
  let result = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => true,
    observe_task=Some((task, elapsed) => {
      if elapsed is Some(_) {
        completed.push(task)
      }
    }),
  )
  guard result is Err((failure, None)) else {
    fail("recording refusal must stop before exporting a result")
  }
  assert_eq(recorded, [0])
  assert_eq(acquired, [0])
  assert_eq(selected, [0])
  assert_true(completed.is_empty())
  assert_false(@strategy.captured_task_completed(run, 0))
  assert_false(@strategy.captured_task_completed(run, 2))
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  close_installed_query_tasks_fixture(value)
}

///|
test "an accepted Query receipt remains the original and cannot record a second completion" {
  let value = installed_query_tasks_fixture(pending=true)
  let plan = value.plan
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let subject = @publication_host.client_direct_acquisition_occurrence_subject(
    plan.direct_occurrences.unwrap(),
    0,
  ).unwrap()
  let capture = (value.acquire)(
    0,
    Some(({ task: 0, occurrence: 0, subject, }, value.owner, value.ledger)),
  )
  let source = @row_source_host.row_capture_source(capture).unwrap()
  let decisions : Array[(Int32, String)] = []
  @strategy.install_managed_strategy_recorder(run, (current, task, receipt) => {
    guard physical_equal(current, run) &&
      receipt is QuerySource(registration, { filter: 0, select: 1, }) else {
      return Err(ForeignCapture)
    }
    decisions.push((task, registration))
    Ok(())
  }).unwrap()
  complete_installed_pending_source_capture(
    value.owner,
    run,
    0,
    0,
    OriginalRows(capture),
  ).unwrap()
  assert_true(@strategy.captured_task_source_original_matches(run, 0, source))
  let before = @resources.ledger_usage(value.ledger)
  assert_true(
    complete_installed_pending_source_capture(
      value.owner,
      run,
      0,
      0,
      OriginalRows(capture),
    )
    is Err(_),
  )
  assert_eq(decisions.length(), 1)
  assert_eq(decisions[0].0, 0)
  assert_false(decisions[0].1.is_empty())
  assert_false(@strategy.captured_task_completed_by_ordered_source(run, 0))
  assert_eq(@resources.ledger_usage(value.ledger), before)
  @strategy.stop_captured_dag(run)
  close_installed_query_tasks_fixture(value)
}

///|
test "a bound Query refuses a same-coordinate requirement issued from another acquisition" {
  let value = installed_query_tasks_fixture(pending=true)
  let plan = value.plan
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let subject = @publication_host.client_direct_acquisition_occurrence_subject(
    plan.direct_occurrences.unwrap(),
    0,
  ).unwrap()
  let capture = (value.acquire)(
    0,
    Some(({ task: 0, occurrence: 0, subject, }, value.owner, value.ledger)),
  )
  let read = value.owner.reads[0].unwrap()
  let original = read.requirement.unwrap()
  let foreign = prepare_local_query_requirement(
    plan.prepared,
    subject.stage,
    subject.input,
    plan.installed_contracts,
    plan.values_body,
    plan.fragment_body,
    plan.ordered_body,
  ).unwrap()
  assert_eq(
    @planning.query_requirement_cid(foreign),
    @planning.query_requirement_cid(original),
  )
  assert_false(physical_equal(original, foreign))
  let before = @resources.ledger_usage(value.ledger)
  read.requirement = Some(foreign)
  assert_true(
    complete_installed_pending_source_capture(
      value.owner,
      run,
      0,
      0,
      OriginalRows(capture),
    )
    is Err(PendingCaptureRead),
  )
  assert_false(@strategy.captured_task_completed(run, 0))
  assert_eq(@resources.ledger_usage(value.ledger), before)
  read.requirement = Some(original)
  close_installed_query_tasks_fixture(value)
}

///|
async test "the pending driver publishes a selected task's returned Relation once" {
  check_pending_query_sources(refuse_right=false, placed=Some(false))
}

///|
async test "a refused placed Compute retains cleanup and never starts Local" {
  check_pending_query_sources(refuse_right=false, placed=Some(true))
}

///|
async test "stopping a placed Compute at its yield does not query or start Local" {
  check_pending_query_sources(
    refuse_right=false,
    placed=Some(false),
    stop_at_placed_yield=true,
  )
}

///|
// The fixture's physical capability produces a real managed output on the
// supplied graph. Only the task selected by the common driver can reach it.
fn placed_join_fixture(
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  index : Int32,
  refuse : Bool,
  starts : Ref[Int32],
  observations : Ref[Int32],
  returns : Ref[Int32],
) -> InstalledPlacedValuesTask {
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let operations : Ref[LocalValuesTaskExecution?] = Ref(None)
  let retained = Ref(true)
  let turn = async fn() noraise {
    @async.pause()
    if starts.val == 0 {
      starts.val += 1
      if refuse {
        return Err(Fenced)
      }
      return Ok(AwaitingPlacedEvidence)
    }
    observations.val += 1
    let installed = @builtin.configured_local_module(
      @builtin.configured_host_modules(setup),
    ).unwrap()
    let obligations = configured_local_next_managed_obligations(setup).unwrap()
    let inputs = [
      @local_driver.local_managed_captured_relation_input(),
      @local_driver.local_managed_captured_relation_input(),
    ]
    let prepared = @local_driver.prepare_local_managed_dispatch_with_outputs(
        installed, inputs, obligations, 0L,
      )
      .unwrap()
      .unwrap()
    @strategy.select_captured_managed_registration(
      run,
      index,
      @local_driver.local_dispatch_registration(installed),
    ).unwrap()
    let original = @local_driver.start_local_managed_dispatch_node(prepared).unwrap()
    let task : LocalValuesTaskExecution = {
      operations: original,
      settled: false,
      completed: None,
    }
    operations.val = Some(task)
    (original.execute)().unwrap()
    (original.prepare_finalization)(index, original.storage_bytes, () => {
      retained.val
    }).unwrap()
    for _ in 0..<10000 {
      if (original.advance_finalization)(256).unwrap().complete {
        break
      }
    }
    let _ = (original.settle)().unwrap()
    task.settled = true
    let completed = (original.complete)(index, original.storage_bytes, () => {
      retained.val
    }).unwrap()
    task.completed = Some(completed)
    let material = (original.material)().unwrap()
    let original_handle = @execution.managed_retained_output_payload(material)
    let result = placed_values_result(completed, material, (handle, row) => {
      if Some(handle) != original_handle {
        return Err(MissingOutput)
      }
      (original.output_row)(row).map_err(issue => Driver(issue))
    })
    if !((result.read_row)(-1) is Err(MissingOutput)) {
      return Err(UnsupportedGraph)
    }
    Ok(PlacedValuesCompleted(result))
  }
  {
    advance: turn,
    close: () => {
      retained.val = false
      if operations.val is Some(original) {
        (original.operations.close)()
      }
    },
    reclaim: () => {
      returns.val += 1
      if refuse && returns.val == 1 {
        return false
      }
      operations.val.map(finish_local_values_task_cleanup).unwrap_or(true)
    },
  }
}

///|
async fn check_pending_query_sources(
  refuse_right~ : Bool,
  refuse_join~ : Bool = false,
  placed~ : Bool? = None,
  stop_at_placed_yield~ : Bool = false,
  offer_retained_site~ : Bool = false,
) -> Unit {
  let value = installed_query_tasks_fixture(pending=true)
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(value.setup),
  )
  let before_capture = @resources.ledger_usage(value.ledger)
  let requirements = prepared_installed_capture_query_requirements(value.plan)
  assert_eq(
    requirements.map(requirement => {
      @planning.query_requirement_site(requirement)
    }),
    [("left", "remote"), ("right", "remote")],
  )
  assert_not_eq(
    @planning.query_requirement_cid(requirements[0]),
    @planning.query_requirement_cid(requirements[1]),
  )
  let held_before_right = Ref(0L)
  let after_source_attempts = Ref(0)
  let cleanups : Array[@resources.LedgerUsage] = []
  observe_installed_managed_run_cleanup(value.owner, usage => {
    cleanups.push(usage)
  })
  let calls : Array[(Int32, Int32, Int32, Int32)] = []
  let selected : Array[Int32] = []
  let starts = Ref(0)
  let observations = Ref(0)
  let returns = Ref(0)
  let site_lookups = Ref(0)
  let placement_observed : Array[Int32] = []
  let local_join = if offer_retained_site {
    let (definition, materials) = installed_query_task_placement_materials(
      value,
    )
    value.owner.publication_definition = Some(definition)
    let offers = [
      installed_query_task_placement_offer(
        "placed-site",
        "sha256:" + "a".repeat(64),
        1L,
      ),
    ]
    Some((index, local_estimate) => {
      guard local_estimate is Some(_) && placement_observed == [index] else {
        return Err(UnsupportedGraph)
      }
      let remote = plan_checked_installed_captured_site(
        value.owner,
        materials,
        definition,
        index,
        offers[:],
        (_, _, _) => {
          site_lookups.val += 1
          true
        },
        (_ : @publication_host.ClientCapturedSiteRegistration) => (None : Unit?),
      )
      match remote {
        Err(Placement(NoEligibleRemoteSite)) => Ok(None)
        _ => Err(UnsupportedGraph)
      }
    })
  } else {
    None
  }
  let placed_fixture = placed.map(refuse => {
    (index, _) => {
      if index != 2 || value.captures.length() != 2 {
        Err(UnsupportedGraph)
      } else {
        Ok(
          Some(
            placed_join_fixture(
              value.setup,
              index,
              refuse,
              starts,
              observations,
              returns,
            ),
          ),
        )
      }
    }
  })
  let select_placed = if local_join is Some(_) {
    local_join
  } else {
    placed_fixture
  }
  let scope = prepare_installed_pending_source_scope(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    1,
    10000,
    () => true,
    async fn(slot, original, ledger) noraise {
      @async.pause()
      let { task, occurrence, subject, } = slot
      guard @strategy.next_captured_task(run) == Some(task) &&
        task == occurrence &&
        calls.length() == occurrence &&
        @sourceviews.declaration(subject.source).resource == "records" else {
        return Err(UnsupportedGraph)
      }
      calls.push((task, occurrence, subject.stage, subject.input))
      if occurrence == 1 {
        held_before_right.val = @resources.ledger_usage(ledger).held_bytes
        if refuse_right {
          return Err(Fenced)
        }
      }
      let capture = try! (value.acquire)(
        occurrence,
        Some((slot, original, ledger)),
      )
      if occurrence == 1 {
        after_source_attempts.val = @resources.ledger_usage(ledger).attempts
      }
      Ok((OriginalRows(capture), ()))
    },
    _ => MissingOutput,
    select_placed~,
    observe_placed=if offer_retained_site {
      Some(async fn(index) noraise {
        @async.pause()
        if value.captures.length() == 2 &&
          @strategy.next_captured_task(run) == Some(index) {
          placement_observed.push(index)
        }
      })
    } else {
      None
    },
    capture_received=(_, _) => Ok(()),
    keyed=None,
    scheduled_model=None,
    prepare_source_predecessors=None,
    prepare_task=None,
  ).unwrap()
  assert_true(value.captures.is_empty())
  let authorize : async (Int32) -> Result[Unit, Unit] noraise = task => {
    selected.push(task)
    if task == 2 {
      if @strategy.captured_next_managed_producers(run) != [0, 1] {
        return Err(())
      }
      for input in 0..<2 {
        guard installed_pending_source_capture_original(value.owner, input)
          is Some(capture) &&
          @row_source_host.row_capture_source(capture) is Ok(source) &&
          @strategy.captured_task_source_original_matches(run, input, source) &&
          physical_equal(capture, value.captures[input]) else {
          return Err(())
        }
      }
    }
    if task == 2 && refuse_join {
      return Err(())
    }
    Ok(())
  }
  let notified : Array[Int32] = []
  let driven = drive_scheduled_local_task_execution(
    scope,
    1,
    authorize,
    () => 0.0,
    () => !stop_at_placed_yield || starts.val == 0,
    observe_task=Some((task, elapsed) => {
      if elapsed is Some(_) {
        notified.push(task)
      }
    }),
  )
  assert_eq(
    notified,
    if refuse_right {
      [0]
    } else if refuse_join || stop_at_placed_yield || placed == Some(true) {
      [0, 1]
    } else {
      [0, 1, 2]
    },
  )
  assert_eq(calls, [(0, 0, 0, 0), (1, 1, 1, 0)])
  assert_true(held_before_right.val > before_capture.held_bytes)
  guard installed_pending_source_capture_original(value.owner, 0) is Some(left) else {
    fail("the accepted left occurrence must retain its original capture")
  }
  assert_true(physical_equal(left, value.captures[0]))
  if refuse_right {
    assert_eq(value.captures.length(), 1)
    assert_true(@row_source_host.row_capture_source(left) is Ok(_))
    assert_true(
      installed_pending_source_capture_original(value.owner, 1) is None,
    )
  } else {
    guard installed_pending_source_capture_original(value.owner, 1)
      is Some(right) else {
      fail("the accepted right occurrence must retain its original capture")
    }
    assert_true(physical_equal(right, value.captures[1]))
  }
  retire_installed_query_task_reads(value)
  assert_true(installed_pending_source_capture_original(value.owner, 0) is None)
  if refuse_right {
    assert_true(@row_source_host.row_capture_source(left) is Err(Unavailable))
    guard driven is Err((failure, None)) else {
      fail("refused acquisition must fail the original scope")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_eq(selected, [0, 1])
    assert_true(retry_local_values_execution_failure_cleanup(failure))
  } else if refuse_join {
    guard driven is Err((failure, Some(_))) else {
      fail("refused Compute must stop after both accepted inputs")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_eq(selected, [0, 1, 2])
    assert_eq(value.captures.length(), 2)
    assert_false(@strategy.captured_task_completed(run, 2))
    assert_eq(
      @resources.ledger_usage(value.ledger).attempts,
      after_source_attempts.val,
    )
    assert_true(retry_local_values_execution_failure_cleanup(failure))
    for original in value.captures {
      assert_true(
        @row_source_host.row_capture_source(original) is Err(Unavailable),
      )
    }
  } else if stop_at_placed_yield {
    guard driven is Err((failure, None)) else {
      fail("the original task must stop before the next observation")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_eq(selected, [0, 1, 2])
    assert_eq(starts.val, 1)
    assert_eq(observations.val, 0)
    assert_eq(returns.val, 1)
    assert_false(@strategy.captured_task_completed(run, 2))
  } else if placed == Some(true) {
    guard driven is Err((failure, None)) else {
      fail("a selected failure must not start the default compute")
    }
    assert_true(local_values_execution_failure_issue(failure) is Fenced)
    assert_true(local_values_execution_failure_cleanup_pending(failure))
    assert_false(@strategy.captured_task_completed(run, 2))
    assert_eq(starts.val, 1)
    assert_eq(observations.val, 0)
    assert_true(retry_local_values_execution_failure_cleanup(failure))
    assert_eq(returns.val, 2)
  } else {
    let (execution, _) = driven.unwrap()
    assert_eq(selected, [0, 1, 2])
    assert_true(after_source_attempts.val > 0)
    assert_eq(
      @resources.ledger_usage(value.ledger).attempts,
      after_source_attempts.val + 1,
    )
    assert_eq(execution.rows().unwrap(), ["{\"id\":2}"])
    if placed == Some(false) {
      let capacity = value.plan.capacity_plan
      let limits = client_node_publication_limits_original(65536, capacity).unwrap()
      let result = execution
        .prepare_result_export(
          0,
          capacity.imports.row,
          capacity.metadata.bridge_entries,
          capacity.metadata.name_bytes,
          limits,
        )
        .unwrap()
      let stream = result.output_export()
      let content = StringBuilder()
      while stream.next().unwrap() is Some(chunk) {
        content.write_string(chunk)
      }
      content.write_string(stream.finish().unwrap())
      assert_eq(content.to_string(), "[{\"id\":2}]")
      result.close()
    }
    assert_true(execution.close())
    if offer_retained_site {
      assert_eq(placement_observed, [2])
      assert_eq(site_lookups.val, 0)
      assert_eq(starts.val, 0)
    }
    if placed == Some(false) {
      assert_eq(starts.val, 1)
      assert_eq(observations.val, 1)
      assert_eq(returns.val, 1)
    }
  }
  assert_true(cleanups.is_empty())
  close_installed_query_tasks_fixture(value)
  retire_installed_managed_run(value.owner).unwrap()
  assert_eq(cleanups.length(), 1)
  let usage = cleanups[0]
  assert_false(@resources.ledger_usage_has_pending_resources(usage))
  assert_true(usage.attempts > 0)
  assert_true(usage.peak_retention_bytes > 0L)
}

///|
test "original Source cleanup observes the settled Run usage only once" {
  let value = installed_query_tasks_fixture(
    original_filter=true,
    retained_provider=true,
    compiled_body=true,
  )
  let seen : Array[@resources.LedgerUsage] = []
  observe_installed_managed_run_cleanup(value.owner, usage => seen.push(usage))
  let source_usage = @resources.ledger_usage(value.ledger)
  assert_true(source_usage.held_bytes > 0L)
  assert_true(source_usage.transferred_bytes > 0L)
  assert_true(retire_installed_managed_run(value.owner) is Err(CleanupPending))
  assert_true(seen.is_empty())
  let execution = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1,
    10000,
    () => true,
  ).unwrap()
  assert_eq(execution.rows().unwrap(), [
    "{\"account_id\":\"001Acme\",\"trend\":\"down\"}",
  ])
  assert_true(execution.close())
  assert_true(seen.is_empty())
  let executed_usage = @resources.ledger_usage(value.ledger)
  close_installed_query_tasks_fixture(value)
  retire_installed_managed_run(value.owner).unwrap()
  assert_eq(seen.length(), 1)
  let usage = seen[0]
  assert_eq(usage, @resources.ledger_usage(value.ledger))
  assert_false(@resources.ledger_usage_has_pending_resources(usage))
  assert_eq(usage.transferred_bytes, executed_usage.transferred_bytes)
  assert_true(usage.attempts > 0)
  assert_true(usage.peak_retention_bytes > 0L)
}

///|
test "the common Query collector returns workspace for the selected catalog slot only" {
  let value = installed_query_tasks_fixture(pending=true)
  let plan = value.plan
  let direct = plan.direct_occurrences.unwrap()
  let requirement = plan.captures[1].requirement
  let profile : @duckdb_host.ClientInstalledDuckDBProfile = {
    database_schema: "main",
    table: "records",
    query_contract_body: original_row_query_contract_fixture,
    evidence_contract_body: original_row_evidence_contract_fixture,
  }
  let choice = @duckdb_host.prepare_client_resident_duckdb_acquisition(
    requirement,
    profile,
    receive=capture_parent_receive_limits(),
  ).unwrap()
  let quote = @duckdb_host.configured_capture_capacity(choice).unwrap()
  let resident = installed_selected_query_capture_capacity(
    requirement,
    quote.retained_bytes,
    quote.execution_bytes,
    choice.query_placement().unwrap(),
  ).unwrap()
  let mixed = [plan.captures[0], resident]
  let reads = mixed.map(capture => {
    @sourceviews.QueryRoute(
      @query.query_sequence_requirement(
        @planning.query_material_owner(
          @planning.query_requirement_material(capture.requirement),
        ),
      ),
    )
  })
  assert_true(
    request_query_finished_capture_capacity(
      plan.prepared,
      direct,
      reads[:],
      mixed,
    )
    is Some(_),
  )
  assert_true(
    request_query_finished_capture_capacity(plan.prepared, direct, reads[:], [
      resident,
      plan.captures[1],
    ])
    is None,
  )
  assert_true(prepared_installed_catalog_query_capacity(plan, 1) is None)
  close_installed_query_tasks_fixture(value)
}

///|
test "Query Compute grows its original workspace for 5005 ordered rows and releases the same Ledger" {
  let count = 5005
  let rows = Array::makei(count, i => "{\"id\":" + (count - i).to_string() + "}")
  let document = checked_file_placement_document.replace(
    old="\"filter\":\"id > 1\"",
    new="\"from\":\"rows\",\"sort\":[{\"field\":\"id\",\"dir\":\"asc\",\"nulls\":\"first\"}]",
  )
  let value = installed_query_tasks_fixture(
    document~,
    request_protocols=true,
    installed_input=Some(
      installed_row_input_policy(10001, 1048576, 400000, 32, 10001),
    ),
    query_rows=Some(rows),
  )
  assert_true(value.plan.whole_sources.is_empty())
  let initial = value.plan.capacity_plan.execution.rows.operation_entries
  assert_true(initial < 2 * count)
  let before = @resources.ledger_usage(value.ledger)
  let execution = execute_installed_captured_local_tasks_guarded(
    value.owner,
    value.plan.prepared,
    value.plan.request,
    value.setup,
    value.captures,
    1024,
    10000,
    () => true,
  ).unwrap()
  let actual = execution.rows().unwrap()
  assert_eq(actual.length(), count)
  for i, row in actual {
    assert_eq(row, rows[count - i - 1])
  }
  assert_eq(@resources.ledger_usage(value.ledger).attempts, before.attempts + 1)
  assert_true(execution.close())
  close_installed_query_tasks_fixture(value)
}

///|
test "CSV Query retires the direct File workspace after measured wire growth" {
  let view = @row_source_host.project_local_csv_relation_view(
    "records",
    ["id"],
    [false],
    [],
  ).unwrap()
  let table : @row_source_host.LocalCsvTable = {
    path: "records.csv",
    column_names: ["id"],
    integer_columns: [false],
    keys: [],
    view,
  }
  let declaration = @row_source_host.generate_relation_row_declaration(
    "pure-provider",
    "fixture",
    "fixture/0.1",
    [view],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 1,
    },
  ).unwrap()
  let input = installed_materialized_row_input_policy({
    max_bytes: 1048576,
    max_nodes: 100000,
    max_depth: 16,
    max_rows: 349525,
  })
  let value = installed_query_tasks_fixture(
    document=checked_file_placement_document
      .replace(old="id > 0", new="id <> 'z'")
      .replace(old="id > 1", new="id <> 'z'"),
    declared=Some(declaration),
    pending=true,
    request_protocols=true,
    installed_input=Some(input),
  )
  let acquisition = prepared_installed_managed_capture_acquisition(
    value.plan,
    0,
  ).unwrap()
  assert_true(@row_source_host.row_acquisition_file_page(acquisition) is None)
  for count in [4000, 5000] {
    // Each retained id costs 500 bytes incl. object and separator except
    // six shorter rows. The final 11-byte row belongs only to the scan.
    let keys = Array::makei(count, i => {
      let suffix = i.to_string()
      "x".repeat((if i < 6 { 489 } else { 490 }) - suffix.length()) + suffix
    })
    keys.push("z")
    let body = @utf8.encode("id\n" + keys.join("\n"))
    let bytes = body.length().to_int64()
    let quote = table
      .page_transport(bytes, 1048576L, input.max_rows.to_int64())
      .unwrap()
    let ledger = @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 1,
      transfer_bytes: bytes,
      retained_bytes: 536870912L,
      execution_bytes: 536870912L,
    }).unwrap()
    let run = @row_source_host.start_accounted_provider_row_acquisition(
      acquisition,
      @execution.execution_capacity(0L, 0L),
      "csv-direct-" + count.to_string(),
      _ => true,
      ledger,
      bytes,
      quote.execution_bytes,
    ).unwrap()
    @row_source_host.begin_row_run_with_page_limits(
      run,
      input.page,
      input.max_rows,
    ).unwrap()
    let borrow = @row_source_host.borrow_row_run_responses(run, acquisition).unwrap()
    let returned = Ref(false)
    @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
      returned.val
    }).unwrap()
    let receiver = @row_source_host.prepare_local_csv_whole_response(
      borrow,
      declaration,
      table,
      quote,
      input.page.max_bytes,
    ).unwrap()
    let response = @row_source_host.new_file_row_response(borrow, body.length())
    @row_source_host.begin_file_row_response(response).unwrap()
    let charge = @row_source_host.accept_file_row_response(response, body).unwrap()
    assert_eq(
      @row_source_host.admit_charged_local_csv_rows(receiver, charge, body).unwrap(),
      keys.length(),
    )
    let (capture, scan, before, funded, retired) = retire_query_file_capture(
      run, borrow, ledger, returned,
    )
    // The bound residual retains its own measured workspace until close.
    // Isolate it before any wire growth or response retirement can occur.
    let residual = before.reserved_execution_bytes -
      scan.reserved_execution_bytes
    assert_true(residual > 0L)
    assert_eq(before, {
      ..scan,
      reserved_execution_bytes: scan.reserved_execution_bytes + residual,
    })
    let growth = if count == 4000 { 1L } else { 1000001L }
    assert_eq(
      funded.held_bytes,
      @row_source_host.row_original_input_capacity().0 + 4000000L + growth,
    )
    assert_eq(
      funded.reserved_retention_bytes + funded.held_bytes,
      before.reserved_retention_bytes + growth,
    )
    assert_eq(
      funded.reserved_execution_bytes,
      before.reserved_execution_bytes + growth,
    )
    assert_eq(retired, {
      ..funded,
      reserved_execution_bytes: @row_source_host.row_acquisition_execution_capacity(
        acquisition,
      ) +
      bytes +
      residual,
    })
    let read = @row_source_host.row_capture_original_read(capture).unwrap()
    assert_eq(@execution.supplied_relation_read_row_count(read), keys.length())
    for i, key in keys {
      assert_true(
        @execution.supplied_relation_read_cell(read, i, 0)
        is Some(@admitted.Text(text)) &&
        text == key,
      )
    }
    assert_eq(
      @query.captured_source_row_count(
        @row_source_host.row_capture_source(capture).unwrap(),
      ),
      Some(count),
    )
    @row_source_host.close_accounted_row_run(run).unwrap()
    let closed = @resources.ledger_usage(ledger)
    assert_eq(closed.transferred_bytes, bytes)
    assert_eq(closed.held_bytes, 0L)
    assert_eq(closed.reserved_retention_bytes, 0L)
    assert_eq(closed.reserved_execution_bytes, 0L)
    assert_eq(closed.live_reservations, 0)
  }
  close_installed_query_tasks_fixture(value)
}

///|
fn retire_query_file_capture(
  run : @row_source_host.RowRun,
  borrow : @row_source_host.RowRunResponseBorrow,
  ledger : @resources.Ledger,
  returned : Ref[Bool],
) -> (
  @row_source_host.RowSourceCapture,
  @resources.LedgerUsage,
  @resources.LedgerUsage,
  @resources.LedgerUsage,
  @resources.LedgerUsage,
) raise {
  @row_source_host.finish_row_run(run).unwrap()
  let scan = @resources.ledger_usage(ledger)
  @row_source_host.begin_row_capture(run).unwrap()
  let mut complete = false
  for _ in 0..<50000 {
    if @row_source_host.advance_row_capture(run, 1024).unwrap().0 {
      complete = true
      break
    }
  }
  assert_true(complete)
  let before = @resources.ledger_usage(ledger)
  let capture = @row_source_host.capture_row_run(run).unwrap()
  let funded = @resources.ledger_usage(ledger)
  assert_true(
    @row_source_host.retire_row_run_response_workspace(borrow)
    is Err(Evidence(UnverifiedTransport)),
  )
  assert_eq(@resources.ledger_usage(ledger), funded)
  returned.val = true
  @row_source_host.retire_row_run_response_workspace(borrow).unwrap()
  (capture, scan, before, funded, @resources.ledger_usage(ledger))
}

///|
async test "a checked Result loan precedes a waiting Source and returns once on cancellation or revocation" {
  for cancel in [true, false] {
    let fixture = installed_query_tasks_fixture()
    let run = @host_driver.dispatch_driver_run(
      @builtin.configured_host_driver(fixture.setup),
    )
    let task = @strategy.next_captured_task(run).unwrap()
    let graph = @strategy.captured_dag_graph(run)
    let edge = @strategy.graph_data_at(graph, 0).unwrap()
    assert_eq(@strategy.data_edge_consumer(edge), task)
    let input = @strategy.data_edge_input(edge)
    let before = @resources.ledger_usage(fixture.ledger)
    let reservation = @resources.reserve_capacity(fixture.ledger, 0L, 0L).unwrap()
    let reserved = Ref((0L, 0L))
    let authorized = Ref(false)
    let current = Ref(true)
    let boundary = Ref(false)
    let task_entries = Ref(0)
    let staged = Ref(0)
    let waiting = Ref(0)
    let returned = Ref(0)
    let stopped = Ref(false)
    let loan : Ref[
      (
        @strategy.CapturedCompletedUnitResults,
        LocalWholeUnitResultExport,
        @strategy.CapturedCompletedUnitResultHandoff,
        @execution.ProducerRead,
      )?,
    ] = Ref(None)
    let plan = prepare_local_tasks_guarded(
      fixture.setup,
      64,
      1000,
      () => current.val,
      finish_local_values_execution,
      first=@strategy.graph_captured_prefix(graph),
      captured_source=Some(fixture.plan),
      prepare_source_predecessors=Some((selected_task, selected) => {
        guard selected_task == task &&
          authorized.val &&
          !boundary.val &&
          local_task_preparation_matches(selected, run, task) &&
          staged.val == 0 else {
          return Err(Fenced)
        }
        guard @strategy.pin_captured_completed_unit_results(run, 0, 1, 1000)
          is Ok(pins) else {
          return Err(MissingOutput)
        }
        let exported = prepare_local_unit_result_export(
          selected,
          fixture.owner,
          fixture.plan.request,
          0,
          pins,
          0,
          64,
          1000,
          quote => {
            grow_unit_export_fixture_capacity(
              fixture.ledger,
              reservation,
              reserved,
              quote,
            )
            is Ok(_)
          },
        )
        guard exported is Ok(view) &&
          view.handoff() is Some(handoff) &&
          @strategy.retain_captured_completed_unit_result_input(
            handoff, 0, 128, 4096,
          )
          is Ok((position, read)) &&
          position == input else {
          return Err(MissingOutput)
        }
        loan.val = Some((pins, view, handoff, read))
        staged.val += 1
        Ok(())
      }),
      prepare_source_receipt=(selected_task, _) => {
        guard selected_task == task else { return Err(Fenced) }
        Ok(
          Some(async fn() noraise {
            guard !boundary.val &&
              staged.val == 1 &&
              loan.val is Some((_, _, handoff, read)) &&
              @strategy.captured_task_input(
                run,
                task,
                128,
                4096,
                input_index=input,
              )
              is Ok(same) &&
              physical_equal(same, read) &&
              @strategy.captured_completed_unit_result_input_matches(
                handoff, 0, same,
              ) else {
              return Err(MissingOutput)
            }
            waiting.val += 1
            @async.pause()
            if cancel {
              @strategy.stop_captured_dag(run)
            } else {
              current.val = false
            }
            Err(Fenced)
          }),
        )
      },
      cleanup_ready=Some(() => {
        if !stopped.val {
          return false
        }
        if loan.val is Some((pins, view, _, _)) {
          view.close()
          guard @strategy.release_captured_completed_unit_results(pins) else {
            return false
          }
          loan.val = None
          returned.val += 1
        }
        true
      }),
    ).unwrap()
    let outcome = drive_scheduled_local_tasks(
      plan,
      fn(selected) -> Result[Unit, Unit] {
        guard selected == task && !boundary.val else { return Err(()) }
        authorized.val = true
        Ok(())
      },
      () => 0.0,
      () => true,
      with_task_boundary_turn=Some((selected, action) => {
        guard selected == task && !boundary.val else { return false }
        task_entries.val += 1
        boundary.val = true
        action()
        boundary.val = false
        true
      }),
    )
    guard outcome is Err((failure, None)) &&
      local_values_execution_failure_issue(failure) is Fenced &&
      loan.val is Some((pins, _, handoff, read)) else {
      fail("the original loan must survive a waiting Source refusal")
    }
    assert_eq((staged.val, waiting.val, returned.val), (1, 1, 0))
    assert_eq(task_entries.val, 0)
    assert_true(local_values_execution_failure_cleanup_pending(failure))
    assert_eq(@resources.ledger_usage(fixture.ledger).attempts, before.attempts)
    assert_false(@strategy.captured_task_completed(run, task))
    stopped.val = true
    assert_true(retry_local_values_execution_failure_cleanup(failure))
    assert_true(retry_local_values_execution_failure_cleanup(failure))
    assert_eq(returned.val, 1)
    assert_true(@strategy.captured_completed_unit_result_at(pins, 0) is None)
    assert_false(
      @strategy.captured_completed_unit_result_input_retained(handoff, 0, read),
    )
    @resources.settle_capacity(fixture.ledger, reservation).unwrap()
    close_installed_query_tasks_fixture(fixture)
  }
}
