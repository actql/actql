///|
#cfg(target="js")
fn execution_site_fixture(
  runtime_revision : String,
  target_triple : String,
  altered_signature : Bool,
  file_producer~ : Bool = false,
  receiver~ : Bool = false,
  gateway~ : Bool = false,
) -> (NativeLocalJournalOpen) -> (NativeLocalJournalCapture, () -> Unit) {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let host =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"TARGET"}}
  let host = if file_producer {
    let producer =
      #|{"site":{"site_binding":"producer.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"TARGET"},"coordinator_authority":"main-coordinator","operation_capability_cid":"OPERATION","evidence_issuer_capability_cid":"ISSUER","budget_cid":"BUDGET","source_grant_cid":"SOURCE","destination_grant_cid":"DESTINATION","route_capability_cid":"ROUTE"}
    let producer = producer
      .replace_all(old="OPERATION", new=execution_site_test_cid("1"))
      .replace_all(old="ISSUER", new=execution_site_test_cid("2"))
      .replace_all(old="BUDGET", new=execution_site_test_cid("3"))
      .replace_all(old="SOURCE", new=execution_site_test_cid("4"))
      .replace_all(old="DESTINATION", new=execution_site_test_cid("5"))
      .replace_all(old="ROUTE", new=execution_site_test_cid("6"))
    host.strip_suffix("}}").unwrap().to_owned() +
    ",\"file_producer\":" +
    producer +
    "}}"
  } else {
    host
  }
  let host = if receiver {
    let registration =
      #|,"receiver_registration":{"operation_capability_cid":"OPERATION","issuer_capability_cid":"ISSUER"}}}
    host.strip_suffix("}}").unwrap().to_owned() +
    registration
    .replace_all(old="OPERATION", new=execution_site_test_cid("7"))
    .replace_all(old="ISSUER", new=execution_site_test_cid("8"))
  } else {
    host
  }
  let gateway_files = [
    ("config.json", "{}"),
    ("environment.json", "{}"),
    ("source.json", "{}"),
    ("gateway-tls.json", execution_site_gateway_credential_fixture),
  ]
  let host = if gateway {
    let original =
      #|,"gateway":"gateway-tls.json"}}
    host.strip_suffix("}}").unwrap().to_owned() + original
  } else {
    host
  }
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[]}
  let trust =
    #|{"version":"actql-native-runtime-bundle-trust/0.1","authorities":[{"issuer_authority":"bundle-authority-a","key_id":"key-a","public_key_name":"bundle.pub","admit_new_bundles":true}]}
  let binding =
    #|{"protocol_version":"actql-remote-site/0.1","runtime_revision":"REVISION","site_generation":7,"site_key":"site-a","version":"actql-remote-site-binding/0.1"}
  let manifest =
    #|{"bundle_name":"native-runtime","components":[{"bytes":"12","cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","role":"runtime_executable"}],"connector_registration":"local","connector_revision":"local/1","issuer_authority":"bundle-authority-a","revision":"native/1","strategy_revision":"strategy/1","target_triple":"aarch64-apple-darwin","version":"actql-remote-runtime-bundle/0.1"}
  // Same independently signed vector as Native RuntimeBundle admission.
  let signature = "mbxtoDzdPMPGrO2vJ-BqAHLgZ8mShCscH6TY2yGTWX5vQCUW2eFcxGC9kGVLAwrmL8Dq1H-39S30NH9hokXaDg"
  let public_key = "-----BEGIN PUBLIC KEY-----\n" +
    "MCowBQYDK2VwAyEA0EqyMnQrtKs6E2i9RhXk5tAiSrcaAWuvhSCjMsl3hzc=\n" +
    "-----END PUBLIC KEY-----\n"
  for
    (name, body) in [
      ("account.json", account),
      ("host.json", host.replace_all(old="TARGET", new=target_triple)),
      ("site.json", binding.replace_all(old="REVISION", new=runtime_revision)),
      (
        "producer.json",
        binding
        .replace_all(old="REVISION", new=runtime_revision)
        .replace_all(old="site-a", new="file-producer")
        .replace_all(old="generation\":7", new="generation\":2"),
      ),
      ("runtime.json", manifest),
      (
        "runtime.sig",
        if altered_signature {
          "A" + signature[1:].to_owned()
        } else {
          signature
        },
      ),
      ("trust.json", trust),
      ("bundle.pub", public_key),
    ] {
    let writer = root.create_writer(name + ".stage", 4096L).unwrap()
    writer.append(@utf8.encode(body)).unwrap()
    writer.seal(name).unwrap() |> ignore
  }
  if gateway {
    for (name, body) in gateway_files {
      let writer = root.create_writer(name + ".stage", 4096L).unwrap()
      writer.append(@utf8.encode(body)).unwrap()
      writer.seal(name).unwrap() |> ignore
    }
  }
  root.close().unwrap()
  journal_open => {
    let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
    let configuration_files = [
      "host.json", "site.json", "runtime.json", "runtime.sig", "trust.json", "bundle.pub",
      "producer.json",
    ]
    if gateway {
      for (name, _) in gateway_files {
        configuration_files.push(name)
      }
    }
    open_fixed_account_test_journal(
      path,
      "account.json",
      crypto,
      root_opening,
      configuration_files~,
      journal_open~,
    )
  }
}

///|
#cfg(target="js")
let execution_site_runtime_bundle_cid : String = "sha256:0d2749ebe4893ee0b8611759d5e102c8f060e0a5e144c51855cabc8e72c95104"

///|
#cfg(target="js")
test "adopted Site Journal binding uses the exact signed RuntimeBundle in one Read" {
  let open = execution_site_fixture(
    execution_site_runtime_bundle_cid, "aarch64-apple-darwin", false,
  )
  let read = (journal_open : NativeLocalJournalOpen) => {
    let (journal, close) = open(journal_open)
    defer close()
    assert_true(
      journal.execution_site_in_original_read()
      is Err(OriginalResourceScopePending),
    )
    journal
    .with_original_read(_ => journal.execution_site_in_original_read())
    .unwrap()
    .unwrap()
    .unwrap()
  }
  let local_site = read(@local_journal.open_host_journal)
  let https = read(@local_journal.open_configured_https_host_journal)
  assert_eq(local_site.binding.site_key, "site-a")
  assert_eq(local_site.binding.site_generation, 7)
  assert_eq(
    local_site.binding.runtime_revision,
    execution_site_runtime_bundle_cid,
  )
  assert_eq(
    @bundle.bundle_manifest_identity(local_site.manifest),
    execution_site_runtime_bundle_cid,
  )
  assert_true(
    https.matches_placement("site-a", 7, execution_site_runtime_bundle_cid),
  )
  assert_false(
    https.matches_placement("site-b", 7, execution_site_runtime_bundle_cid),
  )
  assert_false(
    https.matches_placement("site-a", 6, execution_site_runtime_bundle_cid),
  )
  assert_false(https.matches_placement("site-a", 7, "sha256:" + "b".repeat(64)))
  assert_eq(
    @bundle.bundle_manifest_identity(https.manifest),
    @bundle.bundle_manifest_identity(local_site.manifest),
  )
}

///|
#cfg(target="js")
test "adopted Site refuses a foreign runtime revision, wrong target, or altered signature" {
  for
    (cid, target, altered) in [
      ("sha256:" + "b".repeat(64), "aarch64-apple-darwin", false),
      (execution_site_runtime_bundle_cid, "x86_64-unknown-linux-gnu", false),
      (execution_site_runtime_bundle_cid, "aarch64-apple-darwin", true),
    ] {
    let open = execution_site_fixture(cid, target, altered)
    let (journal, close) = open(@local_journal.open_host_journal)
    defer close()
    assert_true(
      journal
      .with_original_read(_ => journal.execution_site_in_original_read())
      .unwrap()
      is Err(InvalidInput),
    )
  }
}

///|
#cfg(target="js")
test "Local and HTTPS borrow File Site operations only for their adopted producer" {
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    for (producer, receiver) in [(false, false), (true, false), (true, true)] {
      let open = execution_site_fixture(
        execution_site_runtime_bundle_cid,
        "aarch64-apple-darwin",
        false,
        file_producer=producer,
        receiver~,
      )
      let (journal, close) = open(journal_open)
      defer close()
      let borrowed : Array[(String, Int32, Bool, Bool, Bool)] = []
      let unavailable = fn(
        site : NativeLocalExecutionSite,
        coordinator : @remote_site.CoordinatorDispatchJournal,
      ) -> NativeLocalFileSitePorts[Unit]? {
        let cid = execution_site_test_cid
        let admitted = @remote_site.prepare_coordinator_dispatch_intent(
            coordinator,
            execution_site_test_dispatch("main-coordinator", cid("1"), cid("2")),
          )
          is Ok(_)
        let foreign = @remote_site.prepare_coordinator_dispatch_intent(
            coordinator,
            execution_site_test_dispatch(
              "other-coordinator",
              cid("1"),
              cid("2"),
            ),
          )
          is Err(@remote_site.ForeignCoordinator)
        borrowed.push(
          (
            site.binding.site_key,
            site.binding.site_generation,
            site.file_producer is Some(_),
            admitted,
            foreign,
          ),
        )
        None
      }
      assert_true(
        journal.borrow_file_site_placement_in_original_read(unavailable)
        is Err(OriginalResourceScopePending),
      )
      assert_true(borrowed.is_empty())
      let result = journal
        .with_original_read(_ => {
          journal.borrow_file_site_placement_in_original_read(unavailable)
        })
        .unwrap()
      if producer && receiver {
        assert_true(result is Err(CustodyLost))
        assert_eq(borrowed, [("site-a", 7, true, true, true)])
      } else {
        assert_true(result is Ok(None))
        assert_true(borrowed.is_empty())
      }
    }
  }
}

///|
#cfg(target="js")
test "receiver registration pins execution and evidence roles to the adopted Site and bundle" {
  let cid = execution_site_test_cid
  let candidate : @host.ClientValuesSiteSelection = {
    site_key: "site-a",
    site_generation: 7,
    runtime_bundle_cid: execution_site_runtime_bundle_cid,
    connector_registration: "local",
    connector_revision: "local/1",
    strategy_revision: "strategy/1",
    obligations_cid: cid("a"),
    budget_cid: cid("b"),
    evidence_issuer_capability_cid: cid("8"),
    grant_cid: cid("7"),
  }
  for receiver in [false, true] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver~,
      gateway=true,
    )
    let (journal, close) = open(
      @local_journal.open_configured_https_host_journal,
    )
    defer close()
    let site = journal
      .with_original_read(_ => journal.execution_site_in_original_read())
      .unwrap()
      .unwrap()
      .unwrap()
    assert_eq(site.admits_receiver_registration(candidate), receiver)
    for
      refusal in [
        { ..candidate, site_key: "file-producer", site_generation: 2, },
        { ..candidate, site_generation: 6, },
        { ..candidate, runtime_bundle_cid: cid("a"), },
        { ..candidate, connector_registration: "duckdb", },
        { ..candidate, connector_revision: "local/2", },
        { ..candidate, strategy_revision: "strategy/2", },
        { ..candidate, grant_cid: cid("1"), },
        { ..candidate, grant_cid: cid("5"), },
        { ..candidate, evidence_issuer_capability_cid: cid("2"), },
      ] {
      assert_false(site.admits_receiver_registration(refusal))
    }
  }
}

///|
#cfg(target="js")
fn execution_site_test_cid(character : String) -> String {
  "sha256:" + character.repeat(64)
}

///|
#cfg(target="js")
fn execution_site_test_dispatch(
  authority : String,
  grant : String,
  issuer : String,
) -> @remote_site.DispatchRequest {
  let cid = execution_site_test_cid
  @remote_site.prepare_dispatch_request(
    authority,
    cid("a"),
    "source-slot-0",
    1,
    "source-attempt",
    "file-producer",
    2,
    execution_site_runtime_bundle_cid,
    "local",
    "local/1",
    "strategy/1",
    cid("b"),
    cid("c"),
    cid("3"),
    issuer,
    grant,
  ).unwrap()
}

///|
#cfg(target="js")
test "the administrator File producer lends only its original issuer and route to the selected Site" {
  let cid = execution_site_test_cid
  let open = execution_site_fixture(
    execution_site_runtime_bundle_cid,
    "aarch64-apple-darwin",
    false,
    file_producer=true,
  )
  let (journal, close) = open(@local_journal.open_host_journal)
  defer close()
  let placement = journal
    .with_original_read(_ => journal.execution_site_in_original_read())
    .unwrap()
    .unwrap()
    .unwrap()
  let producer = placement.file_producer.unwrap()
  let dispatch = (grant, issuer) => {
    execution_site_test_dispatch("main-coordinator", grant, issuer)
  }
  let original = dispatch(cid("1"), cid("2"))
  assert_true(producer.admits_dispatch(original))
  assert_false(producer.admits_dispatch(dispatch(cid("4"), cid("2"))))
  assert_false(producer.admits_dispatch(dispatch(cid("1"), cid("5"))))
  let physical = @manifest.admit(
    "actql-managed-physical-manifest/0.1",
    cid("a"),
    cid("b"),
    cid("c"),
    1,
    [cid("d")],
    [8L],
    [1],
    4,
    4096,
    8L,
  ).unwrap()
  let transfer = (source_grant, destination_grant, generation) => {
    @transfer.prepare_request(
      "main-coordinator",
      "file-transfer",
      @transfer.DirectStream,
      "file-producer",
      2,
      "site-a",
      generation,
      "material-a",
      physical,
      8L,
      4102444800000L,
      source_grant,
      destination_grant,
      cid("6"),
    ).unwrap()
  }
  assert_true(
    producer.admits_transfer(original, transfer(cid("4"), cid("5"), 7)),
  )
  assert_false(
    producer.admits_transfer(original, transfer(cid("1"), cid("5"), 7)),
  )
  assert_false(
    producer.admits_transfer(original, transfer(cid("5"), cid("4"), 7)),
  )
  assert_false(
    producer.admits_transfer(original, transfer(cid("4"), cid("5"), 6)),
  )
}

///|
#cfg(target="js")
let execution_site_gateway_credential_fixture : String =
  #|{"key":"fixture gateway key","cert":"fixture gateway cert","ca":"fixture CA 根","peers":[{"certificate":"destination certificate","site_binding":"site.json"},{"certificate":"producer certificate","site_binding":"producer.json"}]}

///|
#cfg(target="js")
test "Local and HTTPS lend both peers from one adopted gateway credential file" {
  let fingerprint = (certificate : String) => Some(certificate)
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      gateway=true,
    )
    let (journal, close) = open(journal_open)
    defer close()
    assert_true(
      journal.site_gateway_in_original_read(fingerprint)
      is Err(OriginalResourceScopePending),
    )
    let (gateway, original) = journal
      .with_original_read(host => {
        let gateway = journal.site_gateway_in_original_read(fingerprint)
        let original = journal.with_original_journal_queries((_, queries) => {
          queries
          .physical_read_row(
            @host.ReadKey({
              namespace_name: "client_local_settings",
              key: "manifest",
            }),
          )
          .map_err(issue => Physical(issue))
        })
        let host_wire = host.session.selected_configuration("host.json")
        (gateway, (original, host_wire))
      })
      .unwrap()
    let gateway = gateway.unwrap().unwrap()
    let (manifest, host_wire) = original
    let manifest = @utf8.decode(manifest.unwrap().unwrap().body)
    guard @json.parse(manifest) is Object(fields) &&
      fields.get("files") is Some(Array(files)) else {
      fail("expected the retained installation manifest")
    }
    assert_eq(files.length(), 11)
    let credentials = files.filter(file => {
      file is Object(row) &&
      row.get("name") == Some(Json::string("gateway-tls.json"))
    })
    guard credentials is [Object(credential)] else {
      fail("expected one retained TLS credential original")
    }
    // Independent SHA-256 and UTF-8 length of the original fixture bytes.
    assert_eq(credential.get("size"), Some(Json::string("230")))
    assert_eq(
      credential.get("content_cid"),
      Some(
        Json::string(
          "sha256:6f7afb85ffab62b70ffa68265a5f29accaaae4c027a09a3e778070d2b17f4191",
        ),
      ),
    )
    assert_false(manifest.contains("fixture gateway key"))
    assert_false(
      @utf8.decode(host_wire.unwrap()).contains("fixture gateway key"),
    )
    assert_eq(gateway.key, "fixture gateway key")
    assert_eq(gateway.cert, "fixture gateway cert")
    assert_eq(gateway.ca, "fixture CA 根")
    assert_eq(gateway.peers.length(), 2)
    assert_eq(gateway.peers[0].fingerprint, "destination certificate")
    assert_eq(gateway.peers[0].binding.site_key, "site-a")
    assert_eq(gateway.peers[0].binding.site_generation, 7)
    assert_eq(
      gateway.peers[0].binding.runtime_revision,
      execution_site_runtime_bundle_cid,
    )
    assert_eq(gateway.peers[1].fingerprint, "producer certificate")
    assert_eq(gateway.peers[1].binding.site_key, "file-producer")
    assert_eq(gateway.peers[1].binding.site_generation, 2)
    assert_true(
      journal
      .with_original_read(_ => {
        journal.site_gateway_in_original_read(_ => Some("same fingerprint"))
      })
      .unwrap()
      is Err(InvalidInput),
    )
    let root = journal.original_host().unwrap().session.source_root
    journal
    .with_original_read(_ => {
      let name = "gateway-tls.json"
      let original = root.inspect_file_generation(name).unwrap().unwrap()
      root.reclaim_file_generation(name, original).unwrap()
      let writer = root.create_writer(name + ".stage", 4096L).unwrap()
      writer
      .append(
        @utf8.encode(
          execution_site_gateway_credential_fixture.replace_all(
            old="destination certificate",
            new="replacement certificate",
          ),
        ),
      )
      .unwrap()
      writer.seal(name).unwrap() |> ignore
    })
    .unwrap()
    assert_true(
      journal.with_original_read(_ => {
        journal.site_gateway_in_original_read(fingerprint)
      })
      is Err(SourceChanged),
    )
  }
}
