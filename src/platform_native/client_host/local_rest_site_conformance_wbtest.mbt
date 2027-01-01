///|
#cfg(target="js")
async test "installed REST pages answer the common acquisition cases" {
  check_registered_rest_pages(false)
}

///|
#cfg(target="js")
async test "installed REST Query filters all admitted pages and closes the same response" {
  check_registered_rest_pages(true)
}

///|
#cfg(target="js")
async test "REST Sequence preserves both filtered branches and repeated rows on the same input" {
  check_registered_rest_pages(true, sequence=true)
}

///|
#cfg(target="js")
async fn check_registered_rest_pages(
  wide : Bool,
  sequence~ : Bool = false,
) -> Unit {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"dock":{"connector":"harbor","definition":"./connector.json","credentials":{"token":{"env":"HARBOR_TOKEN"}}}}}
  let (declaration, classification) = if sequence {
    ("{\"unused\":\"internal\",\"records\":\"restricted\"}", "restricted")
  } else if wide {
    ("{\"unused\":\"internal\"}", "unknown")
  } else {
    ("{\"records\":\"internal\"}", "internal")
  }
  let document = document.replace(
    old="\"credentials\":",
    new="\"resourceClassifications\":" + declaration + ",\"credentials\":",
  )
  let wire =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"records":{"read":{"method":"GET","path":"/v1/records","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["records"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"key","type":"string","nullable":false},{"name":"id","type":"integer","nullable":false},{"name":"score","type":"integer","nullable":true}],"uniqueKey":"key"}}}
  let wire = if wide {
    let fields = Array::makei(16, i => {
      "{\"name\":\"c" +
      i.to_string() +
      "\",\"type\":\"integer\",\"nullable\":false}"
    }).join(",")
    (
      $|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"records":{"read":{"method":"GET","path":"/v1/records","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["records"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"key","type":"string","nullable":false},{"name":"id","type":"integer","nullable":false},{"name":"grp","type":"integer","nullable":false},{"name":"tag","type":"string","nullable":false},{"name":"amount","type":"integer","nullable":false},\{fields}],"uniqueKey":"key"}}}
    )
  } else {
    wire
  }
  let selected = prepare_native_local_project_http_configuration(
    @host.admit_client_project_connections(document).unwrap(),
    0,
    "/project",
    (_, _) => true,
    definition=Some(wire),
  ).unwrap()
  let connector = "installed-harbor"
  let connection = selected.registration.name + ":" + connector
  let (path, opening, custody) = product_staging_test_roots(
    name="rest-conformance",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  let (journal, close, base) = open_conformance_journal(
    path, opening, root, connection, "records",
  )
  defer close()
  let (original, account) = journal
    .with_original_read(host => {
      let account = journal.configuration_in_original_read().unwrap()
      let fund = (r, e) => journal.fund_saved_result_read_metadata(r, e)
      let site = selected.site_for_adoption(host, fund).unwrap()
      let (profile, profile_cursor) = selected
        .prepare_profile(connector, fund)
        .unwrap()
      let admitted = selected
        .admit_with_profile(
          { principal: "operator", site: site.original, managed_root: None, },
          profile,
          fund,
        )
        .unwrap()
      let original = finish_native_local_http_source_preparation(admitted, {
        registration: selected.registration,
        site: site.original,
        profile,
        profile_cursor,
        project_signer: None,
        selected_site_file: None,
        installation: None,
        principal: "operator",
        revision: selected.registration.site_version,
        max_ca_bytes: None,
        site_fields: Map([]),
        discovery_files: [],
        account: () => Ok(account),
      }).unwrap()
      (original, account)
    })
    .unwrap()
  assert_eq(original.describe.connection, connection)
  let definition = original.definition
  assert_eq(definition.declaration.views[0].classification, classification)
  let check = @host.prepare_funded_client_project_read_check(
    base,
    [selected],
    entry => {
      query_alias: entry.connection.connection_alias,
      connection,
      declaration: definition.declaration,
      short_listing_alias: false,
    },
    _ => account,
    "operator",
    _ => Ok(()),
    issue => issue,
  ).unwrap()
  if wide {
    let size = if sequence { 2000 } else { 2156 }
    let pages = (size + 99) / 100
    let padding = Array::makei(16, i => "\"c\{i}\":\"\{98+i}\"").join(",")
    check_adopted_http_acquisition(
      journal,
      original,
      check,
      "records",
      pages,
      (request, page) => {
        guard request.verb is Get else { abort("unexpected REST method") }
        let offset = page * 100
        let rows = Array::makei(Int32::min(100, size - offset), i => {
          let id = offset + i + 1
          (
            $|{"key":"\{id}","id":"\{id}","grp":"\{id%128}","tag":"tag","amount":"\{id*8}",\{padding}}
          )
        })
        let next = if page + 1 < pages { ",\"next\":\"\{page+1}\"" } else { "" }
        @utf8.encode("{\"records\":[" + rows.join(",") + "]" + next + "}")
      },
      wide_rows=Some(size),
      sequence~,
    )
    return
  }
  let published = @source_publication.bind_published_query_context(
    check.environment,
    check.publication,
    None,
  ).unwrap()
  let submitted =
    #|{"kind":"aql","input":{"text":"SELECT id FROM dock.records","format":"sql"},"parameters":null}
  let intent = @host.prepare_client_submitted_intent(submitted, 65536, 8192, 64).unwrap()
  let program = prepare_native_client_submitted_program(
    intent,
    check.environment,
    Some(published),
    [],
    @host.client_standard_effect_computation_limits(),
  ).unwrap()
  guard program.preparation is Computation(owner) else {
    fail("expected REST query")
  }
  let cid = "sha256:" + @sha.hex(@utf8.encode("project REST"))
  let project : NativeLocalProjectHttpSources = {
    selection_cid: cid,
    originals: [original],
    aliases: [("dock", original)],
  }
  let request = NativeLocalFileRun::new()
  let sites = Some(described_sites([original]))
  // A description without its adopted Project is not an operator binding.
  assert_true(
    checked_effect_approval_sources(
      owner,
      request.input_catalog(None, sites, None),
    )
    is Err(ModelAuthorizationSourceBindingRequired),
  )
  request.retain_project_source_selection(project)
  let checked_program = @strategy.graph_program(
    @host.prepared_client_graph(owner),
  )
  let checked_source = @checked.source_execution_at(checked_program, 0).unwrap()
  // A static description resolves the exact View without opening its reader.
  assert_true(
    request.input_catalog(None, sites, None).keyed_site(checked_source)
    is KeyedSiteOpenable({ port: None, profile, .. }, _) &&
    physical_equal(profile.declaration, original.describe.declaration),
  )
  let live : NativeLocalSiteSources = {
    collections: [],
    describe: reference => original.describe_source(reference),
    read: _ => abort("Checking must not read the Source"),
    read_keyed: _ => abort("Checking must not fetch keyed Content"),
  }
  assert_true(
    request
    .input_catalog(None, combine_native_local_site_sources([live]), None)
    .keyed_site(checked_source)
    is KeyedSiteOpenable({ port: Some(_), .. }, _),
  )
  assert_true(
    NativeLocalFileRun::new()
    .input_catalog(None, None, None)
    .keyed_site(checked_source)
    is KeyedSiteUnsupported,
  )
  assert_true(
    request
    .input_catalog(None, Some(described_sites([original, original])), None)
    .keyed_site(checked_source)
    is KeyedSiteUnresolved,
  )
  let restored = request.recovered_request_sites(None)
  let unused = source_policy_declaration().views[0]
  let engine = model_conformance_original(unused.source_ref, unused.view_cid)
  assert_false(
    native_project_needs_directory(
      Some(@host.admit_client_project_connections(document).unwrap()),
    ),
  )
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    None,
  ).unwrap()
  let direct = @host.select_client_direct_acquisition_occurrences(
    owner,
    @host.client_standard_effect_computation_limits().effects.max_work,
  ).unwrap()
  for
    (inventory, installed) in [
      (sites, None),
      (restored, None),
      (sites, Some(engine)),
      (restored, Some(engine)),
    ] {
    let catalog = request.input_catalog(None, inventory, installed)
    let approval = checked_effect_approval_sources(owner, catalog).unwrap()
    assert_true(approval is ProjectInput)
    let rows = catalog
      .request_readers(ExecutionSourcePlanning, _ => _ => panic())
      .registered_effect_rows(direct, None, contracts)
      .unwrap()
    guard rows is [(SiteRows(row), ProjectInput)] else {
      fail("expected Project REST slot")
    }
    assert_eq(row.slot, 0)
    assert_true(row.port is None)
    assert_true(
      physical_equal(row.profile.declaration, original.describe.declaration),
    )
    let (selection, _) = catalog.effect_sites(rows)
    assert_eq(selection, Some(cid))
    assert_true(
      approval.approval_origin(selection) is Ok(ProjectModelSelection(actual)) &&
      actual == cid,
    )
    let (binding, _) = catalog.recovered_model_inputs(owner).unwrap()
    for input in [catalog.model_inputs(owner).unwrap(), binding] {
      assert_true(input.resident is None)
      let (environment, origin) = request
        .model_approval_input(Some(input), check.environment)
        .unwrap()
      assert_true(physical_equal(environment, check.environment))
      assert_true(origin is ProjectModelSelection(actual) && actual == cid)
      assert_eq(request.selected_project_model_source(Some(input)), Some(cid))
    }
    assert_eq(
      NativeLocalFileRun::new().selected_project_model_source(Some(binding)),
      None,
    )
    assert_true(
      verify_recovered_project_selection(Some("changed"), selection) is Err(_),
    )
  }
  assert_true(
    checked_effect_approval_sources(
      owner,
      request.input_catalog(
        None,
        Some(described_sites([original, original])),
        None,
      ),
    )
    is Err(ModelAuthorizationSourceBindingRequired),
  )
  check_adopted_http_acquisition(journal, original, check, "records", 2, (
    request,
    ordinal,
  ) => {
    guard request.verb is Get else { abort("unexpected REST method") }
    guard request.path ==
      (if ordinal == 0 {
        "/v1/records?limit=100"
      } else {
        "/v1/records?limit=100&cursor=second"
      }) else {
      abort("unexpected REST path")
    }
    if request.path.contains("cursor=second") {
      b"{\"records\":[{\"key\":\"a\",\"id\":\"1\",\"score\":\"4\"},{\"key\":\"d\",\"id\":\"4\",\"score\":null}]}"
    } else {
      b"{\"records\":[{\"key\":\"c\",\"id\":\"3\",\"score\":\"4\"},{\"key\":\"b\",\"id\":\"2\",\"score\":\"-2\"}],\"next\":\"second\"}"
    }
  })
}

///|
#cfg(target="js")
async fn check_adopted_http_acquisition(
  journal : NativeLocalJournalCapture,
  original : NativeLocalHttpSourceOriginal,
  check : @host.ClientProjectReadCheck,
  resource : String,
  requests : Int32,
  respond : (@connector_io.Request, Int32) -> Bytes,
  queries~ : Array[(String, Array[String], Bool)]? = None,
  input_format~ : String = "sql",
  score_type~ : String = "int64",
  whole~ : Bool = false,
  wide_rows~ : Int32? = None,
  sequence~ : Bool = false,
) -> Unit {
  let definition = original.definition
  let view = definition.declaration.views
    .iter()
    .find_first(v => v.resource == resource)
    .unwrap()
  let sent = Ref(0)
  let closed = Ref(0)
  let exchange : @local.InstalledHttpSourceExchange[String] = (
    request,
    ordinal,
    enter,
    meter,
  ) => {
    guard enter() else { return Err("not entered") }
    let body = respond(request, sent.val % requests)
    sent.val += 1
    guard meter(body) is Ok(charge) else { return Err("page") }
    Ok(
      (
        {
          response: {
            use_cid: ordinal.to_string(),
            response: { accepted: true, status: 200, headers: [], body, },
          },
          retry_after: None,
          observed_at_ms: 1L,
          authorised_until_ms: 60000L,
        },
        charge,
      ),
    )
  }
  let site = prepare_native_local_http_site_source(
    original.describe,
    original.budget.bounds,
    (input, read) => {
      let invocation_cid = http_source_invocation_cid(input)
      let selection = @local.installed_http_source_read_selection(
        read,
        input.source,
        invocation_cid,
      )
      let reader : @local.InstalledHttpSourceReader[
        @local.InstalledHttpSourceCodecIssue,
      ] = match definition.reader {
        Pages(prepare) =>
          match prepare(selection) {
            Ok(codec) => Pages(codec)
            Err(issue) =>
              return Err(Some(installed_http_source_codec_failure(issue)))
          }
        AsyncQuery(prepare) => {
          let record = match
            prepare_original_http_async_query(input, invocation_cid) {
            Ok(record) => record
            Err(issue) => return Err(Some(issue))
          }
          match prepare(selection) {
            Err(issue) =>
              return Err(Some(installed_http_source_codec_failure(issue)))
            Ok((codec, capacity)) => AsyncQuery(codec, record, capacity)
          }
        }
      }
      let operations = original.resource_operations
        .get(resource)
        .unwrap_or(definition.operations)
      Ok({
        reader,
        gzip: (_, _) => Err(InvalidResponse),
        bind_request: request => {
          guard operations
            .iter()
            .find_first(op => {
              op.name == request.operation &&
              @connector_io.credential_request_target(request.path)
              is Some(target) &&
              (match op.route {
                FixedPath(path, route) =>
                  @connector_io.CredentialReadTarget::{ route, target, }.matches_path(
                    path,
                  )
                SelectedExactPath(paths) =>
                  paths.get(resource) == Some(request.path)
              })
            })
            is Some(operation) else {
            return None
          }
          Some({
            operation: request.operation,
            verb: match operation.verb {
              Get => Get
              JsonPost => Post
            },
            path: request.path,
            body: request.body,
            headers: [],
            response_headers: [],
            max_request_bytes: original.budget.max_request_bytes,
            max_response_bytes: original.budget.bounds.page.max_bytes,
          })
        },
        exchange,
        close: () => {
          closed.val += 1
          true
        },
        returned_credentials: () => (),
        wait: _ => Err("unexpected retry"),
        codec_failure: installed_http_source_codec_failure,
        exchange_failure: _ => HttpInvalidResponse,
      })
    },
    () => true,
    describe_source=source => original.describe_source(source),
    keyless_resource?=original.keyless_resource,
    reference_issuer?=original.keyed_content.map(keyed => {
      @values.bind_scoped_resource_reference_issuer(keyed.reference_scope, _ => {
        original.describe_source(view.source_ref) is Some(profile) &&
        profile.connection == original.describe.connection
      })
    }),
  )
  if sequence {
    check_wide_sequence(
      journal,
      site,
      check.environment,
      check.prepared,
      "dock." + resource,
    )
    assert_eq(sent.val, requests * 4)
    assert_eq(closed.val, 4)
    return
  }
  if wide_rows is Some(size) {
    assert_true(
      check_wide_query(
        journal,
        site,
        check.environment,
        check.prepared,
        "dock." + resource,
        size,
      )
      is (Configuration, Some(SourceUnavailable)),
    )
    assert_eq(sent.val, requests)
    assert_eq(closed.val, 2)
    return
  }
  check_installed_acquisition(
    journal,
    site,
    view.source_ref,
    check.environment,
    check.prepared,
    "dock." + resource,
    queries~,
    input_format~,
    score_type~,
    whole~,
    check_positive=() => {
      assert_eq(closed.val, 4)
      assert_eq(sent.val, 4 * requests)
    },
    check_short=(issue, reason) => {
      issue is Configuration && reason is Some(SourceUnavailable)
    },
  )
  assert_eq(sent.val, 4 * requests)
  // The unfunded attempt closes before exchange. Cancellation precedes reader preparation.
  assert_eq(closed.val, 5)
}
