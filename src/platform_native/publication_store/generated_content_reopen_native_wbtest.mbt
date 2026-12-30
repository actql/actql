///|
#cfg(target="native")
async test "two fresh processes read the same generated Content without a new encoder or holding" {
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let limits : @admitted.ReferenceLimits = {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  }
  let holding = native_payload_cid("generated-jsonl-reopen")
  if @env.get_env_var("ACTQL_TEST_GENERATED_CONTENT_ROOT") is Some(path) {
    let authority = @env.get_env_var("ACTQL_TEST_GENERATED_CONTENT_STORE").unwrap()
    let wire = @env.get_env_var("ACTQL_TEST_GENERATED_CONTENT_WIRE").unwrap()
    let store = open_store_owned_with_custody(
      StandaloneJournal(library),
      path,
      authority,
      18L,
      8L,
      65536L,
      true,
    ).unwrap()
    let saved = @publication.prepare_stored_generated_content_reference(
      wire,
      native_content_binding(authority),
      limits,
    ).unwrap()
    let custody = store
      .prepare_saved_generated_content_custody(saved, holding)
      .unwrap()
    custody.restore().unwrap()
    assert_true(custody.writer is None)
    custody.confirm(4).unwrap()
    let authorized = Ref(false)
    let issuer = @admitted.bind_reference_issuer(
      (_, received) => {
        received == wire && custody.matches_saved_generated_confirmed(saved)
      },
      _ => authorized.val,
    )
    assert_true(
      @publication.issue_stored_generated_content_reference(
        saved, issuer, limits,
      )
      is Err(_),
    )
    authorized.val = true
    let issued = @publication.issue_stored_generated_content_reference(
      saved, issuer, limits,
    ).unwrap()
    guard issued.value is @admitted.Reference(reference) else {
      fail("expected the original typed Content reference")
    }
    assert_eq(@admitted.reference_wire(reference), wire)
    let generation = custody.generation.unwrap()
    let reader = store.root.open_reader(custody.name, generation).unwrap()
    assert_eq(reader.next(32).unwrap().bytes, b"{\"id\":1}\n{\"id\":2}\n")
    assert_true(reader.next(1).unwrap().eof)
    reader.finish().unwrap()
    assert_true(custody.retry_cleanup().unwrap())
    let usage = store.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (18L, 1L))
    assert_true(store.close().unwrap())
    println(
      "Restored " +
      generation.device.to_string() +
      "/" +
      generation.inode.to_string(),
    )
    return
  }

  let (store, authority, path) = native_content_store_fixture(
    "generated-content-process", 18L, library,
  )
  let (candidate, output) = native_generated_jsonl(authority, limits)
  let custody = store
    .prepare_generated_content_custody(candidate, holding)
    .unwrap()
  custody.persist_generated_backing(output).unwrap()
  custody.confirm(4).unwrap()
  let wire = @publication.generated_content_reference_wire(candidate)
  let issuer = @admitted.bind_reference_issuer(
    (_, received) => {
      received == wire && custody.matches_generated_confirmed(candidate)
    },
    _ => true,
  )
  let issued = @publication.issue_generated_content_reference(
    candidate, issuer, limits,
  ).unwrap()
  guard issued.value is @admitted.Reference(reference) else {
    fail("expected an issued Content reference")
  }
  let generation = custody.generation.unwrap()
  assert_true(custody.retry_cleanup().unwrap())
  assert_true(store.close().unwrap())
  let marker = "Restored " +
    generation.device.to_string() +
    "/" +
    generation.inode.to_string()
  for _ in 0..<2 {
    let child = @async.with_timeout(30000, () => {
      @process.run(
        @env.args()[0],
        ["generated_content_reopen_native_wbtest.mbt:0-1"],
        extra_env={
          "ACTQL_TEST_GENERATED_CONTENT_ROOT": path,
          "ACTQL_TEST_GENERATED_CONTENT_STORE": authority,
          "ACTQL_TEST_GENERATED_CONTENT_WIRE": @admitted.reference_wire(
            reference,
          ),
        },
        stdout=Collect,
        stderr=Collect,
      )
    })
    assert_eq(child.exit_code, 0, msg=child.stderr_text())
    let response = child.stdout_text()
    assert_true(response.split("\n").any(line => line == marker), msg=response)
  }
}
