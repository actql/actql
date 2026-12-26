///|
test "interactive admission keeps its original Run, port and response extent" {
  let policy = request_limits()
  let run : RunReferenceFacts = {
    namespace_id: "ns",
    authority_scope_cid: "scope",
    run_definition_cid: "run",
  }
  let extent : RequestExtent = { bytes: 1024.0, nodes: 10000.0, depth: 64.0, }
  let tiny = { ..extent, bytes: 1.0, }
  assert_true(policy.accepts(Plan(Document, true, tiny)))
  assert_false(policy.accepts(Interactive(run, View, tiny)))
  assert_true(
    policy.accepts(Interactive(run, Sample(true, "input", "id", true), extent)),
  )
  assert_false(
    policy.accepts(
      Interactive(run, Sample(true, "input", "name", true), extent),
    ),
  )
  assert_false(
    policy.accepts(Interactive(run, Sample(true, "input", "id", false), extent)),
  )
  let command = Resume(run, "command", "resume", true, "step")
  assert_true(policy.accepts(Interactive(run, command, extent)))
  assert_false(
    policy.accepts(
      Interactive({ ..run, authority_scope_cid: "other", }, command, extent),
    ),
  )
  for
    invalid in [
      { ..extent, bytes: 1023.0, },
      { ..extent, bytes: 65537.0, },
      { ..extent, nodes: 10001.0, },
      { ..extent, depth: 64.5, },
    ] {
    assert_false(policy.accepts(Interactive(run, command, invalid)))
  }
}

///|
test "request bounds use original list cardinality before reading an item" {
  let policy = request_limits()
  let reads = Ref(0)
  let read = (index : Int32) => {
    reads.val += 1
    index.to_string()
  }
  assert_false(
    policy.accepts(Peek("source", "table", 200.0, 4194304.0, 101, read)),
  )
  assert_false(policy.accepts(Resolve(17, read)))
  assert_eq(reads.val, 0)
  assert_true(
    policy.accepts(Peek("source", "table", 200.0, 4194304.0, 100, read)),
  )
  assert_eq(reads.val, 100)
  assert_true(policy.accepts(Resolve(16, read)))
  assert_eq(reads.val, 116)
  assert_false(policy.accepts(Resolve(2, _ => "repeated")))
  assert_true(policy.accepts(Checkpoints("a".repeat(512), 100.0)))
  assert_false(policy.accepts(Checkpoints("a".repeat(513), 100.0)))
  assert_false(policy.accepts(Checkpoints("", 100.5)))
}
