///|
#cfg(target="js")
fn execution_site_fixture(
  runtime_revision : String,
  target_triple : String,
  altered_signature : Bool,
) -> (NativeLocalJournalOpen) -> (NativeLocalJournalCapture, () -> Unit) {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let host =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json","signature_key_id":"key-a","target_triple":"TARGET"}}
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
  root.close().unwrap()
  journal_open => {
    let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
    open_fixed_account_test_journal(
      path,
      "account.json",
      crypto,
      root_opening,
      configuration_files=[
        "host.json", "site.json", "runtime.json", "runtime.sig", "trust.json", "bundle.pub",
      ],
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
