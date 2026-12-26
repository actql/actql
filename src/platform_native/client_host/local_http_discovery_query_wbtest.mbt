///|
fn discovery_query_test_codec(
  observed : Array[(String, String)],
) -> @local.InstalledDiscoveryQueryCodec {
  {
    rejection_code: "ResourcePeekHttpRejected",
    describe: { operation: "describe", path: "/object/describe", body: b"", },
    prepare: original => {
      observed.push(("plan", original.use_cid))
      Ok({
        recheck: current => {
          observed.push(("recheck", current.use_cid))
          Ok({
            query: { operation: "query", path: "/query?q=Id", body: b"", },
            display: reply => {
              observed.push(("query", reply.use_cid))
              Ok({
                observation_cid: current.use_cid,
                rows_json: "[{\"Id\":\"1\"}]",
                limited: true,
              })
            },
          })
        },
      })
    },
  }
}

///|
fn discovery_query_test_receipt(
  ordinal : Int32,
  status : Int32,
) -> @connector_io.Receipt {
  {
    use_cid: ordinal.to_string(),
    response: {
      accepted: status == 200,
      status,
      body: b"actual bytes",
      headers: [],
    },
  }
}

///|
async test "Discovery Peek consumes exactly two observed descriptions and one observed query" {
  let sends = []
  let observations = []
  let codec = discovery_query_test_codec(observations)
  let returned = drive_native_local_discovery_query(codec, fn(
    request,
    ordinal,
  ) -> Result[@connector_io.Receipt, Unit] {
    sends.push(request.path)
    Ok(discovery_query_test_receipt(ordinal, 200))
  }).unwrap()
  assert_eq(sends, ["/object/describe", "/object/describe", "/query?q=Id"])
  assert_eq(observations, [("plan", "0"), ("recheck", "1"), ("query", "2")])
  assert_eq(returned.observation_cid, "1")
  assert_eq(returned.rows_json, "[{\"Id\":\"1\"}]")
}

///|
async test "a rejected observed recheck prevents any query send" {
  let sends = []
  let observations = []
  let refused = drive_native_local_discovery_query(
    discovery_query_test_codec(observations),
    fn(request, ordinal) -> Result[@connector_io.Receipt, Unit] {
      sends.push(request.path)
      Ok(
        discovery_query_test_receipt(
          ordinal,
          if ordinal == 1 {
            403
          } else {
            200
          },
        ),
      )
    },
  )
  assert_true(refused is Err(Rejected))
  assert_eq(sends, ["/object/describe", "/object/describe"])
  assert_eq(observations, [("plan", "0")])
}

///|
async test "Peek selects one adopted Site before allocating a request and preserves its public refusal" {
  let requests : Array[@local.InstalledDiscoveryQuerySubject] = []
  let selected : NativeLocalHttpDiscoverySite = {
    connection: "crm",
    principal: "reader",
    catalog: test_http_discovery_catalog(),
    read: fn(_, subject, authorize, _, _) {
      requests.push(subject)
      if authorize() {
        Err(
          DiscoveryCodec(
            InvalidValue(code="ResourcePeekInvalidValue", wire="original wire"),
          ),
        )
      } else {
        Err(DiscoveryDenied)
      }
    },
  }
  let input : @local.InstalledDiscoveryQueryRequest = {
    resource: "Contact",
    fields: ["Id", "Name"],
    max_rows: 2,
    max_bytes: 8192,
    max_nodes: 128,
  }
  let entropy = []
  let random = size => {
    entropy.push(size)
    Some(b"0123456789abcdef0123456789abcdef")
  }
  let live = () => true
  let on_stop = _ => () => ()
  let deny = (_, _) => false
  let ambiguous = native_local_peek_http_resource(
    [selected, selected][:],
    "reader",
    "crm",
    input,
    random,
    deny,
    live,
    on_stop,
  ).unwrap_err()
  assert_eq(ambiguous.code, "ResourceConnectionNotFound")
  let foreign = native_local_peek_http_resource(
    [selected][:],
    "foreign",
    "crm",
    input,
    random,
    deny,
    live,
    on_stop,
  ).unwrap_err()
  assert_eq(foreign.code, "ResourceDiscoveryDenied")
  assert_true(entropy.is_empty())
  assert_true(requests.is_empty())
  let authorized = native_local_peek_http_resource(
    [selected][:],
    "reader",
    "crm",
    input,
    random,
    (connection, resource) => connection == "crm" && resource == "Contact",
    live,
    on_stop,
  ).unwrap_err()
  assert_eq(authorized.code, "ResourcePeekInvalidValue")
  assert_eq(authorized.violation, Some("original wire"))
  assert_eq(entropy, [32])
  assert_eq(requests.length(), 1)
  assert_eq(
    requests[0].invocation_cid,
    "sha256:fb6ed05ba99a8683e437eee19526b7989b4ac7a79ee707d6bc9eb911ff9e52a0",
  )
  assert_eq(
    requests[0].dispatch_cid,
    "sha256:f18a59b01cc5e63897190d557f80ff96611e16c882fe5ec91208dfee959e8ccd",
  )
}

///|
fn test_http_discovery_catalog() -> NativeLocalDiscoveryCatalogSite {
  let entries = [
    ("Account", "described"),
    ("Contact", "not_found"),
    ("Lead", "described"),
  ]
  {
    catalog: {
      observation_cid: "observation",
      snapshot_complete: false,
      snapshot_truncated: true,
      size: entries.length(),
      entry: index => entries[index],
      valid_inspection: (resource, bytes) => !resource.is_empty() && bytes > 0,
      inspect: (resource, _) => {
        if resource == "Contact" {
          Some(CatalogRequired("not_found"))
        } else {
          Some(CatalogRequired("not_observed"))
        }
      },
    },
    disclose: (resource, current_account) => {
      current_account().map(allowed => allowed && resource != "Lead")
    },
  }
}

///|
test "static Discovery uses both Accounts without opening a physical read" {
  let disclosed = []
  let site : NativeLocalHttpDiscoverySite = {
    connection: "crm",
    principal: "reader",
    catalog: test_http_discovery_catalog(),
    read: fn(_, _, _, _, _) { abort("unexpected physical read") },
  }
  let sites = [site]
  let live = () => true
  let authorize = (connection, resource) => {
    disclosed.push((connection, resource))
    Ok(connection == "crm" && resource != "Account")
  }
  assert_eq(
    native_local_list_http_resources(
      sites[:],
      "foreign",
      "crm",
      "",
      1,
      authorize,
      live,
    ).unwrap_err(),
    "ResourceDiscoveryDenied",
  )
  assert_true(disclosed.is_empty())
  let listing = native_local_list_http_resources(
    sites[:],
    "reader",
    "crm",
    "",
    1,
    authorize,
    live,
  ).unwrap()
  assert_eq(listing.observation_cid, "observation")
  assert_eq(listing.resources, [("Contact", "not_found")])
  assert_true(listing.snapshot_truncated)
  assert_false(listing.snapshot_complete)
  assert_false(listing.result_truncated)
  assert_eq(disclosed, [("crm", "Account"), ("crm", "Contact"), ("crm", "Lead")])
  disclosed.clear()
  let filtered = native_local_list_http_resources(
    sites[:],
    "reader",
    "crm",
    "TACT",
    1,
    authorize,
    live,
  ).unwrap()
  assert_eq(filtered.resources, [("Contact", "not_found")])
  assert_eq(disclosed, [("crm", "Contact")])
  let bounded = native_local_list_http_resources(
    sites[:],
    "reader",
    "crm",
    "",
    1,
    (_, _) => Ok(true),
    live,
  ).unwrap()
  assert_eq(bounded.resources, [("Account", "described")])
  assert_true(bounded.result_truncated)
  for (name, expected) in [("Contact", "not_found"), ("Other", "not_observed")] {
    let observed = native_local_inspect_http_resource(
      sites[:],
      "reader",
      "crm",
      name,
      4096,
      authorize,
      live,
    ).unwrap()
    assert_true(
      observed.inspection is CatalogRequired(reason) && reason == expected,
    )
  }
  for denied in ["Account", "Lead"] {
    assert_eq(
      native_local_inspect_http_resource(
        sites[:],
        "reader",
        "crm",
        denied,
        4096,
        authorize,
        live,
      ).unwrap_err(),
      "ResourceDiscoveryDenied",
    )
  }
}
