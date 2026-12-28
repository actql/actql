///|
#cfg(target="js")
fn execution_site_fixture(
  runtime_revision : String,
  target_triple : String,
  altered_signature : Bool,
  file_producer~ : Bool = false,
  pin_coordinator~ : Bool = true,
  receiver~ : Bool = false,
  receiver_budget~ : Bool = false,
  producer_budget_cid~ : String = execution_site_producer_budget_cid,
  producer_store_root? : String,
  gateway~ : Bool = false,
  gateway_wire~ : String? = None,
  runtime_material~ : (String, String, String)? = None,
) -> (NativeLocalJournalOpen) -> (NativeLocalJournalCapture, () -> Unit) {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let host =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"TARGET"}}
  let host = if file_producer {
    let producer =
      #|{"site":{"site_binding":"producer.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"TARGET"},"coordinator_authority":"main-coordinator","operation_capability_cid":"OPERATION","evidence_issuer_capability_cid":"ISSUER","budget":{"execution_bytes":"65536","retained_bytes":"8192","budget_cid":"BUDGET"},"source_grant_cid":"SOURCE","destination_grant_cid":"DESTINATION","route_capability_cid":"ROUTE"}
    let producer = producer
      .replace_all(old="OPERATION", new=execution_site_test_cid("1"))
      .replace_all(old="ISSUER", new=execution_site_test_cid("2"))
      .replace_all(old="BUDGET", new=producer_budget_cid)
      .replace_all(old="SOURCE", new=execution_site_test_cid("4"))
      .replace_all(old="DESTINATION", new=execution_site_test_cid("5"))
      .replace_all(old="ROUTE", new=execution_site_test_cid("6"))
    let producer = if pin_coordinator {
      producer
    } else {
      producer.replace_all(
        old="\"coordinator_authority\":\"main-coordinator\",",
        new="",
      )
    }
    let producer = match producer_store_root {
      Some(path) =>
        producer.strip_suffix("}").unwrap().to_owned() +
        (
          #|,"runtime_store":{"root":"ROOT","max_bytes":"65536","max_record_bytes":"65536","max_operations":2,"max_transfers":2}}
        ).replace_all(old="ROOT", new=path)
      None => producer
    }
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
    let registration = registration
      .replace_all(old="OPERATION", new=execution_site_test_cid("7"))
      .replace_all(old="ISSUER", new=execution_site_test_cid("8"))
    let registration = if receiver_budget {
      let budget =
        #|,"budget":{"execution_bytes":"4096","retained_bytes":"1024","budget_cid":"sha256:12bd5162b3757fdb56dc92bc978508c53e844097685aa059da84d77b6cb2b578"}}}}
      registration.strip_suffix("}}}").unwrap().to_owned() + budget
    } else {
      registration
    }
    host.strip_suffix("}}").unwrap().to_owned() + registration
  } else {
    host
  }
  let gateway_files = [
    ("config.json", "{}"),
    ("environment.json", "{}"),
    ("source.json", "{}"),
    (
      "gateway-tls.json",
      gateway_wire.unwrap_or(execution_site_gateway_credential_fixture),
    ),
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
  let (manifest, signature, public_key) = runtime_material.unwrap_or(
    (manifest, signature, public_key),
  )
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
test "a new File Run refuses selected separate-Site placement before gateway installation" {
  for placed in [false, true] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=placed,
      producer_store_root?=if placed {
        Some("/var/actql/test-bundles")
      } else {
        None
      },
      receiver=placed,
      receiver_budget=placed,
      gateway=placed,
    )
    let (journal, close) = open(@local_journal.open_host_journal)
    defer close()
    let result = journal
      .with_original_read(_ => {
        journal.require_file_site_placement_in_original_read()
      })
      .unwrap()
    if placed {
      assert_true(result is Err(GatewayUnavailable))
    } else {
      assert_true(result is Ok(_))
    }
  }
}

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
  assert_eq(https.binding.site_key, local_site.binding.site_key)
  assert_eq(https.binding.site_generation, local_site.binding.site_generation)
  assert_eq(https.binding.runtime_revision, local_site.binding.runtime_revision)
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
test "Local and HTTPS return one original File Site and its gateway after the adoption Read" {
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    for
      (producer, receiver, gateway, pin) in [
        (false, false, false, true),
        (true, false, true, true),
        (true, true, false, true),
        (true, true, true, true),
        (true, true, true, false),
      ] {
      let open = execution_site_fixture(
        execution_site_runtime_bundle_cid,
        "aarch64-apple-darwin",
        false,
        file_producer=producer,
        receiver~,
        gateway~,
        pin_coordinator=pin,
      )
      let (journal, close) = open(journal_open)
      defer close()
      let certificates = []
      let startup = journal
        .prepare_file_site_installation(certificate => {
          certificates.push(certificate)
          Some(certificate)
        })
        .unwrap()
      assert_true(journal.file_site_placement is None)
      assert_true(
        journal.execution_site_in_original_read()
        is Err(OriginalResourceScopePending),
      )
      if producer && receiver && gateway {
        let original = startup.unwrap()
        let cid = execution_site_test_cid
        assert_eq(original.site.binding.site_key, "site-a")
        assert_eq(original.site.binding.site_generation, 7)
        assert_eq(
          original.gateway.peers[0].binding.site_key,
          original.site.binding.site_key,
        )
        assert_eq(original.gateway.peers[1].binding.site_key, "file-producer")
        assert_eq(certificates, [
          "destination certificate", "producer certificate",
        ])
        let authority = if pin {
          "main-coordinator"
        } else {
          let (principal, connection) = @host.client_local_product_default_control()
          journal
          .with_original_read(_ => {
            journal.authority_scope_cid_in_original_read(principal, connection)
          })
          .unwrap()
          .unwrap()
        }
        assert_true(
          @remote_site.prepare_coordinator_dispatch_intent(
            original.coordinator,
            execution_site_test_dispatch(authority, cid("1"), cid("2")),
          )
          is Ok(_),
        )
        assert_true(
          @remote_site.prepare_coordinator_dispatch_intent(
            original.coordinator,
            execution_site_test_dispatch(
              "other-coordinator",
              cid("1"),
              cid("2"),
            ),
          )
          is Err(@remote_site.ForeignCoordinator),
        )
      } else {
        assert_true(startup is None)
        assert_true(certificates.is_empty())
      }
    }
  }
}

///|
#cfg(target="js")
test "receiver registration pins execution and evidence roles to the adopted Site and bundle" {
  let cid = execution_site_test_cid
  for
    (receiver, receiver_budget) in [(false, false), (true, false), (true, true)] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver~,
      receiver_budget~,
      gateway=true,
    )
    let (journal, close) = open(
      @local_journal.open_configured_https_host_journal,
    )
    defer close()
    let installation = journal
      .prepare_file_site_installation(certificate => Some(certificate))
      .unwrap()
    if !receiver {
      assert_true(installation is None)
      continue
    }
    let original = installation.unwrap()
    let registration = original.receiver
    assert_eq(registration is Some(_), receiver_budget)
    if registration is Some(adopted) {
      let site = adopted.site
      assert_eq(site.destination.site_key, "site-a")
      assert_eq(site.destination.site_generation, 7)
      assert_eq(
        site.destination.runtime_bundle_cid,
        execution_site_runtime_bundle_cid,
      )
      assert_eq(site.connector_registration, "local")
      assert_eq(site.connector_revision, "local/1")
      assert_eq(site.strategy_revision, "strategy/1")
      assert_eq(site.grant_cid, cid("7"))
      assert_eq(site.evidence_issuer_capability_cid, cid("8"))
      assert_eq(
        @remote_site.remote_dispatch_budget_capacity(adopted.budget),
        (1024L, 4096L),
      )
      assert_eq(
        @remote_site.remote_managed_runtime_registration_scope(
          adopted.capability,
          adopted.issuer,
        ).unwrap(),
        [
          "site-a",
          "7",
          execution_site_runtime_bundle_cid,
          "local",
          "local/1",
          "strategy/1",
          cid("7"),
          cid("8"),
        ],
      )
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
let execution_site_producer_budget_cid = "sha256:50cefcf01483708e11b61e24a97c6e39411c06b2662898d433243047df6199d0"

///|
#cfg(target="js")
fn execution_site_test_dispatch(
  authority : String,
  grant : String,
  issuer : String,
  runtime_revision~ : String = execution_site_runtime_bundle_cid,
  input_cid~ : String? = None,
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
    runtime_revision,
    "local",
    "local/1",
    "strategy/1",
    input_cid.unwrap_or(cid("b")),
    cid("c"),
    execution_site_producer_budget_cid,
    issuer,
    grant,
  ).unwrap()
}

///|
#cfg(target="js")
fn execution_site_test_transfer(
  source_grant : String,
  destination_grant : String,
  generation : Int32,
) -> @transfer.RemoteTransferRequest {
  let cid = execution_site_test_cid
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
  let registration = producer.dispatch_registration()
  assert_eq(registration.destination.site_key, "file-producer")
  assert_eq(registration.destination.site_generation, 2)
  assert_eq(
    registration.destination.runtime_bundle_cid,
    execution_site_runtime_bundle_cid,
  )
  assert_eq(registration.connector_registration, "local")
  assert_eq(registration.connector_revision, "local/1")
  assert_eq(registration.strategy_revision, "strategy/1")
  assert_eq(registration.budget_cid, execution_site_producer_budget_cid)
  assert_eq(
    @remote_site.remote_dispatch_budget_capacity(producer.budget),
    (8192L, 65536L),
  )
  assert_eq(registration.grant_cid, cid("1"))
  assert_eq(registration.evidence_issuer_capability_cid, cid("2"))
  let dispatch = (grant, issuer) => {
    execution_site_test_dispatch("main-coordinator", grant, issuer)
  }
  let original = dispatch(cid("1"), cid("2"))
  assert_true(producer.admits_dispatch(original))
  assert_false(producer.admits_dispatch(dispatch(cid("4"), cid("2"))))
  assert_false(producer.admits_dispatch(dispatch(cid("1"), cid("5"))))
  let transfer = execution_site_test_transfer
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
test "the adopted File producer binds the exact byte budget before gateway opening" {
  let open = execution_site_fixture(
    execution_site_runtime_bundle_cid,
    "aarch64-apple-darwin",
    false,
    file_producer=true,
    receiver=true,
    gateway=true,
    producer_budget_cid=execution_site_test_cid("3"),
  )
  let (journal, close) = open(@local_journal.open_configured_https_host_journal)
  defer close()
  let calls = Ref(0)
  assert_true(
    journal.prepare_file_site_installation(cert => {
      calls.val += 1
      Some(cert)
    })
    is Err(InvalidInput),
  )
  assert_eq(calls.val, 0)
}

///|
#cfg(target="js")
let execution_site_gateway_credential_fixture : String =
  #|{"key":"fixture gateway key","cert":"fixture gateway cert","ca":"fixture CA 根","peers":[{"certificate":"destination certificate","site_binding":"site.json"},{"certificate":"producer certificate","site_binding":"producer.json"}],"listener":{"host":"127.0.0.1","port":51443},"output_transfer":{"destination_site_key":"output-host","destination_site_generation":3,"source_grant_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","destination_grant_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","route_capability_cid":"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","route":"direct","origin":"https://127.0.0.1:51444","receiver_limits":{"max_bytes":"32768","max_objects":"4","max_chunks":12,"max_manifest_bytes":8192,"max_binding_bytes":4096},"direct_receiver":{"max_bytes":"262144","max_objects":"32","max_read_bytes":4096}}}

///|
#cfg(target="js")
test "the adopted File producer borrows Site state in the fixed Host Journal" {
  let cid = execution_site_test_cid
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      gateway=true,
    )
    let (host, close) = open(journal_open)
    defer close()
    let adopted = host
      .prepare_file_site_installation(cert => Some(cert))
      .unwrap()
      .unwrap()
    let make_site = (key, generation) => {
      let site = @site.create_site(
        key, generation, execution_site_runtime_bundle_cid, 2, 2, 65536L, 65536L,
      ).unwrap()
      let control = @remote_site.create_site_dispatch_journal(
        site, "actql-remote-site/0.1",
      ).unwrap()
      (site, control)
    }
    let (_, receiver_control) = make_site("site-a", 7)
    assert_true(
      adopted.borrow_producer_site_journal(receiver_control, 65536L)
      is Err(@journal.StaleSiteBinding),
    )
    let (_, former_control) = make_site("file-producer", 1)
    assert_true(
      adopted.borrow_producer_site_journal(former_control, 65536L)
      is Err(@journal.StaleSiteBinding),
    )
    let (site, control) = make_site("file-producer", 2)
    let database = adopted.host.database
    database.begin_journal_write().unwrap()
    assert_true(
      adopted.borrow_producer_site_journal(control, 65536L)
      is Err(@journal.Physical(@sqlite.Busy)),
    )
    assert_true(
      database.transaction_state() is Ok(@sqlite.ActiveSqliteTransaction),
    )
    database.rollback_journal_write().unwrap()
    let journal = adopted.borrow_producer_site_journal(control, 65536L).unwrap()
    let request = execution_site_test_dispatch(
      "main-coordinator",
      cid("1"),
      cid("2"),
    )
    database.begin_journal_write().unwrap()
    assert_true(journal.accept(request) is Err(@journal.Physical(@sqlite.Busy)))
    assert_true(
      database.transaction_state() is Ok(@sqlite.ActiveSqliteTransaction),
    )
    database.rollback_journal_write().unwrap()
    let (kind, record) = journal.accept(request).unwrap()
    assert_true(kind is @remote_site.NewDispatch)
    let capability = @remote_site.register_remote_execution_capability(
      site,
      execution_site_runtime_bundle_cid,
      "local",
      "local/1",
      "strategy/1",
      cid("1"),
    ).unwrap()
    let issuer = @remote_site.register_remote_evidence_issuer(
      site,
      execution_site_runtime_bundle_cid,
      "local",
      "local/1",
      "strategy/1",
      @remote_site.remote_managed_output_evidence_kind(),
      cid("2"),
    ).unwrap()
    let start = @remote_site.prepare_begin_managed_provisioning(
      record, capability, issuer,
    ).unwrap()
    assert_eq(
      journal.claim_start(start, "original-file-owner").unwrap(),
      @journal.Won,
    )
    assert_true(journal.close())
    assert_true(journal.require(request) is Err(@journal.Closed))
    let (_, reopened_control) = make_site("file-producer", 2)
    let reopened = adopted
      .borrow_producer_site_journal(reopened_control, 65536L)
      .unwrap()
    assert_eq(
      reopened.start_claimant(request).unwrap(),
      Some("original-file-owner"),
    )
    let observed = @journal.recovered_site_dispatch_record(
      reopened.observation(request).unwrap(),
    )
    assert_eq(@remote_site.dispatch_record_revision(observed), 1)
    assert_true(reopened.close())
    assert_true(database.read("site_metadata", "binding") is Ok(_))
  }
}

///|
#cfg(target="js")
test "the adopted output Transfer uses the original fixed Journal without joining a foreign write" {
  let gateway = execution_site_gateway_credential_fixture.replace_all(
    old="\"output_transfer\":",
    new=execution_site_priced_forward_fixture + "\"output_transfer\":",
  )
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      gateway=true,
      gateway_wire=Some(gateway),
    )
    let (journal, close) = open(journal_open)
    defer close()
    let installation = journal
      .prepare_file_site_installation(certificate => Some(certificate))
      .unwrap()
      .unwrap()
    let input_limits = installation.gateway.input_transfer.unwrap().credentials.receiver_limits.unwrap()
    let output_limits = installation.gateway.output_transfer.unwrap().receiver_limits.unwrap()
    let transfer = installation
      .borrow_transfer_journal(input_limits, output_limits)
      .unwrap()
    let request = execution_site_test_transfer(
      execution_site_test_cid("4"),
      execution_site_test_cid("5"),
      7,
    )
    let database = installation.host.database
    database.begin_journal_write().unwrap()
    assert_true(
      transfer.accept(request) is Err(@transfer_journal.Physical(@sqlite.Busy)),
    )
    assert_true(
      database.transaction_state() is Ok(@sqlite.ActiveSqliteTransaction),
    )
    database.rollback_journal_write().unwrap()
    assert_true(
      transfer.accept(request) is Ok((@transfer_journal.NewTransfer, _)),
    )
    assert_true(transfer.close())

    let independently_borrowed = installation
      .borrow_transfer_journal(input_limits, output_limits)
      .unwrap()
    let record = independently_borrowed.require(request).unwrap()
    let start = @transfer.prepare_start(record).unwrap()
    independently_borrowed.commit_transition(start).unwrap()
    let settle = @transfer.prepare_source_settled(record, true, false).unwrap()
    independently_borrowed.commit_transition(settle).unwrap()
    let commit = @transfer.prepare_destination_commit(record).unwrap()
    independently_borrowed.commit_transition(commit).unwrap()
    let reply = @transfer.remote_transfer_reply_json(record).unwrap()
    let write = database.enter_store_operation(None).unwrap()
    database.begin_journal_write().unwrap()
    assert_true(
      independently_borrowed.confirm_destination_reply_in_original_read(
        write.read_access(),
        request,
        reply,
      )
      is Err(@transfer_journal.Physical(@sqlite.NotFound)),
    )
    database.rollback_journal_write().unwrap()

    let receipt = @transfer.prepare_destination_receipt(request, "material-a").unwrap()
    ignore(
      independently_borrowed
      .commit_destination_receipt(receipt, request)
      .unwrap(),
    )
    database.begin_journal_write().unwrap()
    assert_true(
      independently_borrowed.confirm_destination_reply_in_original_read(
        write.read_access(),
        request,
        reply + " ",
      )
      is Err(@transfer_journal.RecoveryRequired),
    )
    independently_borrowed
    .confirm_destination_reply_in_original_read(
      write.read_access(),
      request,
      reply,
    )
    .unwrap()
    database.rollback_journal_write().unwrap()
    assert_true(independently_borrowed.close())
  }
}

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
      receiver=true,
      gateway=true,
    )
    let (journal, close) = open(journal_open)
    defer close()
    let gateway = journal
      .prepare_file_site_installation(fingerprint)
      .unwrap()
      .unwrap().gateway
    let original = journal
      .with_original_read(host => {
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
        (original, host_wire)
      })
      .unwrap()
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
    assert_eq(credential.get("size"), Some(Json::string("911")))
    assert_eq(
      credential.get("content_cid"),
      Some(
        Json::string(
          "sha256:431926229417456042930851886aa4918d9758261b8a17e060fcc2fb6d1ee40c",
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
    let listener = gateway.listener.unwrap()
    assert_eq(listener.host, "127.0.0.1")
    assert_eq(listener.port, 51443)
    let credited = gateway.output_transfer.unwrap()
    assert_eq(credited.destination_site_key, "output-host")
    assert_eq(credited.destination_site_generation, 3)
    assert_eq(credited.source_grant_cid, execution_site_test_cid("a"))
    assert_eq(credited.destination_grant_cid, execution_site_test_cid("b"))
    assert_eq(credited.route_capability_cid, execution_site_test_cid("c"))
    guard credited.route is @host.DirectOutput(limits) else {
      fail("expected the adopted Direct destination")
    }
    assert_eq(limits.max_bytes, 262144L)
    assert_eq(limits.max_objects, 32L)
    assert_eq(limits.max_read_bytes, 4096)
    let output : @remote_site.RemoteOutputIntentProjection = {
      store_authority_cid: execution_site_test_cid("d"),
      publication_attempt_cid: execution_site_test_cid("e"),
      result_definition_cid: execution_site_test_cid("d"),
      ordering_evidence_cid: execution_site_test_cid("e"),
      coordinator_authority: "main-coordinator",
      transfer_attempt: "return",
      transfer_route: @transfer.DirectStream,
      destination_site_key: "output-host",
      destination_site_generation: 3,
      transfer_max_bytes: 1L,
      transfer_expires_unix_ms: 1L,
      source_grant_cid: execution_site_test_cid("a"),
      destination_grant_cid: execution_site_test_cid("b"),
      route_capability_cid: execution_site_test_cid("c"),
      transfer_origin: "https://127.0.0.1:51444",
    }
    assert_true(
      credited.admits_output_intent({ ..output, transfer_max_bytes: 262144L, }),
    )
    assert_false(
      credited.admits_output_intent({ ..output, transfer_max_bytes: 262145L, }),
    )
    assert_false(
      credited.admits_output_intent({
        ..output,
        destination_site_generation: 2,
      }),
    )
    assert_false(
      credited.admits_output_intent({
        ..output,
        source_grant_cid: execution_site_test_cid("4"),
      }),
    )

    assert_true(
      journal.prepare_file_site_installation(_ => Some("same fingerprint"))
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
      journal.prepare_file_site_installation(fingerprint) is Err(SourceChanged),
    )
  }
}

///|
#cfg(target="js")
let execution_site_priced_forward_fixture : String =
  #|"input_transfer":{"origin":"https://127.0.0.1:51445","key":"forward private key","cert":"producer certificate","ca":"forward CA","receiver_limits":{"max_bytes":"16384","max_objects":"2","max_chunks":7,"max_manifest_bytes":4096,"max_binding_bytes":2048},"estimate":{"startup_ms":11,"fixed_ms":5,"per_row_ms":2,"per_wire_byte_ms":1,"retained_bytes":"3","execution_bytes":"4"}},

///|
#cfg(target="js")
test "Local and HTTPS lend the forward mTLS route from the adopted gateway file" {
  let forward = execution_site_priced_forward_fixture
  let gateway = execution_site_gateway_credential_fixture.replace_all(
    old="\"output_transfer\":",
    new=forward + "\"output_transfer\":",
  )
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      gateway=true,
      gateway_wire=Some(gateway),
    )
    let (journal, close) = open(journal_open)
    defer close()
    let fingerprint = (certificate : String) => Some(certificate)
    let adoption = journal
      .prepare_file_site_installation(fingerprint)
      .unwrap()
      .unwrap()
    assert_false(adoption.adopts_placed_file_producer())
    assert_true(adoption.priced_input_transfer is Some(_))
    let transfer = adoption.gateway.input_transfer.unwrap()
    let credentials = transfer.credentials
    assert_eq(credentials.origin, "https://127.0.0.1:51445")
    assert_eq(credentials.key, "forward private key")
    assert_eq(credentials.ca, "forward CA")
    let input_bounds = credentials.receiver_limits.unwrap()
    let output_bounds = adoption.gateway.output_transfer.unwrap().receiver_limits.unwrap()
    assert_eq(input_bounds.max_bytes, 16384L)
    assert_eq(input_bounds.manifest_chunks(), 2)
    assert_eq(input_bounds.max_binding_bytes, 2048)
    assert_eq(output_bounds.max_bytes, 32768L)
    assert_eq(output_bounds.manifest_chunks(), 4)
    assert_eq(output_bounds.max_manifest_bytes, 8192)
    let estimate = credentials.estimate.unwrap()
    assert_eq(estimate.startup_ms, 11L)
    let schedule = adopted_file_site_transfer_schedule(estimate).unwrap()
    assert_eq(schedule.retained_bytes, 3L)
    assert_eq(schedule.execution_bytes, 4L)
    let lines = @cost.evaluate_rate_schedule(
      schedule.rate,
      Some(3L),
      Some(12L),
      None,
    ).unwrap()
    let duration = @cost.assess_serial(
      1,
      lines,
      @cost.rate_schedule_work(schedule.rate),
    ).unwrap()
    assert_true(duration is @cost.Complete(23L))
    assert_eq(transfer.source.fingerprint, "producer certificate")
    assert_eq(transfer.source.binding.site_key, "file-producer")
    assert_eq(transfer.source.binding.site_generation, 2)
    assert_eq(transfer.destination.fingerprint, "destination certificate")
    assert_eq(transfer.destination.binding.site_key, "site-a")
    assert_eq(transfer.destination.binding.site_generation, 7)
    assert_eq(
      transfer.destination.binding.runtime_revision,
      execution_site_runtime_bundle_cid,
    )
    assert_eq(adoption.gateway.key, "fixture gateway key")
    assert_eq(
      adoption.gateway.output_transfer.unwrap().origin,
      "https://127.0.0.1:51444",
    )
    let root = adoption.host.session.source_root
    journal
    .with_original_read(_ => {
      let name = "gateway-tls.json"
      let generation = root.inspect_file_generation(name).unwrap().unwrap()
      root.reclaim_file_generation(name, generation).unwrap()
      let writer = root.create_writer(name + ".stage", 4096L).unwrap()
      writer
      .append(
        @utf8.encode(
          gateway.replace_all(old="forward private key", new="replacement key"),
        ),
      )
      .unwrap()
      writer.seal(name).unwrap() |> ignore
    })
    .unwrap()
    assert_true(
      journal.prepare_file_site_installation(fingerprint) is Err(SourceChanged),
    )
  }
  let unpriced = forward.replace_all(
    old=(
      #|,"estimate":{"startup_ms":11,"fixed_ms":5,"per_row_ms":2,"per_wire_byte_ms":1,"retained_bytes":"3","execution_bytes":"4"}
    ),
    new="",
  )
  let open = execution_site_fixture(
    execution_site_runtime_bundle_cid,
    "aarch64-apple-darwin",
    false,
    file_producer=true,
    receiver=true,
    gateway=true,
    gateway_wire=Some(gateway.replace_all(old=forward, new=unpriced)),
  )
  let (journal, close) = open(@local_journal.open_host_journal)
  defer close()
  let adoption = journal
    .prepare_file_site_installation(cert => Some(cert))
    .unwrap()
    .unwrap()
  assert_true(adoption.gateway.input_transfer is Some(_))
  assert_true(adoption.priced_input_transfer is None)
  for
    invalid in [
      gateway.replace_all(
        old="\"cert\":\"producer certificate\"",
        new="\"cert\":\"destination certificate\"",
      ),
      gateway.replace_all(
        old="https://127.0.0.1:51445",
        new="https://127.0.0.1:51445/other",
      ),
      gateway.replace_all(old="\"fixed_ms\":5", new="\"fixed_ms\":-5"),
      gateway.replace_all(
        old="\"max_objects\":\"2\"",
        new="\"max_objects\":\"0\"",
      ),
      gateway.replace_all(
        old="\"max_manifest_bytes\":8192",
        new="\"max_manifest_bytes\":0",
      ),
    ] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      gateway=true,
      gateway_wire=Some(invalid),
    )
    let (journal, close) = open(
      @local_journal.open_configured_https_host_journal,
    )
    defer close()
    assert_true(
      journal.prepare_file_site_installation(cert => Some(cert))
      is Err(InvalidInput),
    )
  }
}

///|
#cfg(target="js")
test "File Compute rates are available only for the matching adopted Site and implementation" {
  let measured =
    #|{"site_key":"site-a","site_generation":7,"connector_revision":"local/1","strategy_revision":"strategy/1","fixed_ms":7,"per_row_ms":2,"per_wire_byte_ms":1}
  let cases = [
    (None, @cost.Unknown),
    (Some(measured), @cost.Complete(25L)),
    (Some(measured.replace_all(old="site-a", new="other-site")), @cost.Unknown),
    (
      Some(
        measured.replace_all(
          old="site_generation\":7",
          new="site_generation\":8",
        ),
      ),
      @cost.Unknown,
    ),
    (Some(measured.replace_all(old="local/1", new="local/2")), @cost.Unknown),
    (
      Some(measured.replace_all(old="strategy/1", new="strategy/2")),
      @cost.Unknown,
    ),
  ]
  let gateway = (compute : String?) => {
    let forward = match compute {
      None => execution_site_priced_forward_fixture
      Some(value) =>
        execution_site_priced_forward_fixture.replace_all(
          old="\"estimate\":",
          new="\"compute_estimate\":" + value + ",\"estimate\":",
        )
    }
    execution_site_gateway_credential_fixture.replace_all(
      old="\"output_transfer\":",
      new=forward + "\"output_transfer\":",
    )
  }
  let open = compute => {
    execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      receiver_budget=true,
      gateway=true,
      gateway_wire=Some(gateway(compute)),
    )(@local_journal.open_configured_https_host_journal)
  }
  for (wire, expected) in cases {
    let (journal, close) = open(wire)
    defer close()
    let original = journal
      .prepare_file_site_installation(cert => Some(cert))
      .unwrap()
      .unwrap()
    let rate = adopted_file_site_compute_schedule(
      original.gateway.input_transfer.unwrap().credentials.compute_estimate,
      original.receiver.unwrap().site,
    )
    assert_eq(adopted_file_site_duration(rate, 3L, 12L), expected)
  }
  for
    invalid in [
      "null",
      "[]",
      measured.replace_all(old="fixed_ms\":7", new="fixed_ms\":-7"),
      measured.replace_all(old="per_row_ms\":2", new="per_row_ms\":2.5"),
      measured.replace_all(
        old="per_wire_byte_ms\":1",
        new="per_wire_byte_ms\":\"1\"",
      ),
    ] {
    let (journal, close) = open(Some(invalid))
    defer close()
    assert_true(
      journal.prepare_file_site_installation(cert => Some(cert))
      is Err(InvalidInput),
    )
  }
}

///|
#cfg(target="js")
test "adopted execution and issuer capabilities cannot authorize return Transfer" {
  let fingerprint = (certificate : String) => Some(certificate)
  for role in ["7", "8"] {
    let replaced = execution_site_gateway_credential_fixture.replace_all(
      old=execution_site_test_cid("a"),
      new=execution_site_test_cid(role),
    )
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      gateway=true,
      gateway_wire=Some(replaced),
    )
    let (journal, close) = open(
      @local_journal.open_configured_https_host_journal,
    )
    defer close()
    assert_true(
      journal.prepare_file_site_installation(fingerprint) is Err(InvalidInput),
    )
  }
}

///|
#cfg(target="js")
test "the adopted Direct return requires destination storage and read limits" {
  let fixture = execution_site_gateway_credential_fixture
  for
    invalid in [
      fixture.replace_all(
        old=(
          #|,"direct_receiver":{"max_bytes":"262144","max_objects":"32","max_read_bytes":4096}
        ),
        new="",
      ),
      fixture.replace_all(
        old="\"max_bytes\":\"262144\"",
        new="\"max_bytes\":\"0\"",
      ),
      fixture.replace_all(
        old="\"max_objects\":\"32\"",
        new="\"max_objects\":\"0\"",
      ),
      fixture.replace_all(
        old="\"max_read_bytes\":4096",
        new="\"max_read_bytes\":1048577",
      ),
      fixture.replace_all(old="\"route\":\"direct\"", new="\"route\":\"store\""),
    ] {
    let open = execution_site_fixture(
      execution_site_runtime_bundle_cid,
      "aarch64-apple-darwin",
      false,
      file_producer=true,
      receiver=true,
      gateway=true,
      gateway_wire=Some(invalid),
    )
    let (journal, close) = open(
      @local_journal.open_configured_https_host_journal,
    )
    defer close()
    assert_true(
      journal.prepare_file_site_installation(cert => Some(cert))
      is Err(InvalidInput),
    )
  }
}

///|
test "File placement prices carried statistics and uses the adopted budget for capacity" {
  let rate = @cost.prepare_rate_schedule(
    1,
    [
      {
        work_slots: [0],
        fixed_ms: Some(5L),
        per_row_ms: Some(2L),
        per_wire_byte_ms: Some(1L),
        per_pair_ms: Some(0L),
      },
    ],
    3,
  ).unwrap()
  let transfer : NativeLocalFileSiteTransferEstimate = {
    rate,
    retained_bytes: 3L,
    execution_bytes: 4L,
  }
  let capacity : @connector.ExecutionCapacity = {
    transfer_bytes: 16L,
    retained_bytes: 4L,
    scratch_bytes: 5L,
    execution_bytes: 6L,
  }
  let budget = @remote_site.prepare_remote_dispatch_budget(10L, 20L).unwrap()
  let assess = (rows, wire_bytes, startup, estimate, budget, ceiling) => {
    plan_adopted_file_site_candidate(
      rows,
      wire_bytes,
      @cost.Complete(7L),
      { ..capacity, transfer_bytes: wire_bytes, },
      startup,
      estimate,
      budget,
      ceiling,
    )
  }
  assert_eq(
    assess(3L, 12L, Some(11L), Some(transfer), budget, 16L),
    @strategy.SiteCandidateAccepted(41L),
  )
  let measured = assess(3L, 12L, Some(11L), Some(transfer), budget, 16L)
  assert_false(
    prefer_adopted_file_site_candidate(Some(Complete(40L)), measured),
  )
  assert_false(
    prefer_adopted_file_site_candidate(Some(Complete(41L)), measured),
  )
  assert_false(
    prefer_adopted_file_site_candidate(Some(Complete(42L)), measured),
  )
  assert_false(prefer_adopted_file_site_candidate(Some(Unknown), measured))
  assert_true(prefer_adopted_file_site_candidate(None, measured))
  let measured_rate = adopted_file_site_rate(7L, 2L, 1L).unwrap()
  let measured_compute = adopted_file_site_duration(
    Some(measured_rate),
    3L,
    12L,
  )
  let measured_candidate = plan_adopted_file_site_candidate(
    3L,
    12L,
    measured_compute,
    capacity,
    Some(11L),
    Some(transfer),
    budget,
    16L,
    compute_origin=Some(@strategy.MeasuredSiteComputeEstimate),
  )
  assert_eq(
    measured_candidate,
    @strategy.SiteCandidateEstimated(59L, @strategy.MeasuredSiteComputeEstimate),
  )
  assert_true(prefer_adopted_file_site_candidate(None, measured_candidate))
  assert_false(
    prefer_adopted_file_site_candidate(
      Some(Complete(1000L)),
      measured_candidate,
    ),
  )
  assert_eq(
    assess(6L, 24L, Some(11L), Some(transfer), budget, 24L),
    @strategy.SiteCandidateAccepted(59L),
  )
  assert_eq(
    assess(3L, 12L, None, Some(transfer), budget, 16L),
    @strategy.SiteCandidateMissingDuration,
  )
  assert_eq(
    assess(3L, 12L, Some(11L), None, budget, 16L),
    @strategy.SiteCandidateTransferEstimateMissing,
  )
  assert_eq(
    assess(9223372036854775807L, 12L, Some(11L), Some(transfer), budget, 16L),
    @strategy.SiteCandidateTransferEstimateMissing,
  )
  let missing_compute = plan_adopted_file_site_candidate(
    3L,
    12L,
    @cost.Unknown,
    capacity,
    Some(11L),
    Some(transfer),
    budget,
    16L,
  )
  assert_eq(missing_compute, @strategy.SiteCandidateMissingDuration)
  assert_false(prefer_adopted_file_site_candidate(None, missing_compute))
  let fixture_default = plan_adopted_file_site_candidate(
    3L,
    12L,
    @cost.Unknown,
    capacity,
    Some(11L),
    Some(transfer),
    budget,
    16L,
    compute_origin=Some(@strategy.DefaultSiteComputeEstimate),
  )
  assert_eq(
    fixture_default,
    @strategy.SiteCandidateEstimated(44L, @strategy.DefaultSiteComputeEstimate),
  )
  assert_true(prefer_adopted_file_site_candidate(None, fixture_default))
  assert_false(
    prefer_adopted_file_site_candidate(
      None,
      assess(3L, 12L, Some(11L), None, budget, 16L),
    ),
  )
  assert_eq(
    assess(3L, 12L, Some(11L), Some(transfer), budget, 11L),
    @strategy.SiteCandidateCapacityExceeded,
  )
  let insufficient = @remote_site.prepare_remote_dispatch_budget(6L, 20L).unwrap()
  assert_eq(
    assess(3L, 12L, Some(11L), Some(transfer), insufficient, 16L),
    @strategy.SiteCandidateCapacityExceeded,
  )
}

///|
#cfg(target="js")
extern "js" fn create_execution_site_bundle_test_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const tmp = fs.realpathSync(process.getBuiltinModule('node:os').tmpdir());
  #|   const root = fs.mkdtempSync(path.join(tmp, 'actql-adopted-file-bundle-'));
  #|   fs.writeFileSync(path.join(root, '.actql-runtime-bundle.sqlite3'), '', {flag: 'wx', mode: 0o600});
  #|   return root;
  #| }

///|
#cfg(target="js")
test "Local and configured HTTPS File producers use the original runtime and observe a lost reply" {
  let primitives = @node_filesystem.node_local_filesystem()
  // The fixture requires the existing real advisory-lock primitive.
  guard primitives.open_advisory_lock is Some(_) else { return }
  let root_path = create_execution_site_bundle_test_directory()
  defer remove_test_pinned_journal_directory(root_path)
  let open_root = (path : String) => {
    @filesystem.open_root_in_current_read_context_with_custody(
      path,
      1024,
      private_root=true,
      primitives~,
    )
  }
  let root = open_root(root_path).unwrap()
  let module_bytes = b"node-module"
  let executable_bytes = b"runtime-one"
  let writer = root.create_writer("runtime-stage", 22L).unwrap()
  writer.append(module_bytes).unwrap()
  writer.append(executable_bytes).unwrap()
  let generation = writer.seal("runtime-component").unwrap()
  root.close().unwrap()
  let node_component = "sha256:" + @sha.hex(module_bytes)
  let native_component = "sha256:" + @sha.hex(executable_bytes)
  let manifest =
    #|{"bundle_name":"native-runtime","components":[{"bytes":"11","cid":"sha256:b464c471c90eefbeaf058e3ef883868b51fc1cbcac6ca0b29203b3d8e9e5e09c","role":"node_host_module"},{"bytes":"11","cid":"sha256:5cbfccb321655cdc50146d4dad052ac646ba09180cefd34d8c48cd248166346f","role":"runtime_executable"}],"connector_registration":"local","connector_revision":"local/1","issuer_authority":"bundle-authority-a","revision":"native/1","strategy_revision":"strategy/1","target_triple":"aarch64-apple-darwin","version":"actql-remote-runtime-bundle/0.1"}
  let cid = "sha256:" + @sha.hex(@utf8.encode(manifest))
  let signature = "BUGeC4NUSCHMM_FGKQ4hE1l3EeSru3EjunQMO7cVIvdaIiY4dCETFN6PyAAVoquDbeG_SdnSpD39nRX_IMPjAg"
  let public_key = "-----BEGIN PUBLIC KEY-----\n" +
    "MCowBQYDK2VwAyEAmIgW7KGhR/tUW/119YqVM2KQrF2LTPNIJWNoGR32HmI=\n" +
    "-----END PUBLIC KEY-----\n"
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  let fresh = Ref(true)
  let ports : @runtime_bundle.NativeRuntimeBundleOpenPorts = {
    root: open_root,
    database: (path, maximum) => {
      @local_journal.open_host_journal(path, fresh.val, maximum)
      .map_err(issue => @runtime_bundle.DatabaseRefused(issue))
      .map(database => {
        if fresh.val {
          initialize_test_pinned_journal_catalog(database)
        }
        database
      })
    },
  }
  let trust : Array[@runtime_bundle.NativeRuntimeBundleTrust] = [
    {
      authority: {
        issuer_authority: "bundle-authority-a",
        key_id: "key-a",
        public_key_pem: public_key,
      },
      admit_new_bundles: true,
    },
  ]
  let target = "aarch64-apple-darwin"
  let bundles = @runtime_bundle.open_runtime_bundle_store_with_trust_and_ports(
    ports, crypto, root_path, trust, target, 22L, 2, 4, 65536L,
  ).unwrap()
  bundles
  .adopt(
    "actql-remote-runtime-bundle-signature/0.1", "key-a", cid, manifest, signature,
    "runtime-component", generation,
  )
  .unwrap()
  |> ignore
  bundles.activate(cid).unwrap() |> ignore
  bundles.close_checked().unwrap()
  fresh.val = false
  let input = @remote_site.prepare_remote_input_binding("{}", 16).unwrap()
  let gateway = execution_site_gateway_credential_fixture.replace_all(
    old="\"output_transfer\":",
    new=execution_site_priced_forward_fixture + "\"output_transfer\":",
  )
  let claimants : Array[String] = []
  for
    journal_open in [
      @local_journal.open_host_journal, @local_journal.open_configured_https_host_journal,
    ] {
    let open = execution_site_fixture(
      cid,
      target,
      false,
      file_producer=true,
      producer_store_root=root_path,
      receiver=true,
      receiver_budget=true,
      gateway=true,
      gateway_wire=Some(gateway),
      runtime_material=Some((manifest, signature, public_key)),
    )
    let (host, close) = open(journal_open)
    defer close()
    let installation = host
      .prepare_file_site_installation(cert => Some(cert))
      .unwrap()
      .unwrap()
    assert_true(installation.adopts_placed_file_producer())
    let (site, bundles, maximum) = installation
      .open_adopted_producer_site(ports)
      .unwrap()
    defer bundles.close_checked().unwrap()
    assert_eq(maximum, 65536L)
    let hold_id = "adopted-file-producer"
    let wrong = @site.create_site("file-producer", 1, cid, 2, 2, 65536L, 65536L).unwrap()
    assert_true(
      installation.open_producer_runtime(
        wrong,
        bundles,
        node_component,
        65536L,
        process_component=@runtime_bundle.NodeHostModule,
      )
      is Err(
        {
          issue: @remote_runtime.Journal(@journal.StaleSiteBinding),
          cleanup: None,
        },
      ),
    )
    assert_eq(@site.site_key(site), "file-producer")
    assert_true(@site.site_binding_current(site, 2, cid))
    assert_false(@site.site_capacity_supports(site, 65537L, 0L))
    let first = @site.start_site_operation(site, 0L, 0L).unwrap()
    let second = @site.start_site_operation(site, 0L, 0L).unwrap()
    assert_true(@site.start_site_operation(site, 0L, 0L) is None)
    assert_true(@site.settle_site_operation(first))
    assert_true(@site.settle_site_operation(second))
    let first_transfer = @site.start_site_transfer(site, site, 0L, 0L).unwrap()
    let second_transfer = @site.start_site_transfer(site, site, 0L, 0L).unwrap()
    assert_true(@site.start_site_transfer(site, site, 0L, 0L) is None)
    assert_true(@site.settle_site_transfer_source(first_transfer))
    assert_true(@site.settle_site_transfer_destination(first_transfer))
    assert_true(@site.settle_site_transfer_source(second_transfer))
    assert_true(@site.settle_site_transfer_destination(second_transfer))
    assert_true(
      bundles.acquire_active_component_with_custody(
        node_component,
        target,
        hold_id,
        expected_runtime_bundle_cid=execution_site_test_cid("b"),
        process_component=@runtime_bundle.NodeHostModule,
      )
      is Err(RefusedBeforeHolding(@runtime_bundle.ComponentMismatch)),
    )
    assert_true(
      bundles.acquire_active_component(node_component, target, hold_id)
      is Err(@runtime_bundle.ComponentMismatch),
    )
    assert_false(bundles.release(hold_id).unwrap())
    assert_true(
      installation.open_producer_runtime(
        site,
        bundles,
        native_component,
        65536L,
        process_component=@runtime_bundle.NodeHostModule,
      )
      is Err({ issue: @remote_runtime.RuntimeUnsupported, cleanup: None, }),
    )
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "0")
    let failure = installation
      .open_producer_runtime(
        site,
        bundles,
        node_component,
        0L,
        process_component=@runtime_bundle.NodeHostModule,
      )
      .unwrap_err()
    assert_true(failure.issue is @remote_runtime.Journal(_))
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "1")
    assert_true(failure.cleanup.unwrap()())
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "0")
    let producer = installation
      .open_producer_runtime(
        site,
        bundles,
        node_component,
        65536L,
        process_component=@runtime_bundle.NodeHostModule,
      )
      .unwrap()
    let native_runtime = bundles
      .acquire_active_component(native_component, target, hold_id)
      .unwrap()
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "2")
    bundles.verify_active_component_binding(native_runtime).unwrap()
    assert_true(bundles.release(hold_id).unwrap())
    let binding : @remote_site.RemoteRetainedInputDestination = {
      site_key: "file-producer",
      site_generation: 2,
      runtime_bundle_cid: cid,
    }
    assert_true(producer.site_current(binding))
    assert_false(producer.site_current({ ..binding, site_key: "site-a", }))
    assert_false(producer.site_current({ ..binding, site_generation: 1, }))
    assert_false(
      producer.site_current({
        ..binding,
        runtime_bundle_cid: execution_site_test_cid("b"),
      }),
    )
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "1")
    let request = execution_site_test_dispatch(
      "main-coordinator",
      execution_site_test_cid("1"),
      execution_site_test_cid("2"),
      runtime_revision=cid,
      input_cid=Some(@remote_site.remote_input_binding_cid(input)),
    )
    let begins = Ref(0)
    let prepare = () => {
      begins.val += 1
      Err(ForeignAcquisition)
    }
    let replies : Array[(String, Int32, Int32)] = []
    let receive = (peer, generation, status) => {
      replies.push(
        (
          peer,
          generation,
          @remote_site.remote_dispatch_response_revision(status),
        ),
      )
      Err(DispatchUnconfirmed)
    }
    assert_true(producer.publish(request, input, prepare, receive) is None)
    assert_true(producer.observe(request, receive) is None)
    assert_eq(begins.val, 1)
    assert_eq(replies.length(), 2)
    assert_eq(replies[0], replies[1])
    assert_eq(replies[0].0, "file-producer")
    assert_eq(replies[0].1, 2)
    assert_true(replies[0].2 > 0)
    let claimant = producer.journal.start_claimant(request).unwrap().unwrap()
    assert_true(claimant.has_prefix("runtime-process:file-producer:"))
    assert_false(claimants.contains(claimant))
    claimants.push(claimant)
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "2")
    assert_true(producer.runtime.retire_dispatch(request).unwrap())
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "1")
    assert_true(producer.close())
    assert_true(@site.site_binding_current(site, 2, cid))
    assert_false(producer.site_current(binding))
    assert_false(bundles.release(claimant).unwrap())
    assert_eq(bundles.inspect(cid).unwrap().unwrap().state[2], "0")
    assert_true(
      installation.host.database.read("site_metadata", "binding") is Ok(_),
    )
  }
}

///|
#cfg(target="js")
async test "placed File cleanup retains the same receiver until stop is confirmed" {
  let file = NativeLocalFileRun::new()
  let attempts = Ref(0)
  let entered = @async.Semaphore::Semaphore(1, initial_value=0)
  let reply = @async.Semaphore::Semaphore(1, initial_value=0)
  assert_true(
    file.retain_placed_transfer_cleanup(async fn() noraise {
      attempts.val += 1
      if attempts.val == 1 {
        entered.release()
        reply.acquire()
        return false
      }
      true
    }),
  )
  assert_false(file.close_work())
  @async.with_task_group(group => {
    let first = group.spawn(() => file.finish_placed_transfer_cleanup())
    entered.acquire()
    assert_false(file.finish_placed_transfer_cleanup())
    assert_false(file.close_work())
    assert_eq(attempts.val, 1)
    reply.release()
    assert_false(first.wait())
  })
  assert_false(file.close_work())
  assert_true(file.finish_placed_transfer_cleanup())
  assert_true(file.close_work())
  assert_true(file.finish_placed_transfer_cleanup())
  assert_eq(attempts.val, 2)
}
