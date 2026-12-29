///|
#cfg(target="js")
async test "installed REST pages answer the common acquisition cases" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"dock":{"connector":"harbor","definition":"./connector.json","credentials":{"token":{"env":"HARBOR_TOKEN"}}}}}
  let wire =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"records":{"read":{"method":"GET","path":"/v1/records","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["records"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"key","type":"string","nullable":false},{"name":"id","type":"integer","nullable":false},{"name":"score","type":"integer","nullable":true}],"uniqueKey":"key"}}}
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
  let paths = []
  let closed = Ref(0)
  let exchange : @local.InstalledHttpSourceExchange[String] = (
    request,
    ordinal,
    enter,
    meter,
  ) => {
    guard enter() else { return Err("not entered") }
    paths.push(request.path)
    let body = if request.path.contains("cursor=second") {
      b"{\"records\":[{\"key\":\"a\",\"id\":\"1\",\"score\":\"4\"},{\"key\":\"d\",\"id\":\"4\",\"score\":null}]}"
    } else {
      b"{\"records\":[{\"key\":\"c\",\"id\":\"3\",\"score\":\"4\"},{\"key\":\"b\",\"id\":\"2\",\"score\":\"-2\"}],\"next\":\"second\"}"
    }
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
      let selection = @local.installed_http_source_read_selection(
        read,
        input.source,
        http_source_invocation_cid(input),
      )
      guard definition.reader is Pages(prepare) &&
        prepare(selection) is Ok(codec) else {
        return Err(Some(HttpInvalidResponse))
      }
      Ok({
        reader: Pages(codec),
        gzip: (_, _) => Err(InvalidResponse),
        bind_request: request => {
          Some({
            operation: request.operation,
            verb: Get,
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
  )
  check_installed_acquisition(
    journal,
    site,
    definition.declaration.views[0].source_ref,
    check.environment,
    check.prepared,
    "dock.records",
    check_positive=() => {
      assert_eq(closed.val, 4)
      for index, path in paths {
        assert_eq(
          path,
          if index % 2 == 0 {
            "/v1/records?limit=100"
          } else {
            "/v1/records?limit=100&cursor=second"
          },
        )
      }
    },
    check_short=(issue, reason) => {
      issue is Configuration && reason is Some(SourceUnavailable)
    },
  )
  assert_eq(paths.length(), 8)
  // The unfunded attempt closes before exchange. Cancellation precedes reader preparation.
  assert_eq(closed.val, 5)
}
