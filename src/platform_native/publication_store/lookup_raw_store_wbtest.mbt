///|
#cfg(any(target="native", target="js"))
let lookup_store_bytes : Bytes = b"{\"files\":[]}\r\n"

///|
#cfg(any(target="native", target="js"))
fn lookup_store_metadata(
  authority : String,
  attempt : Int32,
) -> @publication.PublicationContract {
  let slot = "sha256:" + "a".repeat(64)
  // Node crypto SHA-256 of the authored bytes, including the final CRLF.
  let digest = "sha256:a8bf9b3131e6a28a3250de1fdd00722589d09f3e7da7fc16ca322a90465880b1"
  let body =
    $|{"version":"actql-lookup-raw-response/0.1","call_slot_cid":"\{slot}","network_attempt":\{attempt},"content_cid":"\{digest}","size_bytes":\{lookup_store_bytes.length()},"media_type":"application/json","captured_at":"2026-10-26T00:00:00.000Z","effective_data_policy_cid":"\{slot}","effective_retention_policy_cid":"\{slot}","issuer_id":"component","authority_scope_cid":"\{authority}"}
  @publication.seal_publication_contract(
    "native_file_lookup_raw_response", body, 8192, 100, 8,
  ).unwrap()
}

///|
// Observe just this Store's physical opens and return the original port even
// if an assertion fails. The checks and all storage decisions stay in MoonBit.
#cfg(target="js")
extern "js" fn observe_lookup_store_opens(
  directory : String,
  staging : String,
  payload : String,
  record : (String) -> Unit,
) -> () -> Unit =
  #| (directory, staging, payload, record) => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const base = fs.realpathSync(directory) + '/results/';
  #|   const open = fs.openSync;
  #|   fs.openSync = (path, flags, ...rest) => {
  #|     if (path === base + staging && (flags & fs.constants.O_CREAT)) record('writer');
  #|     const fd = open(path, flags, ...rest);
  #|     if (path === base + payload) record('reader');
  #|     return fd;
  #|   };
  #|   return () => { fs.openSync = open; };
  #| }

///|
#cfg(target="js")
test "lookup raw rejects a different length or digest before acquiring a Store writer" {
  let authority = captured_recovery_cid("lookup-raw-store")
  let holding = captured_recovery_cid("lookup-raw-holding")
  let original = lookup_store_metadata(authority, 1)
  let directory = writer_loan_test_directory()
  captured_recovery_store(directory, authority, initialize=true, store => {
    let foreign = @publication.result_definition_contract(
      @publication.prepare_result_definition(authority, "other-purpose").unwrap(),
    )
    assert_true(
      store.prepare_lookup_raw_custody(foreign, holding) is Err(StateCollision),
    )
    let lookup = store.prepare_lookup_raw_custody(original, holding).unwrap()
    let opens = []
    let restore = observe_lookup_store_opens(
      directory,
      lookup.staging,
      lookup.name,
      event => opens.push(event),
    )
    defer restore()
    for wrong in [b"{\"files\":[]}", b"{\"files\":[]}\n\n"] {
      assert_true(lookup.persist(wrong) is Err(DigestMismatch))
      assert_eq(opens.length(), 0)
      assert_false(store.active_writers.contains(lookup.key))
      assert_true(
        store.root.inspect_generation(lookup.staging).unwrap() is None,
      )
      assert_true(store.root.inspect_generation(lookup.name).unwrap() is None)
      assert_true(
        store.with_read(read => {
          database(read.read(captured_content_namespace, holding))
        })
        is Err(Database(@sqlite.NotFound)),
      )
      let usage = store.capacity_usage().unwrap()
      assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
    }
    // The rejected inputs have consumed neither the attempt nor its holding.
    lookup.persist(lookup_store_bytes).unwrap()
    assert_eq(opens, ["writer"])
    assert_false(lookup.matches_lookup_raw_confirmed(original))
    lookup.confirm(3).unwrap()
    assert_true(lookup.matches_lookup_raw_confirmed(original))
    assert_false(
      lookup.matches_lookup_raw_confirmed(lookup_store_metadata(authority, 1)),
    )
    assert_true(lookup.confirm(3) is Err(RecoveryRequired))
    assert_eq(opens, ["writer", "reader"])
    // The Source projects the verified receipt after returning its I/O.
    assert_true(lookup.retry_cleanup().unwrap())
    assert_true(lookup.matches_lookup_raw_confirmed(original))
    assert_true(store.close().unwrap())
    assert_false(lookup.matches_lookup_raw_confirmed(original))
  })
}
