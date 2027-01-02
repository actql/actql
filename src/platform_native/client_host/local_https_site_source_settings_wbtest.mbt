///|
test "HTTPS Site configuration retains its provider wire and needs its selected Site document" {
  let profile = "{ \"version\": \"actql-installed-notion-source/0.1\" }"
  let body = Json::object({
    "version": "actql-config/0.1",
    "native": {
      "source": {
        "kind": "https_site",
        "profile_wire": Json::string(profile),
        "site_file": "notion-site.json",
      },
    },
  }).stringify()
  let original = @utf8.encode(body)
  let source = admit_native_local_source_original("source.json", original)
  guard source.profile is SiteProfile(site) else {
    fail("selected HTTPS Site original")
  }
  assert_eq(site.sites[0].profile_wire, profile)
  assert_eq(
    site.sites[0].profile_version,
    Some("actql-installed-notion-source/0.1"),
  )
  assert_eq(source.original_configuration(), ("source.json", original))
  assert_true(source.site_file_is_selected(["notion-site.json"]))
  assert_false(source.site_file_is_selected(["foreign-site.json"]))
}

///|
test "adopted HTTPS Source settings enforce their exact byte and JSON bounds" {
  let configuration = (profile : String) => {
    Json::object({
      "version": "actql-config/0.1",
      "native": {
        "source": {
          "kind": "https_site",
          "profile_wire": Json::string(profile),
          "site_file": "site.json",
        },
      },
    }).stringify()
  }
  let body = configuration("{\"version\":\"actql-test-source/0.1\"}")
  let original = body + " ".repeat(65536 - body.length())
  let bytes = @utf8.encode(original)
  assert_eq(bytes.length(), 65536)
  let source = admit_native_local_source_original("source.json", bytes)
  assert_eq(source.original_configuration(), ("source.json", bytes))
  let funded_single = try {
    admit_native_local_source_original(
      "source.json",
      @utf8.encode(original + " "),
      funding=(_, _) => true,
    )
    |> ignore
    "accepted"
  } catch {
    NativeLocalOperatorSettingsIssue(issue) => issue
  }
  assert_eq(funded_single, "LocalSourceConfigurationByteLimit")
  for
    (wire, expected) in [
      (original + " ", "LocalSourceConfigurationByteLimit"),
      ("", "LocalInputNotAdmitted"),
      (configuration(""), "InvalidLocalSourceInstallation"),
      (configuration("{\"version\":"), "LocalInputNotAdmitted"),
    ] {
    let actual = try {
      admit_native_local_source_original("source.json", @utf8.encode(wire))
      |> ignore
      "accepted"
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    }
    assert_eq(actual, expected)
  }
}

///|
test "HTTPS Site configuration rejects paths and reserved originals" {
  for
    name in [
      "/tmp/site.json", "../site.json", "elsewhere/site.json", "source.json", "host.json",
    ] {
    let body = Json::object({
      "version": "actql-config/0.1",
      "native": {
        "source": {
          "kind": "https_site",
          "profile_wire": "{}",
          "site_file": Json::string(name),
        },
      },
    }).stringify()
    let refused = Ok(
      admit_native_local_source_installation("source.json", body),
    ) catch {
      issue => Err(issue)
    }
    assert_true(
      refused
      is Err(
        NativeLocalOperatorSettingsIssue(
          "InvalidLocalHttpsSiteSourceInstallation",
        ),
      ),
    )
  }
}

///|
test "adopted HTTPS Site aliases lower SQL against the same checking Catalog" {
  let declaration = relation_snapshot_fixture_declaration()
  let (wire, cid) = relation_snapshot_fixture_environment(declaration)
  let environment = @host.admit_client_check_environment(
    wire,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let view = declaration.views[0]
  for source_ref in [view.source_ref, "connector://uninstalled/main/records#v"] {
    let profile : Json = {
      "name": "日本語",
      "queryAliases": [
        {
          "name": "fixture.records",
          "sourceRef": Json::string(source_ref),
          "sourceViewContractCid": Json::string(view.view_cid),
          "schemaContractCid": Json::string(view.carrier_schema_cid),
        },
      ],
    }
    let selected : Json = {
      "version": "actql-config/0.1",
      "native": {
        "source": {
          "kind": "https_site",
          "profile_wire": Json::string(profile.stringify()),
          "site_file": "site.json",
        },
      },
    }
    let publish = fn(text : String) raise {
      let original = admit_native_local_source_original(
        "source.json",
        @utf8.encode(text),
      )
      guard original.profile is SiteProfile(_) else {
        fail("adopted HTTPS Site")
      }
      let publication = native_local_request_source_publication(
        environment,
        None,
        installed=Some({ originals: [original], row_read_bindings: None, }),
      )
      (original, publication)
    }
    let text = selected.stringify()
    let (original, publication) = publish(text)
    if source_ref == view.source_ref {
      let (prepared, body) = publication.unwrap()
      let (changed, changed_publication) = publish(
        text.replace(old="fixture.records", new="fixture.entries"),
      )
      let (_, changed_body) = changed_publication.unwrap()
      assert_true(
        @source_publication.prepared_published_query_environment_publication_matches(
          prepared, environment, body,
        ),
      )
      assert_false(
        @source_publication.prepared_published_query_environment_publication_matches(
          prepared, environment, changed_body,
        ),
      )
      // Keep the file generation and length fixed to isolate the alias bytes.
      let crypto = epoch_test_crypto()
      let manifest_cid = fn(source : NativeLocalSourceInstallation) {
        let (name, bytes) = source.original_configuration()
        let file = select_native_local_configuration_file(
          name,
          bytes,
          {
            device: 1UL,
            inode: 2UL,
            size: @utf8.encode(text).length().to_int64(),
          },
          crypto,
        ).unwrap()
        let settings = @host.prepare_client_local_journal_settings_original(
          [file.original],
          None,
        ).unwrap()
        local_adoption_digest(crypto, settings.manifest()).unwrap()
      }
      assert_true(manifest_cid(original) != manifest_cid(changed))
      let (lowered, _) = @source_publication.lower_prepared_published_query(
        prepared,
        environment,
        "SELECT id FROM fixture.records",
        @frontend.Sql,
        None,
      ).unwrap()
      assert_true(lowered.program is Some(_))
    } else {
      assert_true(publication is Err(Publication(_)))
    }
  }
}

///|
let installed_source_inventory_profile_version : String = "actql-installed-github-source/0.1"

///|
let inventory_site_files : (String, String) = (
  "github-site.json", "github-site-copy.json",
)

///|
fn https_inventory_operator(first : Json, second : Json) -> String {
  let operator : Json = {
    "account_config": "account.json",
    "version": "actql-config/0.1",
    "native": {
      "local": {
        "account_id": "operator",
        "principal": "operator",
        "connection": "cli",
        "state_parent": "/test/local",
        "state_name": "state",
        "managed_root": "/test/local",
        "sqlite_library": "/test/libsqlite.dylib",
        "signature_library": "/test/libcrypto.dylib",
        "submission_ttl_ms": 60000,
        "journal_record_limit": 8,
        "journal_snapshot_bytes": 8388608,
        "installation_files": [
          "github-site-copy.json", "github-site.json", "profile.json", "read-installation.json",
          "retention.json", "run-installation.json", "runtime.json", "store.json",
        ],
        "source_file": "config.json",
      },
      "source": { "kind": "https_site", "sites": [first, second] },
    },
  }
  operator.stringify()
}

///|
test "adopted HTTPS inventory retains both exact Site selections" {
  let selection = (connector : String, file : String) => {
    let provider : Json = {
      "version": Json::string(installed_source_inventory_profile_version),
      "connectorId": Json::string(connector),
    }
    let site_selection : Json = {
      "site_file": Json::string(file),
      "profile_wire": Json::string(provider.stringify()),
    }
    site_selection
  }
  let first = selection("gh-hello", inventory_site_files.0)
  let second = selection("gh-copy", inventory_site_files.1)
  let configured = (sites : Array[Json]) => {
    let body : Json = {
      "version": "actql-config/0.1",
      "native": {
        "source": { "kind": "https_site", "sites": Json::array(sites) },
      },
    }
    body.stringify()
  }
  let wire = @utf8.encode(configured([first, second]))
  let original = admit_native_local_source_original("source.json", wire)
  guard original.profile is SiteProfile(site) else {
    fail("selected HTTPS Site inventory")
  }
  assert_eq(original.original_configuration(), ("source.json", wire))
  assert_eq(site.sites.map(site_selection => site_selection.connector_id), [
    Some("gh-hello"),
    Some("gh-copy"),
  ])
  assert_eq(site.sites.map(site_selection => site_selection.profile_version), [
    Some(installed_source_inventory_profile_version),
    Some(installed_source_inventory_profile_version),
  ])
  assert_false(original.site_file_is_selected(["github-site.json"]))
  assert_false(original.site_file_is_selected(["github-site-copy.json"]))
  assert_true(
    original.site_file_is_selected(["github-site-copy.json", "github-site.json"]),
  )
  let operator_text = https_inventory_operator(first, second)
  let settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, operator_text),
  )
  let files = settings.selected_configuration_names(
    "config.json", "environment.json",
  )
  assert_eq(files.length(), 10)
  let mixed = operator_text
    .replace(
      old="\"source_file\":\"config.json\"",
      new="\"source_file\":\"source-installation.json\"",
    )
    .replace(
      old="\"github-site-copy.json\",\"github-site.json\"",
      new="\"github-site.json\",\"source-installation.json\"",
    )
    .replace(
      old=Json::array([first, second]).stringify(),
      new=Json::array([first]).stringify(),
    )
  let mixed_settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, mixed),
  )
  assert_eq(mixed_settings.source_configurations, [
    "source-installation.json", "config.json",
  ])
  let mixed_files = mixed_settings.selected_configuration_names(
    "config.json", "environment.json",
  )
  assert_eq(mixed_files.length(), files.length())
  assert_true(mixed_files.contains("source-installation.json"))
  assert_true(mixed_files.contains("github-site.json"))
  let file : Json = {
    "kind": "declared_file",
    "connections": "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"files\":{\"connector\":\"local-file\"}}}",
    "catalog": "{\"connections\":{\"files\":{}}}",
    "data_file": "/test/local/source/files.json",
  }
  let file_document : Json = {
    "version": "actql-config/0.1",
    "native": { "source": file },
  }
  let file_bytes = @utf8.encode(file_document.stringify())
  let operator_bytes = @utf8.encode(mixed)
  let combined = mixed_settings.admit_source_originals("config.json", name => {
    if name == "config.json" {
      operator_bytes
    } else {
      file_bytes
    }
  })
  assert_eq(combined.configuration_originals(), [
    ("source-installation.json", file_bytes),
    ("config.json", operator_bytes),
  ])
  let inline_site : Json = { "kind": "https_site", "sites": [first] }
  let reversed = mixed.replace(
    old=inline_site.stringify(),
    new=file.stringify(),
  )
  let reversed_settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, reversed),
  )
  let combined = reversed_settings.admit_source_originals("config.json", name => {
    if name == "config.json" {
      @utf8.encode(reversed)
    } else {
      @utf8.encode(configured([first]))
    }
  })
  assert_true(
    combined.declared_file() is Some(file) && file.name == "config.json",
  )
  assert_true(
    combined.https_site() is Some(site) &&
    site.name == "source-installation.json",
  )
  // The same adopted pair must not bind a File-only Model to the
  // unselected primary document, including an Effect with direct input.
  let file_only = ordered_effect_approval_sources(1, _ => {
    Ok(Selected(1, combined.originals[1]))
  }).unwrap()
  let no_direct = ordered_effect_approval_sources(0, _ => panic()).unwrap()
  let file_configuration = ("config.json", @utf8.encode(reversed))
  let site_configuration = (
    "source-installation.json",
    @utf8.encode(configured([first])),
  )
  assert_eq(
    combined.model_approval_configuration(reversed_settings, file_only),
    Some(file_configuration),
  )
  assert_eq(
    combined.model_approval_configuration(reversed_settings, no_direct),
    None,
  )
  assert_true(no_direct.approval_origin(None) is Ok(WithoutInstallation))
  assert_true(
    no_direct.approval_origin(Some("unexpected"))
    is Err(ModelAuthorizationSourceBindingRequired),
  )
  assert_true(
    ordered_effect_approval_sources(1, _ => Ok(NoInput))
    is Err(ModelAuthorizationSourceBindingRequired),
  )
  let both = ordered_effect_approval_sources(2, i => {
    Ok(Selected(1 - i, combined.originals[1 - i]))
  }).unwrap()
  assert_eq(
    combined.model_approval_configuration(reversed_settings, both),
    Some(site_configuration),
  )
  let reordered = {
    ..reversed_settings,
    source_file: Some("config.json"),
    source_configurations: ["config.json", "source-installation.json"],
  }
  let swapped = {
    ..combined,
    originals: [combined.originals[1], combined.originals[0]],
  }
  assert_true(
    swapped.model_approval_configuration(reordered, file_only) is None,
  )
  assert_true(swapped.model_approval_configuration(reordered, both) is None)
  assert_eq(
    swapped.model_approval_configuration(
      reordered,
      ordered_effect_approval_sources(2, i => {
        Ok(Selected(i, swapped.originals[i]))
      }).unwrap(),
    ),
    Some(file_configuration),
  )
  assert_true(
    ordered_effect_approval_sources(2, i => {
      if i == 0 {
        Ok(file_only)
      } else {
        Ok(MissingOriginal)
      }
    })
    is Err(ModelAuthorizationSourceBindingRequired),
  )
  assert_true(
    combined.model_approval_configuration(reversed_settings, MissingOriginal)
    is None,
  )
  assert_true(
    combined.model_approval_configuration(reordered, file_only) is None,
  )
  let missing = mixed.replace(
    old="\"source_file\":\"source-installation.json\"",
    new="\"source_file\":\"missing.json\"",
  )
  assert_eq(
    try {
      admit_native_local_operator_settings(
        native_local_operator_settings_cursor(None, missing),
      )
      |> ignore
      ""
    } catch {
      NativeLocalOperatorSettingsIssue(issue) => issue
    },
    "LocalSourceOriginalNotSelected",
  )
  let operator_wire = @utf8.encode(operator_text)
  let inline = admit_native_local_source_original(
    "config.json",
    operator_wire,
    operator_configuration=true,
  )
  guard inline.profile is SiteProfile(inline_site) else {
    fail("operator-selected HTTPS Site inventory")
  }
  assert_eq(inline.original_configuration(), ("config.json", operator_wire))
  assert_eq(
    inline_site.sites.map(site => site.profile_wire),
    site.sites.map(site => site.profile_wire),
  )
  assert_eq(inline_site.sites.map(site => site.site_file), [
    "github-site.json", "github-site-copy.json",
  ])
  assert_false(inline.site_file_is_selected(["github-site.json"]))
  assert_true(inline.site_file_is_selected(settings.installation_files))
  for
    invalid in [
      configured([]),
      configured([first, selection("gh-copy", "host.json")]),
    ] {
    let refused = Ok(
      admit_native_local_source_installation("source.json", invalid),
    ) catch {
      issue => Err(issue)
    }
    assert_true(
      refused
      is Err(
        NativeLocalOperatorSettingsIssue(
          "InvalidLocalHttpsSiteSourceInstallation",
        ),
      ),
    )
  }
}

///|
#cfg(target="js")
test "Model start and resume bind the selected second File, Site or Engine document" {
  let site = (name : String, file : String) => {
    let profile : Json = {
      "version": Json::string(installed_source_inventory_profile_version),
      "connectorId": Json::string(name),
    }
    let item : Json = {
      "site_file": Json::string(file),
      "profile_wire": Json::string(profile.stringify()),
    }
    item
  }
  let a = site("gh-copy", inventory_site_files.1)
  let b = site("gh-hello", inventory_site_files.0)
  let external : Json = {
    "version": "actql-config/0.1",
    "native": { "source": { "kind": "https_site", "sites": [a] } },
  }
  let operator = https_inventory_operator(a, b)
    .replace(
      old="\"source_file\":\"config.json\"",
      new="\"source_file\":\"source.json\"",
    )
    .replace(old="\"profile.json\"", new="\"source.json\"")
    .replace(
      old=Json::array([a, b]).stringify(),
      new=Json::array([b]).stringify(),
    )
  let settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(None, operator),
  )
  let primary = @utf8.encode(external.stringify())
  let inline = @utf8.encode(operator)
  let installed = settings.admit_source_originals("config.json", name => {
    if name == "config.json" {
      inline
    } else {
      primary
    }
  })
  let file = conformance_declared_records("/test/local", "local-file")
  let declaration = file._retained_declaration
  let view = declaration.views[0]
  let (_, _, prepared) = source_policy_preparation(declaration~)
  let selected : NativeLocalSiteSources = {
    collections: [],
    describe: reference => {
      @rows.row_declaration_view(declaration, reference).map(_ => NativeLocalSiteProfile::{
        connection: "policy-source",
        account: None,
        standard_account: None,
        declaration,
        provider: None,
        listing_report: None,
        installation: Some(installed.originals[1]),
        http_reader: None,
        file_geometry: None,
        input_limits: @local.installed_row_input_policy(1, 1000, 100, 8, 1),
        transfer_bytes: 1000L,
        execution_bytes: 1000L,
      })
    },
    read: _ => panic(),
    read_keyed: _ => panic(),
  }
  let other = conformance_declared_records(
      "/test/local",
      "local-file",
      classification="public",
    )._retained_declaration
  assert_eq(other.views[0].source_ref, view.source_ref)
  assert_true(other.views[0].view_cid != view.view_cid)
  let unused = {
    ..selected,
    describe: reference => {
      (selected.describe)(reference).map(profile => {
        ..profile,
        declaration: other,
        installation: Some(installed.originals[0]),
      })
    },
  }

  let sites = combine_native_local_site_sources([unused, selected])
  let documents = {
    ..installed,
    originals: [
      model_conformance_file_installation(
        file, "source.json", "unused", "/test/local/records.json",
      ),
      model_conformance_file_installation(
        file, "config.json", "fixture", "/test/local/records.json",
      ),
    ],
  }
  let adopted_file = { ..file, installation: Some(documents.originals[1]), }
  let declared = native_local_project_file_sources([adopted_file], None)
  let engine = model_conformance_original(
    view.source_ref,
    view.view_cid,
    name="config.json",
  )
  let earlier = model_conformance_original(
    source_policy_declaration().views[0].source_ref,
    view.view_cid,
  )
  let engines = {
    ..installed,
    originals: [earlier.originals[0], engine.originals[0]],
  }
  // The first document also offers the exact same reference and View.
  // It must not displace the checked row port during approval or replay.
  let overlapping_engine = model_conformance_original(
    view.source_ref,
    view.view_cid,
  )
  let overlapping = {
    ..installed,
    originals: [overlapping_engine.originals[0], installed.originals[1]],
  }
  let foreign = {
    ..overlapping,
    originals: [overlapping_engine.originals[0], documents.originals[1]],
  }
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, sites, Some(foreign))
    .model_inputs(prepared)
    is None,
  )
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, sites, Some(foreign))
    .recovered_model_inputs(prepared)
    is Err(WholeModelFile(RecoveredFileSelection)),
  )
  assert_true(
    NativeLocalInputCatalog::{
      project_listings: None,
      project_selection: None,
      project_http: None,
      installed_environment: None,
      files: None,
      declared: None,
      project: None,
      site: sites,
      adopted: Some(foreign),
    }.resolve(view.source_ref, view.view_cid)
    is None,
  )
  let request = NativeLocalFileRun::new()
  request.project_site = combine_native_local_site_sources([selected])
  let project_cid = "sha256:" + @sha.hex(@utf8.encode("project-original"))
  request.project_file_selection = Some(project_cid)
  let shadowed = request.input_catalog(None, sites, Some(overlapping))
  assert_true(
    @host.select_client_direct_acquisition_occurrences(prepared, 0).map_err(
      native_local_effect_source_managed_issue,
    )
    is Err(InsufficientCapacity),
  )
  assert_true(
    @host.select_client_direct_acquisition_occurrences(prepared, -1).map_err(
      native_local_effect_source_managed_issue,
    )
    is Err(ForeignOriginal),
  )
  let direct = @host.select_client_direct_acquisition_occurrences(
    prepared,
    @host.client_standard_effect_computation_limits().effects.max_work,
  ).unwrap()
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    None,
  ).unwrap()
  // Never rebuild the list without its owner. A same-view Site or Engine
  // cannot repair an absent or ambiguous declaration on either path.
  for
    adopted in [
      documents,
      overlapping,
      {
        ..documents,
        originals: [documents.originals[1], documents.originals[1]],
      },
    ] {
    let catalog = request.input_catalog(Some(declared), sites, Some(adopted))
    let selected = catalog
      .request_readers(ExecutionSourcePlanning, _ => _ => panic())
      .registered_effect_rows(direct, None, contracts)
    if physical_equal(adopted, documents) {
      guard selected is Ok([(DeclaredFile(row), Selected(1, _))]) else {
        fail("the installed position must select the original declaration")
      }
      assert_true(physical_equal(row._retained_source, adopted_file))
      assert_eq(row._retained_slot, 0)
    } else {
      assert_true(selected is Err(SourceInputUnavailable(_, _)))
    }
  }
  // Both consuming plans must select the same declaration for this slot.
  // Supplying two identical originals cannot silently choose either owner.
  for originals in [[file], [file, file]] {
    let readers = NativeLocalFileRun::new().request_source_readers(
      None,
      None,
      declarations=Some(native_local_project_file_sources(originals, None)),
    )
    let selected = readers.registered_effect_rows(direct, None, contracts)
    match (originals, selected) {
      ([_], Ok([(DeclaredFile(row), _)])) => {
        assert_true(physical_equal(row._retained_source, file))
        assert_eq(row._retained_slot, 0)
        assert_eq(
          row._retained_coordinates,
          @host.client_direct_acquisition_occurrence_at(direct, 0).unwrap(),
        )
      }
      ([_, _], Err(SourceInputUnavailable(_, _))) => ()
      _ => fail("Effect input selection must reject ambiguous declarations")
    }
  }
  let rows = shadowed
    .request_readers(ExecutionSourcePlanning, _ => _ => panic())
    .registered_effect_rows(direct, None, contracts)
    .unwrap()
  guard rows is [(SiteRows(row), ProjectInput)] else {
    fail("missing original Project row")
  }
  assert_true(physical_equal(row.port.unwrap(), selected))
  assert_true(physical_equal(row.profile.declaration, declaration))
  assert_eq(row.source_ref, view.source_ref)
  assert_eq(row.slot, 0)
  let start = shadowed.model_inputs(prepared).unwrap()
  let restored = shadowed.recovered_model_inputs(prepared).unwrap()
  let effect = checked_effect_approval_sources(prepared, shadowed).unwrap()
  for position in [start.approval, restored.approval, effect] {
    assert_true(position is ProjectInput)
  }
  for binding in [start, restored] {
    assert_eq(
      request.selected_project_model_source(Some(binding)),
      Some(project_cid),
    )
    assert_eq(
      NativeLocalFileRun::new().selected_project_model_source(Some(binding)),
      None,
    )
  }
  // A Project row has a reader but no installed document. Neither a second
  // source nor the primary document may become its approval on replay.
  let submitted = ordered_effect_approval_sources(rows.length(), slot => {
    Ok(rows[slot].1)
  }).unwrap()
  for catalog in [shadowed, request.input_catalog(None, None, None)] {
    let (saved, ports) = catalog.effect_sites(rows)
    assert_eq(saved, Some(project_cid))
    assert_true(ports is Some(_))
    assert_true(
      verify_recovered_project_selection(Some(project_cid), saved) is Ok(_),
    )
    assert_true(
      verify_recovered_project_selection(Some("different"), saved)
      is Err(WholeModelFile(RecoveredFileSelection)),
    )
    assert_true(
      verify_recovered_project_selection(saved, catalog.effect_sites([]).0)
      is Err(WholeModelFile(RecoveredFileSelection)),
    )
    for binding in [submitted, effect] {
      guard binding.approval_origin(saved) is Ok(ProjectModelSelection(cid)) else {
        fail("lost selected Project")
      }
      assert_eq(cid, project_cid)
    }
  }
  for position in [submitted, effect] {
    assert_true(
      position.approval_origin(None)
      is Err(ModelAuthorizationSourceBindingRequired),
    )
  }
  assert_true(shadowed.direct_engine(prepared) is None)
  let subject = source_policy_subject(prepared)
  for
    input in [
      shadowed.resolve(view.source_ref, view.view_cid).unwrap(),
      start.input(subject, view.source_ref, view.view_cid).unwrap().selected,
      restored.input(subject, view.source_ref, view.view_cid).unwrap().selected,
    ] {
    guard input.view is Some({ owner: Project, profile, port: Some(port), }) else {
      fail("missing selected Project reader")
    }
    assert_true(physical_equal(port, selected))
    assert_true(physical_equal(profile.declaration, declaration))
    assert_true(input.position is ProjectInput)
  }
  let duplicate = NativeLocalFileRun::new().input_catalog(
    None,
    combine_native_local_site_sources([selected, selected]),
    Some(overlapping),
  )

  assert_true(duplicate.resolve(view.source_ref, view.view_cid) is None)
  assert_true(
    checked_effect_approval_sources(prepared, duplicate)
    is Err(ModelAuthorizationSourceBindingRequired),
  )
  assert_true(duplicate.direct_engine(prepared) is None)
  assert_true(duplicate.resolve(view.source_ref, view.view_cid) is None)
  let ordinary = NativeLocalFileRun::new()
    .input_catalog(None, sites, Some(overlapping))
    .request_readers(ExecutionSourcePlanning, _ => _ => panic())
  let subject = source_policy_subject(prepared)
  let input = ordinary
    .select_original_input(subject, view.source_ref, view.view_cid)
    .unwrap()
  assert_true((ordinary.engine)(input) is None)
  let reader = ordinary.select(subject, view.source_ref, view.view_cid)
  assert_eq(reader.scratch_bytes, 1000L)
  let original_environment = source_policy_environment(declaration~)
  let (empty_environment, empty_origin) = request
    .model_approval_input(None, original_environment)
    .unwrap()
  assert_true(physical_equal(empty_environment, original_environment))
  assert_true(empty_origin is WithoutInstallation)
  let offered_environment = native_local_file_check_environment(
    original_environment,
    [],
    None,
    registered=[(source_policy_declaration(), [])],
  ).unwrap()
  assert_not_eq(
    @checked.checking_environment_cid(original_environment),
    @checked.checking_environment_cid(offered_environment),
  )
  for
    (sources, files, ports) in [
      (installed, None, sites),
      (installed, None, combine_native_local_site_sources([selected, unused])),
      (overlapping, None, sites),
      (documents, Some(declared), None),
      (engines, None, None),
    ] {
    let offered = NativeLocalFileRun::new()
    offered.project_file_selection = Some(project_cid)
    offered.installed_model_environment = Some(original_environment)
    let catalog = offered.input_catalog(files, ports, Some(sources))
    let start = catalog.model_inputs(prepared).unwrap()
    let restored = NativeLocalFileRun::new()
      .input_catalog(files, ports, Some(sources))
      .recovered_model_inputs(prepared)
      .unwrap()
    let input = catalog.resolve(view.source_ref, view.view_cid).unwrap()
    let profile = input.view.map(row => row.profile)
    let effect = checked_effect_approval_sources(prepared, catalog).unwrap()
    let (initial, _) = offered
      .model_approval_input(Some(start), offered_environment)
      .unwrap()
    let (resumed, _) = NativeLocalFileRun::new()
      .model_approval_input(Some(restored), original_environment)
      .unwrap()
    let approved = effect
      .approval_origin(None)
      .unwrap()
      .environment(offered_environment, catalog.installed_environment)
    for selected_environment in [initial, resumed, approved] {
      assert_true(physical_equal(selected_environment, original_environment))
    }
    assert_true(
      ordered_effect_approval_sources(2, _ => Ok(input.position))
      is Ok(Selected(1, _)),
    )
    let expected = sources.originals[1].original_configuration()
    for input in [start.approval, restored.approval, effect] {
      assert_true(input is Selected(1, _))
      assert_true(
        input.approval_origin(None) is Ok(InstalledSelection(Selected(1, _))),
      )
      let (name, body) = sources
        .model_approval_configuration(settings, input)
        .unwrap()
      assert_eq(name, "config.json")
      assert_eq(body, expected.1)
      assert_eq(@sha.hex(body), @sha.hex(expected.1))
      assert_true(
        sources.model_approval_configuration(
          settings,
          Selected(0, sources.originals[1]),
        )
        is None,
      )
      let replacement = if expected.1 == inline {
        documents.originals[1]
      } else {
        installed.originals[1]
      }
      let changed = {
        ..sources,
        originals: [sources.originals[0], replacement],
      }
      assert_true(changed.model_approval_configuration(settings, input) is None)
    }
    assert_true(
      sources.input_position(view.source_ref, "foreign", profile).0
      is MissingOriginal,
    )
    assert_eq(sources.model_approval_configuration(settings, NoInput), None)
  }
  assert_eq(installed.model_approval_configuration(settings, NoInput), None)
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(
      None,
      combine_native_local_site_sources([selected, selected]),
      Some(installed),
    )
    .model_inputs(prepared)
    is None,
  )
}

///|
#cfg(target="js")
test "selected original requires a unique reference and contract across the whole inventory" {
  let declaration = source_policy_declaration()
  let view = declaration.views[0]
  let (_, _, prepared) = source_policy_preparation(declaration~)
  let first = model_conformance_original(view.source_ref, view.view_cid)
  let second = model_conformance_original(
    view.source_ref,
    view.view_cid,
    name="config.json",
  )
  let ambiguous = {
    ..first,
    originals: [first.originals[0], second.originals[0]],
  }
  assert_true(
    ambiguous.input_position(view.source_ref, view.view_cid, None).0
    is MissingOriginal,
  )
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, None, Some(ambiguous))
    .model_inputs(prepared)
    is None,
  )
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, None, Some(ambiguous))
    .recovered_model_inputs(prepared)
    is Err(WholeModelFile(RecoveredFileSelection)),
  )
  for (inventory, expected) in [(first, true), (ambiguous, false)] {
    let ports = NativeLocalFileRun::new()
      .input_catalog(None, None, Some(inventory))
      .request_readers(ExecutionSourcePlanning, original => {
        registered_request_reader(original, Ok(None), None)
      })
    let selected = try {
      ignore(
        ports.select(
          source_policy_subject(prepared),
          view.source_ref,
          view.view_cid,
        ),
      )
      true
    } catch {
      FilePreparationStop(Selection) => false
      _ => panic()
    }
    assert_eq(selected, expected)
  }
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, None, Some(ambiguous))
    .direct_engine(prepared)
    is None,
  )
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, None, Some(first))
    .direct_engine(prepared)
    is Some(_),
  )
}

///|
#cfg(target="js")
test "one installed engine document selects a unique checked contract before approval and read" {
  let declaration = source_policy_declaration()
  let view = declaration.views[0]
  let (_, _, prepared) = source_policy_preparation(declaration~)
  let cid = view.view_cid
  let other = "sha256:" + "0".repeat(64)
  assert_true(other != cid)
  let first = model_conformance_original(
    view.source_ref,
    cid,
    additional=Some(other),
  )
  let last = model_conformance_original(
    view.source_ref,
    other,
    additional=Some(cid),
  )
  let duplicate = model_conformance_original(
    view.source_ref,
    cid,
    additional=Some(cid),
  )
  let crossed = {
    ..first,
    originals: [duplicate.originals[0], last.originals[0]],
  }
  for
    (sources, expected) in [
      (first, Some(134217728L)),
      (last, Some(67108864L)),
      (duplicate, None),
      (crossed, None),
    ] {
    let catalog = NativeLocalFileRun::new().input_catalog(
      None,
      None,
      Some(sources),
    )
    let initial = catalog.model_inputs(prepared)
    let restored = catalog.recovered_model_inputs(prepared)
    let approval = checked_effect_approval_sources(prepared, catalog)
    let reader = catalog.request_readers(ExecutionSourcePlanning, original => {
      installed_engine_reader({
        original,
        root: Ok(None),
        access: RestoreRegisteredSource,
      })
    })
    let measured = Some(
      reader.select(source_policy_subject(prepared), view.source_ref, cid).scratch_bytes,
    ) catch {
      FilePreparationStop(Selection) => None
      _ => panic()
    }
    assert_eq(measured, expected)
    if expected is Some(bytes) {
      guard initial is Some(start) &&
        restored is Ok(cold) &&
        approval is Ok(Selected(0, selected)) else {
        fail("missing adopted view")
      }
      assert_true(
        start.approval is Selected(0, _) && cold.approval is Selected(0, _),
      )
      assert_eq(
        selected.original_configuration(),
        sources.originals[0].original_configuration(),
      )
      let ports = fixture_received_model_readers(cold, prepared)
      assert_eq(
        ports.select(source_policy_subject(prepared), view.source_ref, cid).scratch_bytes,
        bytes,
      )
    } else {
      assert_true(initial is None && catalog.direct_engine(prepared) is None)
      assert_true(restored is Err(WholeModelFile(RecoveredFileSelection)))
      assert_true(approval is Err(ModelAuthorizationSourceBindingRequired))
    }
  }
}

///|
#cfg(target="js")
test "installed Engine Model lends its checked Query receiver to recovery without a physical reader" {
  let declaration = source_policy_declaration()
  let view = declaration.views[0]
  let document =
    $|{"version":"actql/0.1","id":"model-engine-query","stages":[{"id":"read","inputs":{"source":{"connector":\{Json::string(declaration.connector_id).stringify()},"resource":"records"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"kept"}],"results":{"rows":{"from":"kept","fields":["id"]}}}],"results":{"rows":{"from":{"stage":"read","result":"rows"}}}}
  let prepared = @host.prepare_effect_free_client_program(
    document,
    Json,
    source_policy_environment(declaration~),
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let sources = model_conformance_original(
    view.source_ref,
    view.view_cid,
    additional=None,
  )
  let catalog = NativeLocalFileRun::new().input_catalog(
    None,
    None,
    Some(sources),
  )
  let initial = catalog.model_inputs(prepared).unwrap()
  let saved = catalog.recovered_model_inputs(prepared).unwrap()
  let readers = fixture_received_model_readers(saved, prepared)
  let subject = source_policy_subject(prepared)
  let facts = @planning.selected_source_evidence_facts(subject.source).unwrap()
  assert_true(
    initial.requirement_for(subject, facts) is Some(@local.CheckedRoute),
  )
  assert_true(
    saved.requirement_for(subject, facts) is Some(@local.CheckedRoute),
  )
  let occurrences = @host.select_client_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let query = @host.prepare_client_query_acquisition(
    prepared,
    subject.stage,
    subject.input,
  ).unwrap()
  let bodies = (
    relation_snapshot_fixture_query_contract, relation_snapshot_fixture_evidence_contract,
  )
  let protocols = @rows.admit_row_acquisition_contracts(bodies.0, bodies.1).unwrap()
  let reads : Array[@sourceviews.SourceAcquisitionRoute] = [QueryRoute(query)]
  let (inputs, capacity, transport, scratch) = collect_native_query_capture_inputs(
    prepared,
    readers,
    occurrences,
    protocols,
    bodies,
    native_values_work_test_installed_contracts(),
    reads[:],
    selection=None,
  )
  guard inputs is [{ input: RestoredQuery(original), }] &&
    @local.installed_selected_query_requirement(original) is None else {
    fail("expected only the saved Query receiver")
  }
  assert_true(physical_equal(original, capacity.queries[0]))
  assert_eq(transport, [0L])
  assert_eq(scratch, [0L])
  for authorized in [true, false] {
    let seen = []
    let sources : NativeLocalManagedFileSources = Query(inputs, None)
    let result = sources.authorize("model-reviewer", "installed-host", (
      action,
      site,
    ) => {
      seen.push((action, site))
      if authorized {
        Ok(())
      } else {
        Err(OtherDenied)
      }
    })
    guard seen is [(action, None)] else {
      fail("expected one installed Source read check")
    }
    assert_eq(action.principal, "model-reviewer")
    assert_eq(action.connection, "installed-host")
    assert_eq(action.resource, facts.source_ref)
    assert_eq(action.operation, "read")
    assert_eq(result is Ok(_), authorized)
  }
}

///|
#cfg(target="js")
fn model_conformance_file_installation(
  file : LocalProjectMockSourceDeclaration,
  name : String,
  connection : String,
  data : String,
) -> NativeLocalSourceInstallation raise {
  let connections : Json = {
    "version": "actql-connectors/0.1",
    "connections": Json::object(
      Map([(connection, { "connector": "local-file" })]),
    ),
  }
  let catalog : Json = {
    "connections": Json::object(Map([(connection, file._retained_entry)])),
  }
  let value : Json = {
    "version": "actql-config/0.1",
    "native": {
      "source": {
        "kind": "declared_file",
        "connections": Json::string(connections.stringify()),
        "catalog": Json::string(catalog.stringify()),
        "data_file": Json::string(data),
      },
    },
  }
  admit_native_local_source_installation(name, value.stringify())
}
