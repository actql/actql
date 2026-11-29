///|
// Actual checked listing schema and finite implemented protocol. The fixed
// scope/version identities below are explicit component declaration DATA,
// never an Account decision, ReferenceIssuer or normal installation proof.
fn managed_listing_fixture_declaration(
  pages : Int,
) -> @rows.RowDeclaration raise {
  let schema : Json = {
    "resource": {
      "type": "resource_ref",
      "resource_kind": "file",
      "nullable": false,
    },
    "name": { "type": "string", "nullable": false },
    "version": { "type": "string", "nullable": false },
    "path": { "type": "string", "nullable": true },
    "media_type": { "type": "string", "nullable": true },
    "size_bytes": { "type": "number", "nullable": true },
    "modified_at": { "type": "timestamp", "nullable": true },
  }
  let canonical = @identity.from_json(schema, 4096, 32, 65536)
  let spec : @rows.RowRelationViewSpec = {
    resource: "files",
    resource_kind: "file",
    schema_wire: @identity.stringify_value(canonical, 65536, 4096, 32),
    schema_cid: @identity.cid_value(canonical, 65536, 4096, 32),
    request_schema_wire: Some(
      (
        #|{"type":"object","nullable":false,"additional_properties":false,"fields":{"paths":{"type":"array","nullable":true,"items":{"type":"string","nullable":false}},"glob":{"type":"string","nullable":true}}}
      ),
    ),
    facts_wire: None,
    acquisition_wire: None,
  }
  let limits : @rows.RowDeclarationLimits = {
    max_bytes: 1000000,
    max_nodes: 100000,
    max_depth: 100,
    max_views: 1,
    max_fields: 7,
  }
  let original = @rows.generate_relation_row_declaration(
    "native-file-fixture",
    "fixture",
    "fixture/0.1",
    [spec],
    limits,
  ).managed_capture_stage("listing schema original")
  let profile : Json = {
    "version": "actql-file-list/0.1",
    "kind": "file_listing",
    "selectable": ["paths", "glob"],
    "allow_unfiltered_listing": true,
    "admitted_scope_contract_cid": "sha256:" + "a".repeat(64),
    "listing_schema_contract_cid": original.views[0].carrier_schema_cid,
    "version_capability": {
      "contract_cid": "sha256:" + "b".repeat(64),
      "required_nonnull": true,
    },
    "max_listing_items": 2,
    "max_examined_items": 2,
    "max_listing_pages": pages,
    "max_request_attempts": pages,
    "max_listing_bytes": 8192,
    "max_listing_duration_ms": 30000,
    "maximum_path_length": 4096,
  }
  @rows.generate_relation_row_declaration(
    "native-file-fixture",
    "fixture",
    "fixture/0.1",
    [
      {
        ..spec,
        facts_wire: Some(({ "file_listing": profile } : Json).stringify()),
      },
    ],
    limits,
  ).managed_capture_stage("listing bounded original declaration")
}

///|
priv enum DirectoryListingTest {
  FullRead
  ConstructionRefusal
  InitialFundingRefusal
  SecondFileHoldRefusal
  CloseDuringSecondPage
  CloseDuringCapture
}

///|
// Drive the same installed Query RowRun with the real directory namespace.
// The fixture funds an independent bounded constructor allowance on its
// original Ledger. It supplies reference tokens only for its two actual names.
fn managed_directory_response_fixture(
  read : @local.ClientInstalledSourceRead,
  acquisition : @rows.RowAcquisition,
  ledger : @resources.Ledger,
  listing : NativeRelationFileListingProvider,
  limits : NativeRelationFileLimits,
  mode : DirectoryListingTest,
) -> Unit raise {
  let original : Ref[NativeDirectoryListingSource?] = Ref(None)
  let idle = @resources.ledger_usage(ledger)
  let run = @local.start_installed_source_read_listing_rows(
    read,
    acquisition,
    Some(listing.capacity()),
    "scoped-directory-listing",
    attempt => {
      original.val is Some(source) && source.verifies_transport(attempt)
    },
    limits.page.max_bytes.to_int64(),
    limits.page.max_bytes.to_int64(),
    response_capacity=mode is ConstructionRefusal,
  ).managed_capture_stage("original installed listing RowRun")
  let page = { ..limits.page, max_rows: 1, }
  @rows.begin_row_run_with_page_limits(
    run,
    page,
    2,
    reference_issuer=Some(listing.issuer),
  ).managed_capture_stage("original two-page listing response")
  let borrow = @rows.borrow_row_run_responses(run, acquisition).managed_capture_stage(
    "same directory Response Borrow",
  )
  let before = @resources.ledger_usage(ledger)
  let foreign_ledger = @resources.create_ledger(
    @resources.ledger_limits(ledger),
  ).unwrap()
  let foreign_before = @resources.ledger_usage(foreign_ledger)
  assert_true(
    @rows.check_row_run_response_borrow_ledger(borrow, foreign_ledger)
    is Err(Physical(ForeignOwner)),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  assert_eq(@resources.ledger_usage(foreign_ledger), foreign_before)
  let bytes = 262144L
  let construction = @resources.reserve_capacity(ledger, bytes, bytes).managed_capture_stage(
    "directory fixture backing",
  )
  let opened_directory : Ref[@files.NativeDirectoryObservation?] = Ref(None)
  let names : Array[String] = []
  let mut root_funding_calls = 0
  let mut inventories = 0
  let mut pages = 0
  let mut held_files = 0
  let mut hold_charge = 0L
  let mut capture_close_pending = false
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_FILE_OBSERVATION_ROOT").unwrap() +
    "/listing-two-pages"
  let source = prepare_native_directory_listing_source(
    borrow,
    ledger,
    path,
    page,
    2,
    if mode is ConstructionRefusal {
      -1
    } else {
      4096
    },
    limits.diagnostic_ceiling,
    () => {
      root_funding_calls += 1
      if mode is InitialFundingRefusal {
        Err(Capacity)
      } else {
        Ok(())
      }
    },
    {
      current: () => {
        if mode is CloseDuringCapture &&
          original.val is Some(source) &&
          source.phase is Capturing {
          capture_close_pending = source.close() is Ok(false)
        }
        true
      },
      before_inventory: (frame, workspace) => {
        inventories += 1
        if frame > 4096 &&
          workspace > 0 &&
          frame.to_int64() + workspace.to_int64() < bytes {
          Ok(())
        } else {
          Err(@files.CapacityExceeded)
        }
      },
      before_name: width => {
        if width > 0 && width <= 255 {
          Ok(())
        } else {
          Err(@files.InvalidName)
        }
      },
      before_page: (selected, requested) => {
        if !physical_equal(borrow, selected) || requested.max_rows != 1 {
          return Err(ForeignOriginal)
        }
        pages += 1
        let original = original.val.unwrap()
        if pages == 1 {
          opened_directory.val = Some(
            original.root.unwrap().observe_directory().unwrap(),
          )
        } else if pages == 2 {
          let issued = (listing.issue_resource)("first").unwrap()
          guard issued.value is @admitted.Reference(reference) else {
            return Err(ForeignOriginal)
          }
          if !(original.borrow_file_keys(reference, "v1") is Err(Unavailable)) {
            return Err(ForeignOriginal)
          }
        }
        if mode is CloseDuringSecondPage &&
          pages == 2 &&
          (!(original.close() is Ok(false)) || original.stopped.val) {
          return Err(ForeignOriginal)
        }
        Ok(())
      },
      before_file_hold: extent => {
        if extent <= 0L ||
          extent > bytes - hold_charge ||
          (mode is SecondFileHoldRefusal && held_files == 1) {
          return Err(Capacity)
        }
        hold_charge += extent
        held_files += 1
        Ok(())
      },
      project_file: (path, _, metadata) => {
        let (key, size) = match path {
          "input-000.jsonl" => ("first", 3L)
          "input-001.jsonl" => ("second", 4L)
          _ => return Err(ForeignOriginal)
        }
        if metadata.size != size {
          return Err(ForeignOriginal)
        }
        names.push(path)
        (listing.issue_resource)(key).map(value => {
          (value, "v1", "application/x-ndjson")
        })
      },
    },
  )
  if mode is ConstructionRefusal {
    assert_true(source is Err(InvalidInput))
    assert_eq(root_funding_calls, 0)
    assert_eq(inventories, 0)
    assert_eq(@resources.ledger_usage(ledger).attempts, idle.attempts)
    @local.retire_installed_source_read(read).managed_capture_stage(
      "same unopened directory Read retires after physical preparation refusal",
    )
    @resources.settle_capacity(ledger, construction).managed_capture_stage(
      "directory fixture backing returns",
    )
    let returned = @resources.ledger_usage(ledger)
    assert_eq(returned.reserved_execution_bytes, idle.reserved_execution_bytes)
    assert_eq(returned.live_reservations, idle.live_reservations)
    return
  }
  let source = source.managed_capture_stage("physical directory transport")
  original.val = Some(source)
  assert_false(source.verifies_transport(@rows.row_run_attempt(run)))
  let mut outcome : Result[Bool, NativeRelationFileIssue] = Ok(false)
  for step in 0..<512 {
    outcome = source
      .advance_capture(7, step.to_int64())
      .map(_ => source.transport_complete())
    if !(outcome is Ok(false)) {
      break
    }
  }
  assert_eq(root_funding_calls, 1)
  match mode {
    ConstructionRefusal => fail("construction refusal must not advance")
    InitialFundingRefusal => {
      assert_true(outcome is Err(Capacity))
      assert_eq(inventories, 0)
      assert_eq(pages, 0)
      assert_eq(held_files, 0)
      assert_true(source.root is None)
      assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
    }
    SecondFileHoldRefusal => {
      assert_true(outcome is Err(Capacity))
      assert_eq(held_files, 1)
      assert_eq(pages, 2)
      assert_true(source.files is None)
      assert_false(source.stopped.val)
      assert_true(opened_directory.val.unwrap().check_current() is Ok(_))
    }
    CloseDuringSecondPage => {
      assert_true(outcome is Err(Unavailable))
      assert_eq(inventories, 1)
      assert_eq(pages, 2)
      assert_eq(names.length(), 1)
      assert_eq(held_files, 1)
      assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts + 1)
      assert_false(source.stopped.val)
      assert_true(opened_directory.val.unwrap().check_current() is Ok(_))
      assert_true(
        @local.retire_installed_source_read(read)
        is Err(@local.Acquisition(@rows.Evidence(@rows.UnverifiedTransport))),
      )
    }
    CloseDuringCapture => {
      assert_true(outcome is Ok(true))
      assert_true(source.stopped.val)
      guard (listing.issue_resource)("first").unwrap().value
        is @admitted.Reference(reference) else {
        fail("same held File generation")
      }
      assert_true(source.borrow_file_keys(reference, "v1") is Err(Unavailable))
      assert_true(source.advance_capture(32, 512L) is Ok(None))
      assert_true(source.phase is Capturing)
      assert_true(source.advance_capture(32, 513L) is Err(Unavailable))
      assert_true(capture_close_pending)
      assert_true(source.phase is Closing)
      assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts + 1)
      assert_eq(held_files, 2)
      assert_true(source.close() is Ok(true))
      assert_true(source.files is Some(_))
      assert_true(source.borrow_file_keys(reference, "v1") is Err(Unavailable))
      assert_true(source.retire_file_generations())
      assert_true(source.files is None)
    }
    FullRead => {
      assert_true(outcome is Ok(true))
      assert_eq(inventories, 1)
      assert_eq(pages, 2)
      assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts + 1)
      assert_true(source.stopped.val)
      assert_true(source.verifies_transport(@rows.row_run_attempt(run)))
      assert_true(opened_directory.val.unwrap().check_current() is Err(_))
      names.sort()
      assert_eq(names, ["input-000.jsonl", "input-001.jsonl"])
      let issued = (listing.issue_resource)("first").unwrap()
      guard issued.value is @admitted.Reference(reference) else {
        fail("original File reference")
      }
      assert_true(source.borrow_file_keys(reference, "v1") is Err(Unavailable))
      let mut capture = None
      for step in 0..<64 {
        capture = source
          .advance_capture(32, 512L + step.to_int64())
          .managed_capture_stage("same completed directory capture")
        if capture is Some(_) {
          break
        }
      }
      let result = capture.unwrap()
      assert_true(source.advance_capture(32, 576L) is Err(Unavailable))
      assert_true(source.verifies_transport(@rows.row_run_attempt(run)))
      let rows = @rows.row_capture_source(result).managed_capture_stage(
        "original directory observation",
      )
      assert_eq(@query.captured_source_row_count(rows), Some(2))
      assert_eq(held_files, 2)
      assert_true(
        source
        .close()
        .managed_capture_stage("completed listing transport close"),
      )
      let unrelated = file_listing_test_resource("first", Ref(true))
      guard unrelated.value is @admitted.Reference(foreign) else {
        fail("foreign File reference")
      }
      assert_eq(
        @admitted.reference_wire(reference),
        @admitted.reference_wire(foreign),
      )
      assert_true(
        source.borrow_file_keys(foreign, "v1") is Err(ForeignOriginal),
      )
      assert_true(
        source.borrow_file_keys(reference, "v2") is Err(ForeignOriginal),
      )
      let loan = source
        .borrow_file_keys(reference, "v1")
        .managed_capture_stage("same listing generation after physical close")
      assert_eq(loan.file.unwrap().name, "input-000.jsonl")
      assert_eq(loan.file.unwrap().media_type, "application/x-ndjson")
      let keyed_root = @files.open_root_in_current_read_context_with_custody(
        path,
        limits.diagnostic_ceiling,
      ).unwrap()
      let file = NativeFileReadObservation::from_listed_file(loan, keyed_root).unwrap()
      assert_eq(file.size().unwrap(), 3L)
      let reader = file.open_reader_with_custody().unwrap()
      file.check_listed_current().unwrap()
      assert_eq(reader.next(3).unwrap().bytes, b"abc")
      file.check_reader(reader).unwrap()
      reader.finish().unwrap()
      assert_false(source.retire_file_generations())
      assert_true(source.files is Some(_))
      assert_true(source.borrow_file_keys(reference, "v1") is Err(Unavailable))
      assert_true(file.check_listed_current() is Err(Unavailable))
      assert_true(file.check_reader(reader) is Err(Unavailable))
      reader.close().unwrap()
      keyed_root.close().unwrap()
      loan.return_after_cleanup()
      loan.return_after_cleanup()
      assert_true(source.retire_file_generations())
      assert_true(source.files is None)
      assert_true(source.borrow_file_keys(reference, "v1") is Err(Unavailable))
    }
  }
  assert_true(
    source.close().managed_capture_stage("first physical directory close"),
  )
  assert_true(source.stopped.val)
  assert_false(source.verifies_transport(@rows.row_run_attempt(run)))
  if opened_directory.val is Some(directory) {
    assert_true(directory.check_current() is Err(_))
  }
  original.val = None
  opened_directory.val = None
  @local.retire_installed_source_read(read).managed_capture_stage(
    "same installed Read retires after directory close",
  )
  @resources.settle_capacity(ledger, construction).managed_capture_stage(
    "directory fixture backing returns",
  )
}

///|
fn managed_listing_fixture_case(
  clock_mode : Int,
  query? : Bool = false,
  directory? : DirectoryListingTest? = None,
) -> Unit raise {
  let (prototype, temporary, fields) = file_listing_page_fixture()
  assert_true(@rows.discard_relation_document_original(temporary))
  let selection = {
    ..prototype.selection,
    directory: @env.get_env_var("ACTQL_TEST_INSTALLED_PROCESS_ROOT").unwrap(),
    name: "row-source-files",
  }
  let physical_provider = prepare_native_relation_file_provider(
    prototype.declaration,
    selection,
    prototype.limits,
  ).managed_capture_stage("actual original physical file projection")
  let declaration = managed_listing_fixture_declaration(
    if directory is Some(_) {
      2
    } else {
      1
    },
  )
  let live = Ref(true)
  let first = file_listing_test_resource("first", live)
  let second = file_listing_test_resource("second", live)
  guard first.value is @admitted.Reference(a) &&
    second.value is @admitted.Reference(b) else {
    fail("component Source references")
  }
  let issuer = @admitted.bind_reference_reissuer((contract, wire) => {
    if @admitted.reference_wire(a) == wire &&
      @admitted.reference_compatible(a, contract) {
      Some(a)
    } else if @admitted.reference_wire(b) == wire &&
      @admitted.reference_compatible(b, contract) {
      Some(b)
    } else {
      None
    }
  })
  let clock_calls = Ref(0)
  let active_capture : Ref[NativeRelationFileCapture?] = Ref(None)
  let reentrant_pending = Ref(false)
  let now_ms : (() -> Int64)? = if clock_mode == 0 {
    None
  } else {
    Some(() => {
      clock_calls.val += 1
      if clock_mode == 5 && active_capture.val is Some(capture) {
        reentrant_pending.val = capture.close() is Err(Unavailable)
      }
      if clock_calls.val > 1 && clock_mode == 2 {
        -1L
      } else if clock_calls.val > 1 && clock_mode == 3 {
        999L
      } else {
        1000L + clock_calls.val.to_int64()
      }
    })
  }
  let listing = prepare_native_relation_file_listing_provider(
    declaration,
    "files",
    physical_provider,
    fields,
    issuer,
    identity => {
      if identity == "first" {
        Ok(first)
      } else if identity == "second" {
        Ok(second)
      } else {
        Err(ForeignOriginal)
      }
    },
    now_ms~,
  ).managed_capture_stage("same Source listing provider original")
  let (wire, cid) = capture_fixture_environment(declaration)
  let environment = @publication_host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).managed_capture_stage("listing environment original")
  let contracts = @local.prepare_installed_sequence_contracts(
    capture_fixture_registry,
    capture_fixture_values,
    Some(capture_fixture_fragment),
    None,
  ).managed_capture_stage("listing sequence originals")
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).managed_capture_stage("listing compiler manifests")
  let program =
    #|{"version":"actql/0.1","id":"native-file-listing-capture","stages":[{"id":"acquire","inputs":{"remote":{"connector":"native-file-fixture","resource":"files","request":{"paths":null,"glob":null}}},"steps":[{"select":["resource","name"],"as":"captured"}],"results":{"rows":{"from":"captured","fields":["resource","name"]}}},{"id":"compute","inputs":{"input":{"result":{"stage":"acquire","result":"rows"}}},"steps":[{"filter":"name <> ''"},{"select":["resource","name"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["resource","name"]}}}],"results":{"rows":{"from":{"stage":"compute","result":"rows"}}}}
  let input = [1]
  let (arena, domain, execution, initial) = managed_capture_fixture_facility(
    input,
  )
  arena
  .enter_domain_retained_execution(execution)
  .managed_capture_stage("listing actual payload")
  let owner = managed_capture_fixture_work(
    arena,
    execution,
    initial,
    input,
    selection,
    declaration,
    listing.capacity(),
    environment,
    contracts,
    manifests,
    physical_provider.limits,
    // Exact authored body extent is supplied by the external namespace owner.
    242L,
    Some(physical_provider),
    listing=Some(listing),
    program=Some(program),
    clock_refusal=if clock_mode >= 2 { clock_mode } else { 0 },
    capture_observer=if clock_mode == 5 {
      Some(capture => active_capture.val = Some(capture))
    } else {
      None
    },
    query~,
    drive_directory_response=directory.map(mode => {
      (read, acquisition, ledger) => {
        managed_directory_response_fixture(
          read,
          acquisition,
          ledger,
          listing,
          physical_provider.limits,
          mode,
        )
      }
    }),
  )
  active_capture.val = None
  arena
  .close_domain_retained_execution(execution)
  .managed_capture_stage("listing physical child retirement")
  @local.retire_installed_managed_run(owner).managed_capture_stage(
    "listing original Run retirement",
  )
  arena
  .close_domain_after_owner_ack(domain)
  .managed_capture_stage("listing physical domain ACK")
  arena.try_close().managed_capture_stage("listing arena close")
  live.val = false
  if clock_mode == 1 {
    assert_true(clock_calls.val > 1)
  } else if clock_mode == 2 || clock_mode == 3 {
    assert_eq(clock_calls.val, 2)
  } else if clock_mode == 4 {
    assert_eq(clock_calls.val, 1)
  } else if clock_mode == 5 {
    assert_eq(clock_calls.val, 2)
    assert_true(reentrant_pending.val)
  }
}

///|
test "Native Source reentrant close keeps the active original call pending until it returns" {
  managed_listing_fixture_case(5)
}

///|
test "Native listing uses the SAME managed Plan ticket issuer and physical Ledger" {
  managed_listing_fixture_case(0)
}

///|
test "Native listing bound Host clock drives the SAME managed read without elapsed injection" {
  managed_listing_fixture_case(1)
}

///|
test "Native listing clock failure regression and replacement fence the original read without resampling" {
  for mode in [2, 3, 4] {
    managed_listing_fixture_case(mode)
  }
}

///|
test "Native managed Query listing preserves its original Plan issuer and physical Ledger" {
  managed_listing_fixture_case(1, query=true)
}

///|
test "Native directory sends two pages through its original installed Query and closes its Root" {
  managed_listing_fixture_case(0, query=true, directory=Some(FullRead))
}

///|
test "Native directory funding refusal consumes no original physical attempt" {
  managed_listing_fixture_case(
    0,
    query=true,
    directory=Some(InitialFundingRefusal),
  )
  managed_listing_fixture_case(
    0,
    query=true,
    directory=Some(ConstructionRefusal),
  )
}

///|
test "Native directory reentrant stop leaves its original Root outstanding until close" {
  managed_listing_fixture_case(
    0,
    query=true,
    directory=Some(CloseDuringSecondPage),
  )
}

///|
test "Native directory listing keeps a second witness funding refusal as primary until Root close" {
  managed_listing_fixture_case(
    0,
    query=true,
    directory=Some(SecondFileHoldRefusal),
  )
}

///|
test "Native directory close during capture preserves the original cleanup" {
  managed_listing_fixture_case(
    0,
    query=true,
    directory=Some(CloseDuringCapture),
  )
}
