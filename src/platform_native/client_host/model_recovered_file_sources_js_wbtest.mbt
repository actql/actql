///|
test "saved Model Project selection must survive input binding without fallback" {
  let cid = Some("sha256:" + "1".repeat(64))
  assert_true(verify_recovered_project_selection(cid, cid) is Ok(_))
  assert_true(verify_recovered_project_selection(None, None) is Ok(_))
  for
    pair in [(cid, None), (None, cid), (cid, Some("sha256:" + "2".repeat(64)))] {
    assert_true(
      verify_recovered_project_selection(pair.0, pair.1)
      is Err(WholeModelFile(RecoveredFileSelection)),
    )
  }
}

///|
test "saved Effect Model Query holdings keep the original Run and occurrence" {
  let definition = "sha256:" + "1".repeat(64)
  let declaration = relation_snapshot_fixture_declaration()
  let prepared = relation_snapshot_fixture_program(declaration)
  let (_, checked, _) = relation_snapshot_fixture_input(prepared, declaration)
  let capacity = @local.installed_pending_query_capture_capacity(
    checked, 0L, 0L,
  ).unwrap()
  let requirement = @planning.query_requirement_cid(checked)
  let read = (body, binding, fund) => {
    read_recovered_model_file_snapshot(
      body,
      binding,
      @local.RestoredQuery(checked, capacity),
      Some(declaration),
      fund,
    ).bind(received => {
      guard received
        is QueryModelFileSnapshot(snapshot, original, receiver, Some(listing)) &&
        physical_equal(original, checked) &&
        physical_equal(receiver, capacity) &&
        physical_equal(listing, declaration) else {
        return Err(@local.ClientSourceCaptureIssue::BindingMismatch)
      }
      Ok(snapshot)
    })
  }
  let body = (index, rows) => {
    @utf8.encode(
      (
        $|{"binding":"\{definition}/\{index}","completed_at":"2026-12-28T00:00:01.000Z","descriptor":"original descriptor","input_logical":"original logical","requirement_cid":"\{requirement}","rows":\{rows},"source_evidence":"original Source evidence","started_at":"2026-12-28T00:00:00.000Z","version":"actql-model-query-source-capture/0.1"}
      ),
    )
  }
  let first = body(
    0,
    (
      #|["first"]
    ),
  )
  let second = body(
    1,
    (
      #|["second"]
    ),
  )
  let fund = fn(
    bytes,
    nodes,
    depth,
  ) -> Result[Unit, @local.ClientSourceCaptureIssue] {
    if bytes > 0 && nodes > 0 && depth == 2 {
      Ok(())
    } else {
      Err(BindingMismatch)
    }
  }
  let left = read(first, definition + "/0", fund).unwrap()
  let right = read(second, definition + "/1", fund).unwrap()
  assert_eq(left.binding, definition + "/0")
  assert_eq(left.requirement_cid, requirement)
  assert_eq(left.rows, ["first"])
  assert_eq(right.rows, ["second"])
  assert_eq(right.descriptor, "original descriptor")
  assert_eq(right.logical, "original logical")
  assert_eq(right.evidence, "original Source evidence")
  assert_eq(right.started, "2026-12-28T00:00:00.000Z")
  assert_eq(right.completed, "2026-12-28T00:00:01.000Z")
  let later = "2026-12-28T00:00:01.001Z"
  for source in [left, right] {
    for entered in [source.completed, later] {
      assert_eq(
        effect_model_capture_completion(source.completed, entered, keyed=false),
        Some(source.completed),
      )
    }
    assert_eq(
      effect_model_capture_completion(source.completed, later, keyed=true),
      Some(later),
    )
    for keyed in [false, true] {
      assert_true(
        effect_model_capture_completion(
          source.completed,
          source.started,
          keyed~,
        )
        is None,
      )
    }
  }
  assert_true(read(second, definition + "/0", fund) is Err(BindingMismatch))
  assert_true(
    read(first, "sha256:" + "3".repeat(64) + "/0", fund) is Err(BindingMismatch),
  )
  assert_true(
    read(first, definition + "/0", (_, _, _) => {
      Err(RecoveryWorkFunding(Preparation(Resource(ExecutionLimit))))
    })
    is Err(RecoveryWorkFunding(Preparation(Resource(ExecutionLimit)))),
  )
  assert_true(
    read(body(0, "[42]"), definition + "/0", fund) is Err(BindingMismatch),
  )
  let foreign = @utf8.encode(
    @utf8.decode(first).replace(old=requirement, new="sha256:" + "2".repeat(64)),
  )
  assert_true(read(foreign, definition + "/0", fund) is Err(BindingMismatch))
}

///|
#cfg(target="js")
test "saved Model borrows only the single HTTPS Site of the adopted operator Read" {
  let (path, sources, originals) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  let environment = source_policy_environment()
  let first = sources.originals[0]
  guard first.profile is SiteProfile(site) else { fail("expected Site") }
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    check_funded_adoption_settings_read(journal, issue, originals)
    let (
      admitted,
      reused,
      no_shared_site,
      duplicate,
      changed,
      pair_current,
      pair_changed,
      replay,
    ) = journal
      .with_original_read(_ => {
        let operator = journal.adopted_operator_https_source_in_original_read(
          sources, "operator", environment,
        )
        let select = () => {
          journal.adopted_model_source_in_original_read("operator")
        }
        let admitted = journal.adopted_sdk_source_in_original_read() is Ok(None) &&
          operator
          is Ok(Some({ source: Some(original), https_sites: Some([_]), .. })) &&
          select() is Ok(Some(borrowed)) &&
          physical_equal(original, borrowed)
        let (reused, no_shared_site) = match operator {
          Ok(Some(context)) =>
            (
              context.https_sites is Some(original) &&
              journal.shared_http_site_documents_in_original_read(context)
              is Ok(Some(loan)) &&
              physical_equal(original, loan),
              journal.shared_http_site_documents_in_original_read({
                ..context,
                https_sites: None,
              })
              is Ok(None),
            )
          _ => (false, false)
        }
        sources.originals.push(first)
        // Keep the selected primary unchanged; only the second adopted
        // document differs. No continuation may borrow this pair.
        sources.originals[1] = NativeLocalSourceInstallation::from_site({
          ..site,
          name: "site.json",
          body: b"{}",
        })
        let pair_current = journal.read_adopted_source_material(
          sources, "operator", false,
        )
        sources.originals[1] = NativeLocalSourceInstallation::from_site({
          ..site,
          name: "site.json",
          body: b"{ }",
        })
        let pair_changed = journal.read_adopted_source_material(
          sources, "operator", false,
        )
        let replay = journal
          .adopted_operator_https_source_in_original_read(
            sources, "operator", environment,
          )
          .bind(original => {
            journal.recovery_site_originals_in_original_read(
              original,
              NativeLocalRegisteredEffectCheck::without_mappings(environment),
            )
          })
        sources.originals[1] = first
        let duplicate = select()
        ignore(sources.originals.pop())
        sources.originals[0] = NativeLocalSourceInstallation::from_site({
          ..site,
          body: b"{}",
        })
        let changed = select()
        sources.originals[0] = first
        (
          admitted, reused, no_shared_site, duplicate, changed, pair_current, pair_changed,
          replay,
        )
      })
      .unwrap()
    assert_true(admitted)
    assert_true(reused)
    assert_true(no_shared_site)
    assert_true(pair_current is Ok(None))
    assert_true(pair_changed is Err(SourceChanged))
    assert_true(replay is Err(SourceChanged))
    assert_true(duplicate is Ok(None))
    assert_true(changed is Err(SourceChanged))
  })
}

///|
#cfg(target="js")
test "registered Effect checks and recovery lend Site originals on the same Read" {
  let environment = source_policy_environment()
  let runtime = local_runtime_empty(None)
  defer runtime.close().unwrap()
  for adopted_site in [true, false] {
    let (path, sources, originals) = funded_adoption_settings_fixture(
      environment_bytes=2,
      inventory_bytes=256,
    )
    let installed = if adopted_site {
      sources
    } else {
      { ..sources, originals: [], }
    }
    with_funded_adoption_settings(path, installed, true, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, originals)
      let visibility = (_, _) => false
      let metadata = journal.lend_original_read_metadata().unwrap()
      let (checked, direct_site, request_site, foreign, swapped) = journal
        .with_original_read(
          _ => {
            let current = journal.effect_site_read_owner()
            let context : NativeLocalAdoptedRequestEnvironment = {
              source: Some(installed),
              environment,
              https_sites: None,
              registered_effect: None,
            }
            let direct = journal
              .registered_effect_check_in_original_read(
                runtime, environment, visibility,
              )
              .unwrap()
            let request = journal
              .registered_effect_request_environment_in_original_read(
                runtime, context, visibility,
              )
              .unwrap()
            let checked = request.registered_effect.unwrap()
            let copy = { ..installed, originals: installed.originals.copy(), }
            let foreign = journal.recovered_model_site_descriptions({
                ..request,
                source: Some(copy),
              })
              is Err(CustodyLost) &&
              journal.recovery_site_originals_in_original_read(
                Some({ ..request, source: Some(copy), }),
                checked,
              )
              is Err(CustodyLost)
            let swapped = journal.recovery_site_originals_in_original_read(
                Some(request),
                direct,
              )
              is Err(CustodyLost)
            (
              checked,
              direct.sites_for_source_read(current) is Ok(NoPublishedSites),
              checked.sites_for_source_read(current) is Ok(NoPublishedSites),
              foreign,
              swapped,
            )
          },
          retained_metadata=metadata,
        )
        .unwrap()
      assert_true(foreign && swapped)
      assert_eq(direct_site, adopted_site)
      assert_eq(request_site, adopted_site)
      assert_true(journal.return_original_read_metadata(metadata))
      let other = journal.lend_original_read_metadata().unwrap()
      let refused = journal
        .with_original_read(
          _ => {
            checked.sites_for_source_read(journal.effect_site_read_owner())
            is Err(CustodyLost)
          },
          retained_metadata=other,
        )
        .unwrap()
      assert_true(refused)
      assert_true(journal.return_original_read_metadata(other))
    })
  }
}

///|
test "saved Model listing lends only its original Project View reference scope" {
  let original = @host.admit_client_project_connections(
      (
        #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data"}}}
      ),
    )
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    .unwrap()
  let issue = root => {
    original
    .prepare_catalog_specification(root, project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  }
  let catalog = issue("/project/data")
  let other = issue("/other-project/data")
  let same_cid_foreign_catalog = issue("/project/data")
  let expected_scope = "sha256:" + "2".repeat(64)
  let recovered : NativeRecoveredProjectListings = {
    selection: "sha256:" + "1".repeat(64),
    catalogs: [{ catalog, content_version: false, }],
  }
  let declaration = catalog.declaration
  let listing = declaration.views
    .iter()
    .find_first(view => view.resource == "files")
    .unwrap()
  let contents = declaration.views
    .iter()
    .find_first(view => view.resource == "contents")
    .unwrap()
  let selected = recovered
    .reference_scope(
      declaration,
      listing.source_ref,
      listing.view_cid,
      expected_scope,
    )
    .unwrap()
  assert_eq(selected.authority_scope_cid, expected_scope)
  assert_eq(selected.provider_identity_cid, catalog.scope_cid)
  assert_eq(selected.boundary_cid, catalog.scope_cid)
  assert_eq(selected.resource_kind, "file")
  assert_true(
    recovered.reference_scope(
      declaration,
      listing.source_ref,
      contents.view_cid,
      expected_scope,
    )
    is None,
  )
  assert_true(
    recovered.reference_scope(
      declaration,
      contents.source_ref,
      contents.view_cid,
      expected_scope,
    )
    is None,
  )
  for foreign in [other, same_cid_foreign_catalog] {
    assert_true(
      recovered.reference_scope(
        foreign.declaration,
        listing.source_ref,
        listing.view_cid,
        expected_scope,
      )
      is None,
    )
  }
}

///|
test "Project contents lends the admitted listing and response profile only to its owning Read" {
  let connection = @host.admit_client_project_connections(
      (
        #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data"}}}
      ),
    )
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    .unwrap()
  let issue = () => {
    connection
    .prepare_catalog_specification("/project/data", project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  }
  let original = issue()
  let mut requested = 0L
  let mut retained = 0L
  let mut physical = None
  let bytes = @execution.preparation_representation_cost
  fn reserve(fits : Bool) -> Result[Unit, NativeLocalFilePreparationIssue] {
    if fits {
      Ok(())
    } else {
      Err(Authority(Journal(CapacityExceeded)))
    }
  }
  assert_true(
    original.bind_content_profile(
      (peak, held) => {
        requested = bytes(peak).unwrap()
        retained = bytes(held).unwrap()
        physical = native_read_construction_placement(peak)
        reserve(false)
      },
      Environment,
    )
    is Err(Authority(Journal(CapacityExceeded))),
  )
  assert_true(requested > retained && retained > 0L)
  let placement = physical.unwrap()
  if @resources.has_managed_allocator_placement() {
    assert_true(placement > 0L && placement < requested)
  } else {
    assert_eq(placement, 0L)
  }
  let short = (peak, _) => reserve(bytes(peak).unwrap() <= requested - 1L)
  let exact = (peak, held) => {
    reserve(bytes(peak) == Some(requested) && bytes(held) == Some(retained))
  }
  assert_true(
    original.bind_content_profile(short, Environment)
    is Err(Authority(Journal(CapacityExceeded))),
  )
  let catalog = original.bind_content_profile(exact, Environment).unwrap()
  assert_true(
    catalog.bind_content_profile((_, _) => reserve(true), Environment)
    is Err(Environment),
  )
  // The Catalog owns the CSV Views. Binding the contents codec only
  // decodes the same contents wire, even with sibling tables installed.
  let with_csv = @host.admit_client_project_connections(
      (
        #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64","score":"int64"},"key":["id"]},"other":{"path":"other.csv","columns":{"id":"int64","score":"int64"},"key":["id"]}}}}}
      ),
    )
    .unwrap()
    .funded_local_files(0, 100, 2, _ => Ok(()), issue => issue)
    .unwrap()
    .prepare_catalog_specification("/project/data", project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  assert_eq(
    with_csv.declaration.views.length(),
    original.declaration.views.length() + 2,
  )
  assert_true(
    with_csv.bind_content_profile(short, Environment)
    is Err(Authority(Journal(CapacityExceeded))),
  )
  let bound = with_csv.bind_content_profile(exact, Environment).unwrap()
  assert_eq(bound.declaration.catalog_cid, with_csv.declaration.catalog_cid)
  let other = issue().bind_content_profile(exact, Environment).unwrap()
  let declaration = catalog.declaration
  let listing = declaration.views
    .iter()
    .find_first(v => v.resource == "files")
    .unwrap()
  let content = declaration.views
    .iter()
    .find_first(v => v.resource == "contents")
    .unwrap()
  let selected : NativeRecoveredProjectListings = {
    selection: "sha256:" + "1".repeat(64),
    catalogs: [{ catalog, content_version: false, }],
  }
  let run = NativeLocalFileRun::new()
  run.recovered_project_listings = Some(selected)
  let origins = run.model_listing_origins(None)
  let matches = effect_lookup_selection(origins).unwrap()
  assert_true(
    matches(
      listing.source_ref,
      listing.view_cid,
      content.source_ref,
      content.view_cid,
    ),
  )
  assert_false(
    matches(
      listing.source_ref,
      content.view_cid,
      content.source_ref,
      content.view_cid,
    ),
  )
  assert_false(
    matches(
      listing.source_ref,
      listing.view_cid,
      content.source_ref,
      listing.view_cid,
    ),
  )
  let profile = @rows.row_declaration_file_read_profile(
    declaration,
    content.source_ref,
  ).unwrap()
  assert_true(
    @rows.row_declaration_file_read_physical_source(declaration, profile)
    is Some(_),
  )
  assert_true(
    @rows.row_declaration_file_read_physical_source(other.declaration, profile)
    is None,
  )
  let prepared = relation_snapshot_fixture_program(
    relation_snapshot_fixture_declaration(),
  )
  let request = @host.prepare_client_request_identity(
    prepared,
    "sha256:" + "2".repeat(64),
    "saved-listing-occurrence",
    @host.source_free_caller_input_intent_cid(),
  ).unwrap()
  let origin = origins
    .content_origin(content.source_ref, content.view_cid)
    .unwrap()
  let wire = @publication.publication_contract_json(profile)
  let restored = @publication.admit_file_read_profile_contract(
    wire, 16384, 1024, 20,
  ).unwrap()
  assert_false(physical_equal(profile, restored))
  let (current, physical) = origin.resolve_read_profile(restored).unwrap()
  assert_true(physical_equal(current, profile))
  assert_eq(
    physical,
    @rows.row_declaration_file_read_physical_source(declaration, profile).unwrap(),
  )
  assert_true(
    registered_native_model_content_origin(
      declaration,
      content.source_ref,
      listing.view_cid,
    )
    is None,
  )
  guard @json.parse(wire) is Object(body) else { fail("adopted read profile") }
  body.remove(@publication.publication_contract_identity_field(profile))
  |> ignore
  body["request_schema_cid"] = Json::string("sha256:" + "b".repeat(64))
  let foreign = @publication.seal_publication_contract(
    @publication.publication_contract_name(profile),
    Json::object(body).stringify(),
    16384,
    1024,
    20,
  ).unwrap()
  assert_true(origin.resolve_read_profile(foreign) is None)
  let original_listing : NativeRecoveredSourceView = {
    reference: listing.source_ref,
    cid: listing.view_cid,
    declaration: Some(declaration),
  }
  let selected_listing = Ok(Some(original_listing))
  let unrelated = Ok(
    Some({
      ..original_listing,
      reference: content.source_ref,
      cid: content.view_cid,
    }),
  )
  let select = (
    inputs : Array[Result[NativeRecoveredSourceView?, Unit]],
    slots : Array[Int32?],
  ) => {
    origins.select_lookup_listing(
      origin,
      slots.iter(),
      index => inputs[index],
      request,
      () => true,
    )
  }
  assert_true(
    select([Ok(None), unrelated, selected_listing], [Some(0), Some(1), Some(2)])
    is Some((2, _, _)),
  )
  // The later Source remains unopened and is outside this Lookup's left.
  // Its slot is never passed to the saved-view loader.
  assert_true(select([selected_listing, Err(())], [Some(0)]) is Some((0, _, _)))
  assert_true(select([selected_listing, Err(())], [Some(0), Some(1)]) is None)
  assert_true(select([selected_listing], [None]) is None)
  assert_true(select([Ok(None), unrelated], [Some(0), Some(1)]) is None)
  assert_true(
    select([selected_listing, selected_listing], [Some(0), Some(1)]) is None,
  )
  assert_true(
    select(
      [Ok(Some({ ..original_listing, declaration: Some(other.declaration), }))],
      [Some(0)],
    )
    is None,
  )
  let ambiguous : NativeLocalListingOrigins = {
    project: Some({
      ..selected,
      catalogs: [
        { catalog, content_version: false, },
        { catalog: other, content_version: false, },
      ],
    }),
    declared: None,
  }
  assert_true(
    ambiguous.content_origin(content.source_ref, content.view_cid) is None,
  )
}

///|
fn declared_model_listing_fixture() -> LocalProjectMockSourceDeclaration {
  // The installed mock template supplies listing and content in the same declaration.
  let entry =
    #|{"views":[{"resource":"files","resource_kind":"file","data_classification":"internal","schema":{"resource":{"type":"resource_ref","resource_kind":"file","nullable":false},"version":{"type":"string","nullable":false},"name":{"type":"string","nullable":false},"path":{"type":"string","nullable":true},"media_type":{"type":"string","nullable":true},"size_bytes":{"type":"number","nullable":true},"modified_at":{"type":"timestamp","nullable":true}},"request_schema":{"type":"object","nullable":false,"additional_properties":false,"fields":{"paths":{"type":"array","nullable":true,"items":{"type":"string","nullable":false}},"glob":{"type":"string","nullable":true}}},"acquisition":{"kind":"scan","authority":"read_metadata"}},{"resource":"contents","resource_kind":"file","data_classification":"internal","schema":{"resource":{"type":"resource_ref","resource_kind":"file","nullable":false},"version":{"type":"string","nullable":false},"content":{"type":"content_ref","media_type":"text/plain","nullable":false}},"request_schema":{"type":"object","nullable":false,"additional_properties":false,"fields":{"resource":{"type":"resource_ref","resource_kind":"file","nullable":false},"version":{"type":"string","nullable":false}}},"acquisition":{"kind":"fetch","authority":"read_content","correlation":{"request_fields":["resource","version"],"response_fields":["resource","version"],"identity":["resource","version"],"cardinality":"one"}}}],"query_aliases":[{"name":"records.files","resource":"files","request":{"paths":null,"glob":null}},{"name":"records.contents","resource":"contents"}],"data":[{"resource":"files","items_path":["records","files","rows"],"key_path":["records","files","key"],"primary_identity":"id","schema":{"id":{"type":"string","nullable":false},"name":{"type":"string","nullable":false},"version":{"type":"string","nullable":false},"media_type":{"type":"string","nullable":false},"content_utf8":{"type":"string","nullable":false}}}],"file_bindings":[{"listing_resource":"files","content_resource":"contents","data_resource":"files","identity_field":"id","name_field":"name","version_field":"version","media_type_field":"media_type","content_utf8_field":"content_utf8"}]}
  prepare_local_project_file_declaration(
    "records",
    "local-file",
    "{\"connections\":{\"records\":" + entry + "}}",
    entry,
    "/fixture/records.json",
  ).unwrap()
}

///|
test "declared listing lends its rebound Model profile and physical evidence without opening the file" {
  let source = declared_model_listing_fixture()
  let file = local_project_mock_file_source(source, "sha256:" + "a".repeat(64)).unwrap()
  let (_, binding) = file._retained_listings[0]
  let listing = binding.listing
  let content = binding.content
  let run = NativeLocalFileRun::new()
  run.declarations = Some(
    native_local_project_file_sources([source], Some([file])),
  )
  let origins = run.model_listing_origins(None)
  let mock = local_project_mock_file_source(source, "sha256:" + "b".repeat(64)).unwrap()
  let mock_origins = run.model_listing_origins(Some([mock]))
  assert_true(
    effect_lookup_selection(mock_origins).unwrap()(
      listing.source_ref,
      listing.view_cid,
      content.source_ref,
      content.view_cid,
    ),
  )
  let selected_mock = mock_origins
    .content_origin(content.source_ref, content.view_cid)
    .unwrap()
  assert_true(
    selected_mock.declared is Some((chosen, _)) && physical_equal(chosen, mock),
  )
  let matches = effect_lookup_selection(origins).unwrap()
  assert_true(
    matches(
      listing.source_ref,
      listing.view_cid,
      content.source_ref,
      content.view_cid,
    ),
  )
  assert_false(
    matches(
      listing.source_ref,
      content.view_cid,
      content.source_ref,
      content.view_cid,
    ),
  )
  assert_false(
    matches(
      listing.source_ref,
      listing.view_cid,
      content.source_ref,
      listing.view_cid,
    ),
  )
  let original = origins
    .content_origin(content.source_ref, content.view_cid)
    .unwrap()
  assert_true(
    physical_equal(original.declaration, source._retained_declaration),
  )
  assert_true(
    original.declared is Some((chosen, _)) && physical_equal(chosen, file),
  )
  assert_true(
    physical_equal(original.profile, binding._retained_read_profile.contract()),
  )
  let restored = @publication.admit_file_read_profile_contract(
    @publication.publication_contract_json(original.profile),
    16384,
    1024,
    20,
  ).unwrap()
  assert_false(physical_equal(original.profile, restored))
  let (current, physical) = original.resolve_read_profile(restored).unwrap()
  assert_true(
    physical_equal(current, binding._retained_read_profile.contract()),
  )
  assert_eq(
    physical,
    binding._retained_read_profile.physical_source_body().unwrap(),
  )
  let duplicate = { ..origins, declared: Some([file, file]), }
  assert_false(
    effect_lookup_selection(duplicate).unwrap()(
      listing.source_ref,
      listing.view_cid,
      content.source_ref,
      content.view_cid,
    ),
  )
}

///|
fn declared_model_listing_recovery_fixture(
  current : () -> Bool,
) -> (LocalProjectMockFileSource, @values.ReferenceIssuer) raise {
  let source = declared_model_listing_fixture()
  let declared_authority = "sha256:" + "a".repeat(64)
  let request = @host.prepare_client_request_identity(
    relation_snapshot_fixture_program(relation_snapshot_fixture_declaration()),
    "sha256:" + "b".repeat(64),
    "saved-declared-listing",
    @host.source_free_caller_input_intent_cid(),
  ).unwrap()
  assert_true(
    @host.client_request_authority_scope_cid(request) != declared_authority,
  )
  let live = local_project_mock_file_source(source, declared_authority).unwrap()
  let restored = local_project_mock_file_source(source, declared_authority).unwrap()
  assert_true(restored.references.known is Some([]))
  let (_, binding) = restored._retained_listings[0]
  let origins : NativeLocalListingOrigins = {
    project: None,
    declared: Some([restored]),
  }
  let issuer = origins
    .reference_issuer_for_snapshot(
      {
        reference: binding.listing.source_ref,
        cid: binding.listing.view_cid,
        declaration: Some(source._retained_declaration),
      },
      request,
      current,
    )
    .unwrap()
  (live, issuer)
}

///|
fn declared_model_listing_saved_reference(
  file : LocalProjectMockFileSource,
) -> @values.ReferenceValue {
  let (_, binding) = file._retained_listings[0]
  let issued = file.references
    .observe_identity(
      file._retained_issuer,
      file._retained_contract,
      binding,
      "original-file",
    )
    .unwrap()
  guard issued.value is @values.Reference(reference) else {
    abort("expected a File ResourceRef")
  }
  reference
}

///|
test "saved declared File reference uses the declaration authority and remains subject to current access" {
  let current = Ref(true)
  let (live, issuer) = declared_model_listing_recovery_fixture(() => current.val)
  let original = declared_model_listing_saved_reference(live)
  let wire = @values.reference_wire(original)
  let read = () => {
    @values.issue_reference(issuer, live._retained_contract, wire, {
      max_bytes: @utf8.encode(wire).length(),
      max_nodes: @values.reference_wire_nodes(original),
      max_depth: 1,
      max_text_units: wire.length(),
    })
  }
  let restored = read().unwrap()
  guard restored.value is @values.Reference(reference) else {
    fail("expected restored File ResourceRef")
  }
  assert_eq(@values.reference_wire(reference), wire)
  assert_true(@values.reference_available(reference))
  current.val = false
  assert_false(@values.reference_available(reference))
  assert_true(read() is Err(Unauthorized))
}

///|
test "saved declared File reference rejects the same identity issued under another declaration authority" {
  let (live, issuer) = declared_model_listing_recovery_fixture(() => true)
  let other = local_project_mock_file_source(
    live._retained_original,
    "sha256:" + "c".repeat(64),
  ).unwrap()
  let original = declared_model_listing_saved_reference(live)
  let foreign = declared_model_listing_saved_reference(other)
  assert_eq(
    @values.reference_identity_cid(foreign),
    @values.reference_identity_cid(original),
  )
  let wire = @values.reference_wire(foreign)
  assert_true(wire != @values.reference_wire(original))
  assert_true(
    @values.issue_reference(issuer, live._retained_contract, wire, {
      max_bytes: @utf8.encode(wire).length(),
      max_nodes: @values.reference_wire_nodes(foreign),
      max_depth: 1,
      max_text_units: wire.length(),
    })
    is Err(IssuerRejected),
  )
}

///|
test "Lookup page adoption follows the committed slot and its own batch after original retirement" {
  let source : NativeBoundSourceStart = {
    run_definition_cid: "sha256:" + "7".repeat(64),
    ordinal: 0,
    address: @strategy_view.LookupInput(stage=0, input=0, step=0),
    revision: 1L,
  }
  let later : NativeBoundSourceStart = {
    ..source,
    ordinal: 1,
    address: @strategy_view.LookupInput(stage=0, input=1, step=1),
    revision: 2L,
  }
  let entry = (slot, index, source) => NativeMockLookupJournalEntry::{
    slot_cid: slot,
    source,
    activation: Recorded(index),
    attempted: true,
    activation_body: Some(@utf8.encode(slot)),
    activation_revision: Some(1L),
    _retained_page: None,
    page_attempted: false,
    page_recorded: false,
  }
  let first = entry("first", 0, source)
  let second = entry("second", 1, source)
  let next = entry("next", 0, later)
  let entries = [first, second, next]
  for original in [first, second, next] {
    let index = if physical_equal(original, second) { 1 } else { 0 }
    assert_true(
      physical_equal(
        recorded_lookup_page_entry(
          entries,
          original.slot_cid,
          original.source,
          index,
        ).unwrap(),
        original,
      ),
    )
    assert_true(
      recorded_lookup_page_entry(
        entries,
        original.slot_cid,
        original.source,
        index + 1,
      )
      is None,
    )
  }
  assert_true(recorded_lookup_page_entry(entries, "foreign", source, 0) is None)
  assert_true(recorded_lookup_page_entry(entries, "first", later, 0) is None)
  assert_true(recorded_lookup_page_entry(entries, "next", source, 0) is None)
  assert_false(first.recorded_for(later, 0))
  first.page_attempted = true
  assert_true(recorded_lookup_page_entry(entries, "first", source, 0) is None)
  first.page_recorded = true
  assert_true(recorded_lookup_page_entry(entries, "first", source, 0) is None)
  assert_true(
    physical_equal(
      recorded_lookup_page_entry(entries, "next", later, 0).unwrap(),
      next,
    ),
  )
}

///|
#cfg(target="js")
test "Project Catalog keeps malformed CSV columns distinct from Read funding" {
  let connections = @host.admit_client_project_connections(
    (
      #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"wrong-type"}}}}}}
    ),
  ).unwrap()
  let (path, sources, originals) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  with_funded_adoption_settings(path, sources, true, (journal, issue) => {
    check_funded_adoption_settings_read(journal, issue, originals)
    let malformed = journal
      .with_original_read(_ => {
        journal.prepare_project_file_catalogs(connections, path, _ => true)
        is Err(Environment)
      })
      .unwrap()
    assert_true(malformed)
  })
}
