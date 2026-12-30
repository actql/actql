///|
#cfg(any(target="native", target="js"))
let lookup_store_bytes : Bytes = b"{\"files\":[]}\r\n"

///|
#cfg(any(target="native", target="js"))
fn lookup_store_metadata(
  authority : String,
  attempt : Int32,
  size~ : Int32 = lookup_store_bytes.length(),
  digest~ : String = "sha256:a8bf9b3131e6a28a3250de1fdd00722589d09f3e7da7fc16ca322a90465880b1",
) -> @publication.PublicationContract {
  let slot = "sha256:" + "a".repeat(64)
  // Node crypto SHA-256 of the authored bytes, including the final CRLF.
  let body =
    $|{"version":"actql-lookup-raw-response/0.1","call_slot_cid":"\{slot}","network_attempt":\{attempt},"content_cid":"\{digest}","size_bytes":\{size},"media_type":"application/json","captured_at":"2026-10-26T00:00:00.000Z","effective_data_policy_cid":"\{slot}","effective_retention_policy_cid":"\{slot}","issuer_id":"component","authority_scope_cid":"\{authority}"}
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
    let crypto = @signature.bind_local_crypto(
      @node_filesystem.node_local_crypto(),
    ).unwrap()
    defer crypto.close_checked().unwrap()
    let protection = store
      .prepare_lookup_raw_protection(crypto, Bytes::makei(32, i => i.to_byte()))
      .unwrap()
    let foreign = @publication.result_definition_contract(
      @publication.prepare_result_definition(authority, "other-purpose").unwrap(),
    )
    assert_true(
      store.prepare_lookup_raw_custody(foreign, holding, protection)
      is Err(StateCollision),
    )
    let lookup = store
      .prepare_lookup_raw_custody(original, holding, protection)
      .unwrap()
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
    check_private_lookup_storage(lookup, original, protection)
    // The Source projects the verified receipt after returning its I/O.
    assert_true(lookup.retry_cleanup().unwrap())
    assert_true(lookup.matches_lookup_raw_confirmed(original))
    check_wrong_lookup_key(store, crypto, original, holding)
    assert_true(store.close().unwrap())
    assert_false(lookup.matches_lookup_raw_confirmed(original))
  })
}

///|
// Observe the actual generation and SQLite body independently of the custody
// confirmation. The 14 authored bytes fit a single original evidence leaf.
#cfg(any(target="native", target="js"))
fn check_private_lookup_storage(
  child : CapturedContentCustody,
  original : @publication.PublicationContract,
  protection : NativeLookupRawProtection,
) -> Unit raise {
  let store = child.store
  let row = store
    .with_read(read => {
      database(read.read(captured_content_namespace, child.holding))
    })
    .unwrap()
  assert_eq(row.revision, 1L)
  let generation = child.generation.unwrap()
  let reader = store.root.open_reader(child.name, generation).unwrap()
  let content = reader.next(64).unwrap().bytes
  assert_true(reader.next(1).unwrap().eof)
  reader.finish().unwrap()
  reader.close().unwrap()
  assert_eq(content.length(), lookup_store_bytes.length())
  assert_false(content == lookup_store_bytes)
  for body in [row.body, child.intent, child.retired_record] {
    assert_false(@utf8.decode_lossy(body).contains("call_slot_cid"))
    assert_false(@utf8.decode_lossy(body).contains("application/json"))
  }
  guard @run_host.read_client_captured_content_record(
      child.holding,
      1L,
      row.body,
      store.max_record_bytes,
    )
    is Some(CapturedContentSealed(wire, _, _, _)) else {
    fail("Missing sealed raw record")
  }
  let (descriptor_aad, content_aad) = @publication.lookup_raw_response_evidence_aad(
    original,
  ).unwrap()
  let crypto = protection.crypto
  let key = protection.key
  let envelope = @utf8.encode(wire)
  let metadata = @utf8.encode(@publication.publication_contract_json(original))
  let opened = open_original_private_evidence(
    crypto,
    key,
    descriptor_aad,
    envelope,
    EvidenceLeaf,
  ).unwrap()
  assert_eq(opened.length(), metadata.length() + 28)
  assert_eq(opened[:metadata.length()].to_owned(), metadata)
  let frame = opened[metadata.length():metadata.length() + 12].to_owned() +
    content +
    opened[metadata.length() + 12:].to_owned()
  assert_eq(
    crypto
    .original_private_evidence_cipher(
      key,
      content_aad,
      frame,
      lookup_store_bytes.length(),
      false,
    )
    .unwrap(),
    lookup_store_bytes,
  )
  let other = lookup_store_metadata(store.authority_cid, 2)
  let (other_descriptor, other_content) = @publication.lookup_raw_response_evidence_aad(
    other,
  ).unwrap()
  let model = @publication.private_evidence_aad(
    "model_raw_response",
    @publication.publication_contract_identity(original),
  ).unwrap()
  for aad in [model, content_aad, other_descriptor] {
    assert_true(
      open_original_private_evidence(crypto, key, aad, envelope, EvidenceLeaf)
      is Err(_),
    )
  }
  for aad in [model, descriptor_aad, other_content] {
    assert_true(
      crypto.original_private_evidence_cipher(
        key,
        aad,
        frame,
        lookup_store_bytes.length(),
        false,
      )
      is Err(_),
    )
  }
  // A prior naked descriptor cannot serve as a sealed response.
  guard child.original is LookupRaw(raw) else { fail("Missing raw owner") }
  let unprotected = captured_content_record(
    child.holding,
    @publication.publication_contract_json(original),
    SealedContent(captured_content_mark(generation)),
    store.max_record_bytes,
  ).unwrap()
  assert_true(
    captured_content_generation(
      unprotected,
      child.holding,
      child.wire,
      store.max_record_bytes,
      raw~,
    )
    is Err(StateCollision),
  )
}

///|
#cfg(any(target="native", target="js"))
fn check_wrong_lookup_key(
  store : Store,
  crypto : @signature.Library,
  original : @publication.PublicationContract,
  holding : String,
) -> Unit raise {
  assert_true(
    store.prepare_lookup_raw_protection(crypto, b"")
    is Err(PrivateEvidence(InvalidInput)),
  )
  let foreign = store
    .prepare_lookup_raw_protection(
      crypto,
      Bytes::makei(32, i => (31 - i).to_byte()),
    )
    .unwrap()
  let child = store
    .prepare_lookup_raw_custody(original, holding, foreign)
    .unwrap()
  assert_true(child.restore() is Err(StateCollision))
  assert_false(child.matches_lookup_raw_confirmed(original))
  assert_true(child.retry_cleanup().unwrap())
}

///|
// These SHA-256 values come from Node crypto on the empty byte sequence and
// on 1,048,589 copies of 0xac. One is empty and the other spans two leaves.
#cfg(target="js")
test "lookup raw reads the exact empty and multi-leaf originals across a Store return" {
  let authority = captured_recovery_cid("lookup-raw-extents")
  let key = Bytes::makei(32, i => i.to_byte())
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  for
    (size, digest) in [
      (
        0, "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
      ),
      (
        1048589, "sha256:cec5d7dbd15b9f0971fe021c3e89fcb465fe3c5d463010ff897478800466e761",
      ),
    ] {
    let path = writer_loan_test_directory()
    let holding = captured_recovery_cid(digest)
    let original = lookup_store_metadata(authority, 1, digest~, size~)
    let count = size.to_int64()
    for initialize in [true, false] {
      captured_recovery_store(
        path,
        authority,
        initialize~,
        payload_bytes=count + 1L,
        store => {
          let protection = store
            .prepare_lookup_raw_protection(crypto, key)
            .unwrap()
          let inventory = store
            .lookup_raw_custody_construction_inventory(11111, original)
            .unwrap()
          assert_true(inventory.owned_wire_bytes > count)
          let child = store
            .prepare_lookup_raw_custody(original, holding, protection)
            .unwrap()
          if initialize {
            child.persist(Bytes::makei(size, _ => (0xac : Byte))).unwrap()
          } else {
            child.restore().unwrap()
          }
          child.confirm(11111).unwrap()
          assert_true(child.matches_lookup_raw_confirmed(original))
          assert_true(child.retry_cleanup().unwrap())
          assert_true(child.retained_inventory() is Some(_))
          let usage = store.capacity_usage().unwrap()
          assert_eq((usage.reserved_bytes, usage.reserved_objects), (count, 1L))
          assert_true(store.close().unwrap())
        },
      )
    }
  }
}

///|
// Keep the original device, inode and length. Only authenticated readback
// can detect this fixture's one changed ciphertext byte.
#cfg(target="js")
extern "js" fn change_lookup_file_byte(
  directory : String,
  name : String,
) -> Unit =
  #| (directory, name) => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const fd = fs.openSync(fs.realpathSync(directory) + '/results/' + name, 'r+');
  #|   try {
  #|     const byte = Buffer.alloc(1);
  #|     if (fs.readSync(fd, byte, 0, 1, 0) !== 1) throw Error('missing original');
  #|     byte[0] ^= 1;
  #|     if (fs.writeSync(fd, byte, 0, 1, 0) !== 1) throw Error('missing write');
  #|   } finally { fs.closeSync(fd); }
  #| }

///|
#cfg(target="js")
test "an altered lookup generation fails authentication without a second write or quota release" {
  let path = writer_loan_test_directory()
  let authority = captured_recovery_cid("lookup-raw-integrity")
  let holding = captured_recovery_cid("lookup-raw-integrity-holding")
  let original = lookup_store_metadata(authority, 1)
  let crypto = @signature.bind_local_crypto(
    @node_filesystem.node_local_crypto(),
  ).unwrap()
  defer crypto.close_checked().unwrap()
  captured_recovery_store(path, authority, initialize=true, store => {
    let protection = store
      .prepare_lookup_raw_protection(crypto, Bytes::makei(32, i => i.to_byte()))
      .unwrap()
    let child = store
      .prepare_lookup_raw_custody(original, holding, protection)
      .unwrap()
    let opens = []
    let restore = observe_lookup_store_opens(path, child.staging, child.name, event => {
      opens.push(event)
    })
    defer restore()
    child.persist(lookup_store_bytes).unwrap()
    let generation = child.generation.unwrap()
    change_lookup_file_byte(path, child.name)
    assert_eq(
      store.root.inspect_generation(child.name).unwrap(),
      Some(generation),
    )
    assert_true(child.confirm(2) is Err(DigestMismatch))
    assert_false(child.matches_lookup_raw_confirmed(original))
    assert_true(child.retry_cleanup().unwrap())
    let second = store
      .prepare_lookup_raw_custody(original, holding, protection)
      .unwrap()
    assert_true(second.persist(lookup_store_bytes) is Err(RecoveryRequired))
    assert_true(second.retry_cleanup().unwrap())
    assert_eq(opens.filter(event => event == "writer").length(), 1)
    let usage = store.capacity_usage().unwrap()
    assert_eq(
      (usage.reserved_bytes, usage.reserved_objects),
      (lookup_store_bytes.length().to_int64(), 1L),
    )
    assert_true(store.close().unwrap())
  })
}

///|
#cfg(any(target="native", target="js"))
fn check_lookup_record_limit(
  store : Store,
  crypto : @signature.Library,
  holding : String,
  plan : @run_host.ClientCapturedContentStoragePlan,
) -> Unit raise {
  let original = lookup_store_metadata(store.authority_cid, 1)
  // 744 bytes of authored metadata plus one 28-byte leaf header give a
  // 1160-byte envelope. Its 16 escaped quotes and the outer record with
  // size "14" require 1320 bytes even with one-digit device and inode.
  assert_eq(
    @utf8.encode(@publication.publication_contract_json(original)).length(),
    744,
  )
  let protection = store
    .prepare_lookup_raw_protection(crypto, Bytes::makei(32, i => i.to_byte()))
    .unwrap()
  let inventory = store.lookup_raw_custody_construction_inventory(3, original)
  if store.max_record_bytes == 1319 {
    for _ in 0..<2 {
      assert_true(
        store.prepare_lookup_raw_custody(original, holding, protection)
        is Err(Database(CapacityExceeded)),
      )
      assert_false(store.active_writers.contains(plan.quota_key))
      assert_true(
        store.root.inspect_generation(plan.staging_name).unwrap() is None,
      )
      assert_true(
        store.root.inspect_generation(plan.file_name).unwrap() is None,
      )
      assert_true(
        store.with_read(read => {
          database(read.read(captured_content_namespace, holding))
        })
        is Err(Database(NotFound)),
      )
      let usage = store.capacity_usage().unwrap()
      assert_eq((usage.reserved_bytes, usage.reserved_objects), (0L, 0L))
    }
    assert_true(inventory is None)
    return
  }
  // The actual exclusive writer owns the generation. A possible minimum
  // must not be rejected using an estimate of its maximum.
  assert_true(inventory is Some(_))
  let child = store
    .prepare_lookup_raw_custody(original, holding, protection)
    .unwrap()
  if store.max_record_bytes == 1358 {
    child.persist(lookup_store_bytes).unwrap()
    child.confirm(3).unwrap()
    assert_true(child.matches_lookup_raw_confirmed(original))
    let saved = store
      .with_read(read => {
        database(read.read(captured_content_namespace, holding))
      })
      .unwrap()
    let generation = store.root
      .inspect_generation(plan.file_name)
      .unwrap()
      .unwrap()
    let owner : @filesystem.NativeFileOwnership = {
      device: generation.device,
      inode: generation.inode,
    }
    let extent = lookup_raw_extent(original, 14L).unwrap()
    let exact = saved.body.length()
    assert_eq(extent.record_bound(exact, owner~), Some(exact))
    assert_eq(extent.record_bound(exact - 1, owner~), None)
    assert_eq((saved.revision, generation.size), (1L, 14L))
    let usage = store.capacity_usage().unwrap()
    assert_eq((usage.reserved_bytes, usage.reserved_objects), (14L, 1L))
  }
  assert_true(child.retry_cleanup().unwrap())
}

///|
#cfg(target="js")
test "lookup raw refuses an impossible sealed row before consuming the original holding" {
  let authority = captured_recovery_cid("lookup-raw-store")
  let holding = captured_recovery_cid("lookup-raw-holding")
  let directory = writer_loan_test_directory()
  for limit in [1319L, 1320L, 1358L] {
    captured_recovery_store(
      directory,
      authority,
      initialize=limit == 1319L,
      record_bytes=limit,
      store => {
        let crypto = @signature.bind_local_crypto(
          @node_filesystem.node_local_crypto(),
        ).unwrap()
        defer crypto.close_checked().unwrap()
        let plan = @run_host.prepare_client_captured_content_storage(
          holding,
          holding,
          limit.to_int(),
        ).unwrap()
        let opens = []
        let restore = observe_lookup_store_opens(
          directory,
          plan.staging_name,
          plan.file_name,
          event => opens.push(event),
        )
        defer restore()
        check_lookup_record_limit(store, crypto, holding, plan)
        assert_eq(opens, if limit == 1358L { ["writer", "reader"] } else { [] })
        assert_true(store.close().unwrap())
      },
    )
  }
}
