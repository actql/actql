///|
test "Peek builds a bounded Contact query and carries the recheck observation" {
  let site = installed_salesforce_site(
    "namespace", "operator", "test", "connection-revision", "00D000000000001EAA",
    "site", 1, "https://fixture.example",
  ).unwrap()
  let invocation_cid = "sha256:" + "a".repeat(64)
  let dispatch_cid = "sha256:" + "b".repeat(64)
  let plan_use = "sha256:" + "c".repeat(64)
  let recheck_use = "sha256:" + "d".repeat(64)
  let query_use = "sha256:" + "e".repeat(64)
  let limits : @catalog.DescribeLimits = {
    max_bytes: 65536,
    max_nodes: 8192,
    max_depth: 16,
    max_fields: 100,
    max_name_units: 4000,
  }
  let codec = installed_salesforce_peek_codec(
    site,
    "v62.0",
    limits,
    16384,
    {
      resource: "Contact",
      fields: ["Id"],
      max_rows: 1,
      max_bytes: 65536,
      max_nodes: 8192,
    },
    { invocation_cid, dispatch_cid, },
  ).unwrap()
  let describe = @utf8.encode(
    (
      #|{"name":"Contact","queryable":true,"createable":true,"updateable":true,"fields":[{"name":"Id","type":"id","nillable":false,"sortable":true}]}
    ),
  )
  let observation = original_use => @http.Receipt::{
    use_cid: original_use,
    response: { accepted: true, status: 200, body: describe, headers: [], },
  }
  assert_eq(
    codec.describe.path,
    "/services/data/v62.0/sobjects/Contact/describe",
  )
  let plan = (codec.prepare)(observation(plan_use)).unwrap()
  let page = (plan.recheck)(observation(recheck_use)).unwrap()
  assert_eq(
    page.query.path,
    "/services/data/v62.0/query?q=SELECT%20Id%20FROM%20Contact%20ORDER%20BY%20Id%20LIMIT%201",
  )
  let display = (page.display)({
    use_cid: query_use,
    response: {
      accepted: true,
      status: 200,
      body: @utf8.encode(
        (
          #|{"totalSize":1,"done":true,"records":[{"attributes":{"type":"Contact"},"Id":"a00000000000001"}]}
        ),
      ),
      headers: [],
    },
  }).unwrap()
  let current = @catalog.project_named_catalog_http_observation(
    SiteCatalog(
      installed_salesforce_catalog_binding(
        site, invocation_cid, dispatch_cid, "recheck",
      ),
    ),
    "Contact",
    200,
    describe,
    recheck_use,
    limits,
    16384,
  ).unwrap()
  assert_eq(display.observation_cid, current.cid)
  assert_eq(display.rows_json, "[{\"Id\":\"a00000000000001\"}]")
  assert_true(display.limited)
}
