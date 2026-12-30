///|
fn native_model_evidence_test_outcome(
  category : String,
) -> @publication.RunEvidenceValue {
  @publication.seal_run_evidence_value(
    "model_attempt_outcome",
    "{\"attempt_cid\":\"sha256:" +
    "c".repeat(64) +
    "\",\"category\":\"" +
    category +
    "\",\"failure\":null,\"slot_cid\":\"sha256:" +
    "b".repeat(64) +
    "\",\"version\":\"actql-model-attempt-outcome/0.1\"}",
    16384,
    256,
    8,
  ).unwrap()
}

///|
test "Native Model Raw custody encrypts exact binary response and confirms the original cell" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("model-raw-evidence", 65536L)
    is Some((store, authority, library, root)) else {
    abort(
      "Native Model Raw custody requires an isolated Store and crypto fixture",
    )
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  // Physical projection fixture only. In production the Store obtains all
  // five fields from a Common-bound descriptor, under that original authority.
  let cid = "sha256:" + "a".repeat(64)
  let holding = "sha256:" + "b".repeat(64)
  let descriptor = "{\"http_status\":429}"
  let content = "sha256:53d9a2dfbbf01d69b132e7d141e5c7b8cafaa464fc86eff90b1091b7a0439f7f"
  let bytes = b"\x00\xff\x80\xa0x\n"
  let selection = (cid, holding, descriptor, content, 6)
  let baseline = store.capacity_usage().unwrap().reserved_bytes
  assert_true(
    store.with_read(_ => {
      store.prepare_model_raw_payload_in_scope(
        selection, b"\x00\xff\x80\xa0x!", crypto, key,
      )
    })
    is Err(DigestMismatch),
  )
  assert_true(
    store.with_read(_ => {
      store.prepare_model_raw_payload_in_scope(selection, b"", crypto, key)
    })
    is Err(DigestMismatch),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, baseline)
  let custody = store
    .with_read(_ => {
      store.prepare_model_raw_payload_in_scope(selection, bytes, crypto, key)
    })
    .unwrap()
  assert_true(
    custody.store.with_read(store_read => custody.read(store_read))
    is Err(Database(@sqlite.NotFound)),
  )
  custody.store.with_write(store_write => custody.persist(store_write)).unwrap()
  let (encrypted, retired) = custody.store
    .with_read(store_read => custody.read(store_read))
    .unwrap()
  assert_false(retired)
  let expected = b"{\"http_status\":429}\nAP+AoHgK"
  assert_true(encrypted.body != expected)
  assert_eq(
    crypto
    .open_private_evidence(key, "model_raw_response", cid, encrypted.body)
    .unwrap(),
    expected,
  )
  assert_true(
    crypto.open_private_evidence(
      key,
      "model_attempt_outcome",
      cid,
      encrypted.body,
    )
    is Err(CipherRejected),
  )
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    baseline + custody.reservation_bytes,
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let original = reopened
    .with_read(_ => {
      reopened.prepare_model_raw_payload_in_scope(selection, bytes, crypto, key)
    })
    .unwrap()
  original.store
  .with_write(store_write => original.persist(store_write))
  .unwrap()
  let (confirmed, retired) = original.store
    .with_read(store_read => original.read(store_read))
    .unwrap()
  assert_false(retired)
  assert_eq(confirmed.body, encrypted.body)
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    baseline + custody.reservation_bytes,
  )
  assert_true(reopened.close().unwrap())
}

///|
test "Native dependent Model reobserves only the original entered Raw payload" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("model-entered-proof", 65536L)
    is Some((store, authority, library, root)) else {
    abort("Native entered Model Raw requires its isolated Store and Crypto")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let cid = "sha256:" + "a".repeat(64)
  let holding = "sha256:" + "b".repeat(64)
  let descriptor = "{\"http_status\":200}"
  let bytes = b"{\xc3(}"
  let selected = (
    cid,
    holding,
    descriptor,
    "sha256:" + @sha.hex(bytes),
    bytes.length(),
  )
  let table = "model_evidence_custody"
  assert_true(
    store.with_read(read => {
      store.observe_entered_model_raw_extent(selected, read)
    })
    is Err(Database(@sqlite.NotFound)),
  )
  let original = store
    .with_read(_ => {
      store.prepare_model_raw_payload_in_scope(selected, bytes, crypto, key)
    })
    .unwrap()
  original.store
  .with_write(store_write => original.persist(store_write))
  .unwrap()
  let committed = store.database.read(table, holding).unwrap()
  assert_eq(committed.revision, 0L)
  let usage = store.capacity_usage().unwrap()
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let (extent, quote) = reopened
    .with_read(read => reopened.observe_entered_model_raw_extent(selected, read))
    .unwrap()
  assert_eq(quote.envelope_bytes, committed.body.length())
  assert_true(
    quote.workspace.owned_wire_bytes > committed.body.length().to_int64(),
  )
  extent.store
  .with_publication_read(fn(read) { read.verify_original(extent, crypto, key) })
  .unwrap()
  assert_true(
    extent.store.with_publication_read(fn(read) {
      read.verify_original(extent, crypto, Bytes::make(32, 0))
    })
    is Err(PrivateEvidence(_)),
  )
  let (foreign, _, _, _) = native_payload_fixture(
    "model-entered-foreign-store", 65536L,
  ).unwrap()
  assert_true(
    foreign.with_publication_read(read => {
      read.verify_original(extent, crypto, key)
    })
    is Err(InvalidConfiguration),
  )
  assert_true(foreign.close().unwrap())
  // Each authenticated fixture keeps the original extent and AAD. The
  // physical Read still rejects a different descriptor, body or Base64 form.
  let variants = [
    ("{\"http_status\":201}\ne8MofQ==", StateCollision),
    (descriptor + "\ne8MoXQ==", DigestMismatch),
    (descriptor + "\ne8MowwA=", DigestMismatch),
    (descriptor + "\ne8MofR==", StateCollision),
  ]
  for (wire, issue) in variants {
    let other = crypto
      .seal_private_evidence(key, "model_raw_response", cid, @utf8.encode(wire))
      .unwrap()
    assert_eq(other.length(), committed.body.length())
    reopened.database.begin_immediate().unwrap()
    reopened.database.remove_exact(table, holding, 0L, committed.body).unwrap()
    assert_eq(reopened.database.insert(table, holding, other).unwrap(), 0L)
    reopened.database.commit().unwrap()
    let observed = extent.store.with_publication_read(read => {
      read.verify_original(extent, crypto, key)
    })
    assert_true(
      match (issue, observed) {
        (StateCollision, Err(StateCollision))
        | (DigestMismatch, Err(DigestMismatch)) => true
        _ => false
      },
      msg=wire,
    )
    assert_eq(reopened.database.read(table, holding).unwrap().body, other)
    reopened.database.begin_immediate().unwrap()
    reopened.database.remove_exact(table, holding, 0L, other).unwrap()
    assert_eq(
      reopened.database.insert(table, holding, committed.body).unwrap(),
      0L,
    )
    reopened.database.commit().unwrap()
  }
  extent.store
  .with_publication_read(read => read.verify_original(extent, crypto, key))
  .unwrap()
  reopened.database.begin_immediate().unwrap()
  assert_eq(
    reopened.database
    .compare_exchange(table, holding, 0L, committed.body)
    .unwrap(),
    1L,
  )
  reopened.database.commit().unwrap()
  assert_true(
    extent.store.with_publication_read(fn(read) {
      read.verify_original(extent, crypto, key)
    })
    is Err(Database(_)),
  )
  assert_true(
    reopened.with_read(read => {
      reopened.observe_entered_model_raw_extent(selected, read)
    })
    is Err(RecoveryRequired),
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    usage.reserved_bytes,
  )
  assert_true(reopened.close().unwrap())
}

///|
test "Native settled Model Raw descriptor reopens the exact bounded cell" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("model-raw-descriptor", 65536L)
    is Some((store, authority, library, root)) else {
    abort("Native Raw descriptor requires its isolated Store and Crypto")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let definition = native_commit_fixture(
      store, authority, "model-raw-descriptor",
    ).run_definition
  let definition_cid = @publication.publication_contract_identity(definition)
  let scope = "sha256:" + "a".repeat(64)
  let slot = "sha256:" + "b".repeat(64)
  let attempt = "sha256:" + "c".repeat(64)
  let policy = "sha256:" + "d".repeat(64)
  let profile = "sha256:" + "e".repeat(64)
  let bytes = Bytes::make(4096, b'R')
  let content = "sha256:" + @sha.hex(bytes)
  let body =
    $|{"attempt":1,"attempt_cid":"\{attempt}","byte_count":4096,"content_cid":"\{content}","effective_data_policy_cid":"\{policy}","http_status":429,"observed_at":"2026-10-12T00:00:01.000Z","phase":"entered","raw_capture_policy_cid":"\{policy}","response_profile_cid":"\{profile}","run_definition_cid":"\{definition_cid}","scope_cid":"\{scope}","slot_cid":"\{slot}","store_authority_cid":"\{authority}","transport_eof":true,"version":"actql-model-raw-response/0.1"}
  let original = @publication.seal_run_evidence_value(
    "model_raw_response", body, 8192, 128, 8,
  ).unwrap()
  let cid = @publication.run_evidence_value_identity(original)
  let wire = @publication.run_evidence_value_json(original)
  let entered = @publication.model_scoped_private_holding_cid(
    definition, authority, scope, slot, attempt, 1, "entered", "model_raw_response",
  ).unwrap()
  let settled = @publication.model_scoped_private_holding_cid(
    definition, authority, scope, slot, attempt, 1, "settled", "model_raw_response",
  ).unwrap()
  // An authored canonical descriptor alone cannot enter the warm writer.
  assert_true(
    store.prepare_model_evidence_custody(
      definition, scope, slot, attempt, original, crypto, key,
    )
    is Err(StateCollision),
  )
  let raw = store
    .with_read(_ => {
      store.prepare_model_raw_payload_in_scope(
        (cid, entered, wire, content, bytes.length()),
        bytes,
        crypto,
        key,
      )
    })
    .unwrap()
  raw.store.with_write(store_write => raw.persist(store_write)).unwrap()
  assert_true(
    store.with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        attempt,
        RawDescriptor,
        cid,
      )
    })
    is Err(Database(@sqlite.NotFound)),
  )
  // Install the independent evidence fixture under the same private commit
  // owner that production calls after accepting the original Raw receipt.
  let descriptor = prepare_private_effect_custody(
    store, settled, model_raw_descriptor_aad_role, cid, wire, "model_evidence_custody",
    "model-evidence", "{\"cleanup_complete\":true}", crypto, key,
  ).unwrap()
  descriptor.store
  .with_write(store_write => descriptor.persist(store_write))
  .unwrap()
  let full_size = raw.reservation_bytes
  let usage = store.capacity_usage().unwrap()
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let (extent, quote) = reopened
    .with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        attempt,
        RawDescriptor,
        cid,
      )
    })
    .unwrap()
  assert_true(extent.original.header.body_bytes < full_size)
  assert_true(quote.retained.owned_utf16_units >= wire.length().to_int64())
  assert_eq(
    extent.store
    .with_publication_read(fn(read) {
      read.read_original_wire(extent, crypto, key)
    })
    .unwrap(),
    wire,
  )
  assert_true(
    extent.store.with_publication_read(fn(read) {
      read.read_original_wire(extent, crypto, Bytes::make(32, 0))
    })
    is Err(PrivateEvidence(_)),
  )
  assert_true(
    reopened.with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        "sha256:" + "f".repeat(64),
        RawDescriptor,
        cid,
      )
    })
    is Err(Database(@sqlite.NotFound)),
  )
  let (wrong_cid, _) = reopened
    .with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        attempt,
        RawDescriptor,
        "sha256:" + "f".repeat(64),
      )
    })
    .unwrap()
  assert_true(
    wrong_cid.store.with_publication_read(fn(read) {
      read.read_original_wire(wrong_cid, crypto, key)
    })
    is Err(PrivateEvidence(_)),
  )
  let wrong_role = {
    ..extent,
    holding: entered,
    original: {
      ..extent.original,
      header: reopened.database
      .observe_body_extent("model_evidence_custody", entered)
      .unwrap(),
    },
  }
  assert_true(
    wrong_role.store.with_publication_read(fn(read) {
      read.read_original_wire(wrong_role, crypto, key)
    })
    is Err(PrivateEvidence(_)),
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    usage.reserved_bytes,
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_objects,
    usage.reserved_objects,
  )
  let retired = { ..descriptor, store: reopened, }
  assert_true(
    retired.store
    .with_write(
      store_write => retired.retry_cleanup(store_write),
      cleanup_work=true,
    )
    .unwrap(),
  )
  assert_true(
    extent.store.with_publication_read(fn(read) {
      read.read_original_wire(extent, crypto, key)
    })
    is Err(Database(_)),
  )
  assert_true(reopened.close().unwrap())
  crypto.close_checked().unwrap()
}

///|
// Actual SQLite/filesystem/AEAD Store, with authored evidence and Scope DATA.
// This does not claim original Model invocation, Journal settlement or ACK.
test "Native Model evidence preserves ciphertext and quota across reopen and failed retirement" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("model-evidence", 65536L)
    is Some((store, authority, library, root)) else {
    abort(
      "Native Model evidence requires its original isolated Store and crypto fixture",
    )
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let definition = native_commit_fixture(store, authority, "model-evidence").run_definition
  let scope = "sha256:" + "a".repeat(64)
  let slot = "sha256:" + "b".repeat(64)
  let attempt = "sha256:" + "c".repeat(64)
  let original = native_model_evidence_test_outcome("ok")
  let baseline = store.capacity_usage().unwrap().reserved_bytes
  let custody = store
    .prepare_model_evidence_custody(
      definition, scope, slot, attempt, original, crypto, key,
    )
    .unwrap()
  assert_true(custody.confirm() is Err(Database(@sqlite.NotFound)))
  custody.persist().unwrap()
  let reserved = custody.reserved_bytes()
  assert_true(reserved > 0L)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, baseline + reserved)
  let holding = custody.private_custody.holding
  let encrypted = store.database
    .read("model_evidence_custody", holding)
    .unwrap()
  assert_true(
    encrypted.body !=
    @utf8.encode(@publication.run_evidence_value_json(original)),
  )
  assert_eq(
    @publication.run_evidence_value_identity(custody.confirm().unwrap()),
    @publication.run_evidence_value_identity(original),
  )
  // Same immutable cell: a fresh constructor/nonce cannot overwrite its bytes.
  let same = store
    .prepare_model_evidence_custody(
      definition, scope, slot, attempt, original, crypto, key,
    )
    .unwrap()
  same.persist().unwrap()
  assert_eq(
    store.database.read("model_evidence_custody", holding).unwrap().body,
    encrypted.body,
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, baseline + reserved)
  assert_false(custody.reconcile_original_store_return().unwrap())
  assert_true(store.close().unwrap())
  assert_true(custody.reconcile_original_store_return().unwrap())
  let reopened = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let semantic_cid = @publication.run_evidence_value_identity(original)
  let (extent, quote) = reopened
    .with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        attempt,
        Outcome,
        semantic_cid,
      )
    })
    .unwrap()
  let original_wire = @publication.run_evidence_value_json(original)
  assert_eq(
    extent.store
    .with_publication_read(fn(read) {
      read.read_original_wire(extent, crypto, key)
    })
    .unwrap(),
    original_wire,
  )
  assert_true(
    quote.retained.owned_utf16_units >= original_wire.length().to_int64(),
  )
  assert_true(
    reopened.with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        attempt,
        Capture,
        semantic_cid,
      )
    })
    is Err(Database(@sqlite.NotFound)),
  )
  let read_outcome = (selected_scope, read_key) => {
    reopened.with_publication_read(read => {
      read
      .model_settlement_restore_construction(
        definition,
        selected_scope,
        slot,
        attempt,
        Outcome,
        semantic_cid,
      )
      .bind(selected => read.read_original_wire(selected.0, crypto, read_key))
    })
  }
  assert_eq(read_outcome(scope, key).unwrap(), original_wire)
  assert_true(
    read_outcome("sha256:" + "d".repeat(64), key)
    is Err(Database(@sqlite.NotFound)),
  )
  assert_true(
    read_outcome(scope, Bytes::make(32, 0))
    is Err(PrivateEvidence(@signature.CipherRejected)),
  )
  // The original writer input remains separately available to the owning
  // cleanup path. Reading the settled outcome does not construct a writer.
  let restored = reopened
    .prepare_model_evidence_custody(
      definition, scope, slot, attempt, original, crypto, key,
    )
    .unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(restored.confirm().unwrap()),
    semantic_cid,
  )
  // A conflicting admitted outcome cannot replace or retire the old one.
  let conflicting = reopened
    .prepare_model_evidence_custody(
      definition,
      scope,
      slot,
      attempt,
      native_model_evidence_test_outcome("result_unknown"),
      crypto,
      key,
    )
    .unwrap()
  assert_true(conflicting.persist() is Err(_))
  assert_true(conflicting.retry_cleanup() is Err(_))
  assert_eq(
    reopened.database.read("model_evidence_custody", holding).unwrap().body,
    encrypted.body,
  )
  reopened.allocation_failure.val = Some(step => {
    if step == "model-evidence-before-capacity-release" {
      Some(StateCollision)
    } else {
      None
    }
  })
  assert_true(restored.retry_cleanup() is Err(StateCollision))
  assert_true(restored.confirm() is Err(RecoveryRequired))
  assert_true(
    extent.store.with_publication_read(fn(read) {
      read.read_original_wire(extent, crypto, key)
    })
    is Err(Database(_)),
  )
  assert_true(
    reopened.with_publication_read(fn(read) {
      read.model_settlement_restore_construction(
        definition,
        scope,
        slot,
        attempt,
        Outcome,
        semantic_cid,
      )
    })
    is Err(RecoveryRequired),
  )
  assert_eq(
    reopened.capacity_usage().unwrap().reserved_bytes,
    baseline + reserved,
  )
  reopened.close().unwrap() |> ignore
  let final_store = open_store(library, root, authority, 65536L, 8L, 65536L).unwrap()
  let pending = final_store
    .prepare_model_evidence_custody(
      definition, scope, slot, attempt, original, crypto, key,
    )
    .unwrap()
  assert_true(pending.persist() is Err(RecoveryRequired))
  assert_true(pending.retry_cleanup().unwrap())
  assert_false(pending.retry_cleanup().unwrap())
  assert_eq(final_store.capacity_usage().unwrap().reserved_bytes, baseline)
  assert_true(final_store.close().unwrap())
}

///|
test "Native saved Model settlement opens one Store Read for four original encrypted evidence leaves" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY") is Some(path) &&
    native_payload_fixture("model-settlement-four-leaves", 65536L)
    is Some((store, authority, _, _)) else {
    abort("Native saved Model settlement requires physical Crypto and SQLite")
  }
  let crypto = @signature.load_library(path).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let definition = native_commit_fixture(
      store, authority, "model-settlement-four-leaves",
    ).run_definition
  let scope = "sha256:" + "a".repeat(64)
  let slot = "sha256:" + "b".repeat(64)
  let attempt = "sha256:" + "c".repeat(64)
  let roles : Array[(ModelSettlementReadRole, String, String)] = [
    (Accounting, "model_attempt_accounting", "model_attempt_accounting"),
    (Outcome, "model_attempt_outcome", "model_attempt_outcome"),
    (Capture, "model_slot_capture", "model_slot_capture"),
    (RawDescriptor, "model_raw_response", model_raw_descriptor_aad_role),
  ]
  // Physical fixture, independent of Journal decoding and Model execution.
  let leaves = []
  for (role, identity, aad) in roles {
    let wire = "{\"fixture\":\"" + identity + "\"}"
    let plain = @utf8.encode(wire)
    let cid = "sha256:" + @sha.hex(plain)
    let holding = @publication.model_scoped_private_holding_cid(
      definition, authority, scope, slot, attempt, 1, "settled", identity,
    ).unwrap()
    let ciphertext = crypto.seal_private_evidence(key, aad, cid, plain).unwrap()
    store.database
    .insert("model_evidence_custody", holding, ciphertext)
    .unwrap()
    |> ignore
    leaves.push((role, cid, wire))
  }
  let entries = Ref(0)
  let entry = counted_standalone_publication_read(entries)
  let (opened, points) = entry
    .with_read(store, read => {
      let points = []
      for (role, cid, wire) in leaves {
        let (point, layout) = match
          read.model_settlement_restore_construction(
            definition, scope, slot, attempt, role, cid,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if layout.envelope_bytes <= @utf8.encode(wire).length() {
          return Err(StateCollision)
        }
        match read.read_original_wire(point, crypto, key) {
          Ok(exact) if exact == wire => points.push(point)
          Ok(_) => return Err(DigestMismatch)
          Err(issue) => return Err(issue)
        }
      }
      Ok((read, points))
    })
    .unwrap()
  assert_eq(points.length(), 4)
  assert_eq(entries.val, 1)
  assert_true(
    opened.read_original_wire(points[0], crypto, key)
    is Err(InvalidConfiguration),
  )
  assert_true(store.close().unwrap())
}

///|
test "Native Model capture and review seal the existing protocol roles at their selected extents" {
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let cid = "sha256:" + "0".repeat(64)
  let input_aad = @publication.private_evidence_aad("captured_input", cid).unwrap()
  let review_aad = @publication.private_evidence_aad("review_projection", cid).unwrap()
  let review = b"original review"
  let envelope = seal_original_private_evidence(
    crypto,
    key,
    review_aad,
    review,
    @publication.EvidenceLeaf,
  ).unwrap()
  assert_eq(
    open_original_private_evidence(
      crypto,
      key,
      review_aad,
      envelope,
      @publication.EvidenceLeaf,
    ).unwrap(),
    review,
  )
  assert_true(
    open_original_private_evidence(
      crypto,
      key,
      input_aad,
      envelope,
      @publication.EvidenceLeaf,
    )
    is Err(PrivateEvidence(CipherRejected)),
  )
  let input = Bytes::make(1048577, 0x2a)
  let envelope = seal_original_private_evidence(
    crypto,
    key,
    input_aad,
    input,
    @publication.ModelInput,
  ).unwrap()
  assert_eq(
    envelope.length(),
    @publication.private_evidence_record_bytes(
      input.length(),
      extent=@publication.ModelInput,
    ).unwrap(),
  )
  assert_true(
    open_original_private_evidence(
      crypto,
      key,
      input_aad,
      envelope,
      @publication.EvidenceLeaf,
    )
    is Err(PrivateEvidence(InvalidInput)),
  )
  assert_eq(
    open_original_private_evidence(
      crypto,
      key,
      input_aad,
      envelope,
      @publication.ModelInput,
    ).unwrap(),
    input,
  )
  crypto.close_checked().unwrap()
}

///|
test "Native Model Review locates only an absent body as missing" {
  let (store, _, _, _) = native_payload_fixture("model-review-routing", 65536L).unwrap()
  let crypto = @signature.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_CRYPTO_LIBRARY").unwrap(),
  ).unwrap()
  let key = Bytes::makei(32, i => i.to_byte())
  let cid = "sha256:" + "1".repeat(64)
  let (target, _, role, identity) = checkpoint_review_holding_original(cid)
  let find_review = () => {
    store.with_publication_read(read => {
      read.read_checkpoint_review_holding(cid, crypto, key, _ => true)
    })
  }
  assert_true(find_review() is Ok(None))
  let envelope = seal_original_private_evidence(
    crypto,
    key,
    @publication.private_evidence_aad(role, identity).unwrap(),
    b"original review",
    @publication.EvidenceLeaf,
  ).unwrap()
  store.database.insert(target.namespace_name, target.key, envelope).unwrap()
  |> ignore
  assert_true(find_review() is Err(StateCollision | Database(@sqlite.NotFound)))
  assert_true(store.close().unwrap())
  crypto.close_checked().unwrap()
}
