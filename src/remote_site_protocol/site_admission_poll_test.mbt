///|
test "Site admission poll and reply bind the exact implementation and fresh request" {
  let installed : @remote_site_protocol.RemoteSiteAdmissionScope = {
    coordinator_authority: "coordinator",
    site_key: "resident-a",
    site_generation: 4,
    runtime_bundle_cid: "sha256:" + "a".repeat(64),
    connector_registration: "duckdb",
    connector_revision: "duckdb/0.1",
    strategy_revision: "strategy/0.1",
  }
  let query = @remote_site_protocol.prepare_remote_site_admission_query(
    installed, "current", 100L,
  ).unwrap()
  let (wire, _) = @remote_site_protocol.remote_site_admission_query_wire(query)
  guard @remote_site_protocol.admit_remote_site_poll_operation_json(wire)
    is Ok(@remote_site_protocol.SiteAdmission(body)) else {
    fail("Site admission poll was not admitted")
    return
  }
  assert_true(
    @remote_site_protocol.remote_site_admission_query_matches(
      body, installed, 99L,
    ),
  )
  assert_false(
    @remote_site_protocol.remote_site_admission_query_matches(
      body,
      { ..installed, site_generation: 3, },
      99L,
    ),
  )
  assert_false(
    @remote_site_protocol.remote_site_admission_query_matches(
      body,
      { ..installed, connector_revision: "older", },
      99L,
    ),
  )
  assert_false(
    @remote_site_protocol.remote_site_admission_query_matches(
      body,
      { ..installed, strategy_revision: "older", },
      99L,
    ),
  )
  assert_false(
    @remote_site_protocol.remote_site_admission_query_matches(
      body, installed, 100L,
    ),
  )
  let yes = @remote_site_protocol.remote_site_admission_observation_json(
    body, true,
  ).unwrap()
  let no = @remote_site_protocol.remote_site_admission_observation_json(
    body, false,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.admit_remote_site_admission_observation_json(
      query, yes, 99L,
    ),
    Ok(true),
  )
  assert_eq(
    @remote_site_protocol.admit_remote_site_admission_observation_json(
      query, no, 99L,
    ),
    Ok(false),
  )
  assert_true(
    @remote_site_protocol.admit_remote_site_admission_observation_json(
      query, yes, 100L,
    )
    is Err(_),
  )
  let other = @remote_site_protocol.prepare_remote_site_admission_query(
    installed, "previous", 100L,
  ).unwrap()
  assert_true(
    @remote_site_protocol.admit_remote_site_admission_observation_json(
      other, yes, 99L,
    )
    is Err(_),
  )
  let old = @remote_site_protocol.prepare_remote_site_admission_query(
    { ..installed, site_generation: 3, },
    "current",
    100L,
  ).unwrap()
  let old_reply = @remote_site_protocol.remote_site_admission_observation_json(
    old, true,
  ).unwrap()
  assert_true(
    @remote_site_protocol.admit_remote_site_admission_observation_json(
      query, old_reply, 99L,
    )
    is Err(_),
  )
  assert_true(
    @remote_site_protocol.admit_remote_site_admission_observation_json(
      query, "{\"accepting\":true}", 99L,
    )
    is Err(_),
  )
}
