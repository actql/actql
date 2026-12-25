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
