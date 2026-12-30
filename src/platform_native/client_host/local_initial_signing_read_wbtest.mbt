///|
#cfg(target="native")
test "retained initial packet DATA reauthenticates the current epoch key and preserves its primary fence" {
  let host = initial_signing_original_fixture("control-data-current-mac")
  let original = host.restore_initial_signing_original().unwrap()
  let header = local_initial_signing_control_header(original.control_body).unwrap()
  let packet = @base64.decode(header[1])
  let (payload, tag) = local_installation_packet_data(packet).unwrap()
  authenticate_local_installation_payload(host, payload, tag).unwrap()
  let changed = Bytes::makei(tag.length(), index => {
    if index == 0 {
      tag[index] ^ 1
    } else {
      tag[index]
    }
  })
  assert_true(
    authenticate_local_installation_payload(host, payload, changed)
    is Err(CustodyLost),
  )
  let (key, clock, revision) = read_epoch_custody(host.database).unwrap()
  let changed_key = Bytes::makei(key.length(), index => {
    if index == 0 {
      key[index] ^ 1
    } else {
      key[index]
    }
  })
  host.database.begin_immediate().unwrap()
  host.database
  .compare_exchange(
    "client_submission_epoch",
    "authority",
    revision,
    epoch_custody_body(changed_key, clock).unwrap(),
  )
  .unwrap()
  |> ignore
  host.database.commit().unwrap()
  assert_true(
    authenticate_local_installation_payload(host, payload, tag)
    is Err(CustodyLost),
  )
  host.close().unwrap()
  assert_true(
    authenticate_local_installation_payload(host, payload, tag)
    is Err(Epoch(Physical(@sqlite.DatabaseClosed))),
  )
  assert_true(
    read_local_installation_authenticated_payload(host, packet)
    is Err(Epoch(Physical(@sqlite.DatabaseClosed))),
  )
}

///|
#cfg(target="native")
test "retained control DATA keeps private public-key copies and full foreign and role admission" {
  let host = initial_signing_original_fixture("control-data-role-owner")
  let foreign = initial_signing_original_fixture("control-data-role-foreign")
  let original = host.restore_initial_signing_original().unwrap()
  let (reviewer, host_fields) = read_local_initial_signing_control_with_host_key(
      host,
      original.control_body,
    )
    .unwrap()
    .unwrap()
  let data = retain_initial_signing_control_data(
    host,
    original.control_body,
    reviewer,
    host_fields,
  ).unwrap()
  assert_true(physical_equal(data.body, original.control_body))
  let expected = data.reviewer.public_key.raw32().unwrap()
  let returned = original.public_key().unwrap().raw32().unwrap()
  let altered = Bytes::makei(returned.length(), index => {
    if index == 0 {
      returned[index] ^ 1
    } else {
      returned[index]
    }
  })
  assert_false(physical_equal(returned, expected))
  assert_false(data.reviewer.public_key.raw32().unwrap() == altered)
  assert_eq(data.reviewer.public_key.raw32().unwrap(), expected)
  let header = local_initial_signing_control_header(original.control_body).unwrap()
  let swapped = local_adoption_record([
    ("adoption_body", header[0]),
    ("initial_signing_original", header[2]),
    ("initial_host_attestation_original", header[1]),
  ]).unwrap()
  assert_true(
    read_local_initial_signing_control_with_host_key(host, swapped)
    is Err(CustodyLost),
  )
  assert_true(
    read_local_initial_signing_control_with_host_key(
      foreign,
      original.control_body,
    )
    is Err(CustodyLost),
  )
  assert_true(original.control_data is None)
  original.require_current().unwrap()
  foreign.close().unwrap()
  host.close().unwrap()
}

///|
#cfg(target="native")
test "initial signing public projection keeps exact role PEM and original public32 correspondence" {
  let host = initial_signing_original_fixture("signing-projection-original")
  let original = host.restore_initial_signing_original().unwrap()
  let independent = host.restore_initial_host_signing_original().unwrap()
  // Pure public DATA correspondence only. The entered-Read route has a
  // separate actual-pair consumer; this fixture invents no Read or Allow.
  assert_eq(
    original
    .decoded_initial_signing_public_key(
      "reviewer_proof",
      "local-signing-key.pem",
      original.public_key_pem,
      original.public_key,
    )
    .unwrap(),
    original.public_key.raw32().unwrap(),
  )
  assert_eq(
    original
    .decoded_initial_signing_public_key(
      "host_attestation",
      "local-host-attestation-key.pem",
      independent.public_key_pem,
      independent.public_key,
    )
    .unwrap(),
    independent.public_key.raw32().unwrap(),
  )
  assert_true(
    original.decoded_initial_signing_public_key(
      "host_attestation",
      "local-signing-key.pem",
      independent.public_key_pem,
      independent.public_key,
    )
    is Err(CustodyLost),
  )
  assert_true(
    original.decoded_initial_signing_public_key(
      "reviewer_proof",
      "local-signing-key.pem",
      original.public_key_pem,
      independent.public_key,
    )
    is Err(CustodyLost),
  )
  assert_true(
    original.decoded_initial_signing_public_key(
      "reviewer_proof",
      "local-signing-key.pem",
      original.public_key_pem + "\n",
      original.public_key,
    )
    is Err(CustodyLost),
  )
  host.close().unwrap()
}

///|
#cfg(target="native")
test "initial signing public projection refuses missing and foreign original Host key pairs" {
  let host = initial_signing_original_fixture("signing-projection-owner")
  let foreign = initial_signing_original_fixture("signing-projection-foreign")
  let original = host.restore_initial_signing_original().unwrap()
  let other = foreign.restore_initial_host_signing_original().unwrap()
  assert_true(
    original.decoded_initial_signing_public_key(
      "host_attestation",
      "local-host-attestation-key.pem",
      other.public_key_pem,
      other.public_key,
    )
    is Err(CustodyLost),
  )
  let absent = { ..original, host_public_key: None, }
  let actual = host.restore_initial_host_signing_original().unwrap()
  assert_true(
    absent.decoded_initial_signing_public_key(
      "host_attestation",
      "local-host-attestation-key.pem",
      actual.public_key_pem,
      actual.public_key,
    )
    is Err(CustodyLost),
  )
  foreign.close().unwrap()
  host.close().unwrap()
}

///|
#cfg(target="native")
test "initial signing cannot turn copied callback metadata into an original Read or cached Allow" {
  let (host, _) = initial_reviewer_fixture("signing-read-no-fabricated-scope")
  let original = host.restore_initial_signing_original().unwrap()
  let material = host.adopted_current_material().unwrap()
  let library = local_journal_test_library()
  let capture = prepare_native_local_journal_capture(
    host.session,
    library,
    host.epoch.crypto,
    100.0,
    8,
    8388608L,
  )
  // Negative-only copied metadata. This fixture has NO original Arena pair;
  // the positive actual Read/SQL case belongs to native_client's real owner.
  capture.opening = JournalAcquired(host)
  capture.read_operation = capture.read_operation.try_enter().unwrap()
  capture.read_material = Some(material)
  let scoped = { ..original, original_read: Some((capture, material)), }
  let tuple : @authorization.AccessTuple = {
    principal: "machine-user",
    connection: "cli",
    resource: "run",
    operation: "resolve",
  }
  let actual_allow = host.authorize(tuple).unwrap()
  assert_true(actual_allow is @authorization.Allow(_))
  assert_true(scoped.require_current() is Err(OriginalResourceScopePending))
  assert_true(scoped.authorize(tuple) is Err(OriginalResourceScopePending))
  assert_true(
    scoped.selected_configuration("host.json")
    is Err(OriginalResourceScopePending),
  )
  // Refusal of the invented route does not destroy the genuine legacy owner.
  original.require_current().unwrap()
  capture.read_operation = @host.client_journal_read_operation_idle()
  capture.clear_read_operation_facts()
  host.close().unwrap()
  assert_true(library.close_checked() is Err(Physical(_)))
}

///|
#cfg(target="native")
test "initial signing retains the first invalidation and rejects a different equal material identity" {
  let (host, _) = initial_reviewer_fixture("signing-read-retired-material")
  let original = host.restore_initial_signing_original().unwrap()
  let first = host.adopted_current_material().unwrap()
  let second = host.adopted_current_material().unwrap()
  assert_false(physical_equal(first, second))
  let library = local_journal_test_library()
  let capture = prepare_native_local_journal_capture(
    host.session,
    library,
    host.epoch.crypto,
    100.0,
    8,
    8388608L,
  )
  capture.opening = JournalAcquired(host)
  capture.read_operation = capture.read_operation.try_enter().unwrap()
  capture.read_material = Some(second)
  let scoped = { ..original, original_read: Some((capture, first)), }
  assert_true(scoped.require_current() is Err(OriginalResourceScopePending))
  capture.read_operation_issue = Some(SourceChanged)
  assert_true(scoped.require_current() is Err(SourceChanged))
  assert_true(scoped.selected_configuration("host.json") is Err(SourceChanged))
  assert_true(scoped.check_callback_current() is Err(SourceChanged))
  capture.read_operation = @host.client_journal_read_operation_idle()
  capture.clear_read_operation_facts()
  // Cleanup remains with the actual original even after currentness failed.
  host.close().unwrap()
  assert_true(library.close_checked() is Err(Physical(_)))
}

///|
test "initial signing packet DATA accepts the exact original byte bound" {
  let (database, release) = open_test_backend_journal(
    "initial-signing-packet-data",
  )
  let crypto = epoch_test_crypto()
  initialize_native_client_epoch_authority(database, crypto).unwrap()
  let exact = Bytes::make(2048, b'p')
  let packet = local_installation_packet_in_transaction(database, crypto, exact).unwrap()
  let (payload, tag) = local_installation_packet_data(packet).unwrap()
  assert_eq(payload, exact)
  assert_eq(tag.length(), 32)
  let oversized = local_installation_packet_in_transaction(
    database,
    crypto,
    Bytes::make(2049, b'p'),
  ).unwrap()
  assert_true(local_installation_packet_data(oversized) is Err(CustodyLost))
  database.close_checked().unwrap()
  crypto.close_checked().unwrap()
  release()
}

///|
#cfg(target="js")
test "initial signing separation stays bound to the original Read and rechecks the adopted key custody at the boundary" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let account = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[]}"
  let writer = root.create_writer("account.stage", 4096L).unwrap()
  writer.append(account).unwrap()
  writer.seal("account.json").unwrap() |> ignore
  let writer = root.create_writer("host.stage", 4096L).unwrap()
  writer.append(b"{\"version\":\"actql-host/0.1\"}").unwrap()
  writer.seal("host.json").unwrap() |> ignore
  root.close().unwrap()
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  let (capture, release) = open_fixed_account_test_journal(
    path,
    "account.json",
    crypto,
    root_opening,
    configuration_files=["host.json"],
    signing_policy=Some(@host.client_local_default_signing_bootstrap_policy()),
  )
  defer release()
  let settings = admit_native_local_operator_settings(
    native_local_operator_settings_cursor(
      None,
      source_authority_operator_fixture(),
    ),
  )
  let selection = capture
    .with_original_read(host => {
      host.session.operator_settings = Some(
        (settings, "environment.json", "evidence.json"),
      )
      let selected = capture
        .borrow_preflight_reviewer("operator", "cli", EffectTargetReviewer)
        .unwrap()
      host.journal
      .transaction(() => {
        // This is the transaction in which a waiting Checkpoint is committed.
        // Reopening the original here would re-enter the same Journal.
        guard (selected.original_current)() &&
          host.restore_initial_signing_original(capture=Some(capture))
          is Err(Journal(Physical(@sqlite.Busy))) else {
          return Err(AuthorizationDenied)
        }
        Ok(())
      })
      .unwrap()
      selected
    })
    .unwrap()
  assert_false((selection.original_current)())
  let original = capture
    .with_original_read(host => {
      host
      .restore_initial_signing_original(capture=Some(capture))
      .bind(original => original.enter_signing_separation())
      .bind(original => {
        original
        .require_current()
        .bind(_ => original.recheck_signing_separation())
        .map(_ => original)
      })
    })
    .unwrap()
    .unwrap()
  assert_true(original.require_current() is Err(OriginalResourceScopePending))
  let refused = capture
    .with_original_read(host => {
      // This exact retained custody never becomes current in another Read.
      let no_reuse = original.require_current()
        is Err(OriginalResourceScopePending)
      let scoped = host
        .restore_initial_signing_original(capture=Some(capture))
        .bind(current => current.enter_signing_separation())
      guard scoped is Ok(current) &&
        capture.borrow_preflight_reviewer(
          "operator",
          "cli",
          EffectTargetReviewer,
        )
        is Some(selected) else {
        return false
      }
      // A change to an admitted key's physical generation refuses even though
      // its content and public identity are unchanged.
      let root = host.session.root
      let replaced = local_adoption_read(root, "local-signing-key.pem", 119L).bind(pair => {
          root
          .reclaim_generation("local-signing-key.pem", pair.1)
          .bind(_ => root.create_writer("replacement.stage", 119L))
          .bind(writer => {
            writer
            .append(pair.0)
            .bind(_ => writer.seal("local-signing-key.pem"))
          })
          .map_err(issue => Filesystem(issue))
        },
      )
      no_reuse &&
      replaced is Ok(_) &&
      !(selected.original_current)() &&
      current.require_current() is Err(_) &&
      current.recheck_signing_separation() is Err(_)
    })
    .unwrap()
  assert_true(refused)
}

///|
test "initial signing public PEM rejects changed line endings and trailing bytes" {
  let reviewer = admit_native_local_effect_reviewer_selection(
    local_reviewer_selection_wire,
  ).unwrap()
  let pem = reviewer.public_key_pem
  assert_true(valid_initial_signing_public_pem(pem))
  for
    changed in [
      pem + "x",
      pem.replace_all(old="\n", new="\r\n"),
      pem[:pem.length() - 1].to_owned() + "x",
    ] {
    assert_false(valid_initial_signing_public_pem(changed))
  }
}
