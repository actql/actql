///|
test "Run Inspect checks the complete wire, node and depth bounds before narrowing" {
  assert_true(client_inspect_limits_valid(1024.0, 1.0, 1.0))
  assert_true(client_inspect_limits_valid(65536.0, 10000.0, 64.0))
  for
    (wire, nodes, depth) in [
      (1023.0, 1.0, 1.0),
      (1024.5, 1.0, 1.0),
      (65537.0, 1.0, 1.0),
      (1024.0, 0.0, 1.0),
      (1024.0, 1.5, 1.0),
      (1024.0, 10001.0, 1.0),
      (1024.0, 1.0, 0.0),
      (1024.0, 1.0, 64.5),
      (1024.0, 1.0, 65.0),
      (4294968320.0, 1.0, 1.0),
    ] {
    assert_false(client_inspect_limits_valid(wire, nodes, depth))
  }
}

///|
test "Run Inspect keeps the Park revision and never invents a next step" {
  let project = wire => {
    client_inspect_park_wire(
      wire, "2026-10-11T00:05:00.000Z", "2026-10-11T00:10:00.000Z",
    )
  }
  let entry =
    #|{"runRef":{"namespaceId":"original"},"revision":17,"logicalMapCid":null,"resumeAvailable":false}
  let expected =
    #|{"kind":"entry","run_ref":{"namespaceId":"original"},"revision":17,"logical_map_cid":null,"paused_at":"2026-10-11T00:05:00.000Z","expires_at":"2026-10-11T00:10:00.000Z","resume_available":false}
  assert_eq(@json.parse(project(entry).unwrap()), @json.parse(expected))
  let step =
    #|{"revision":17,"controlRevision":2,"committedGeneration":6}
  let expected =
    #|{"kind":"logical_step","revision":17,"control_revision":2,"committed_generation":6,"next_step_id":null,"paused_at":"2026-10-11T00:05:00.000Z","expires_at":"2026-10-11T00:10:00.000Z"}
  assert_eq(@json.parse(project(step).unwrap()), @json.parse(expected))
  for invalid in ["{", "[]", "null"] {
    assert_eq(project(invalid), Err("InvalidClientInspectPark"))
  }
}
