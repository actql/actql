///|
#cfg(target="js")
test "the fixed Journal lends only adopted execution Site originals in its current Read" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  let host =
    #|{"version":"actql-host/0.1","execution_site":{"site_binding":"site.json","bundle_manifest":"runtime.json","bundle_signature":"runtime.sig","bundle_trust":"trust.json"}}
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[]}
  let trust =
    #|{"version":"actql-native-runtime-bundle-trust/0.1","authorities":[{"issuer_authority":"bundle-operator","key_id":"site-key","public_key_name":"bundle.pub","admit_new_bundles":true}]}
  for
    (name, body) in [
      ("account.json", account),
      ("host.json", host),
      ("site.json", "original Site"),
      ("runtime.json", "original bundle"),
      ("runtime.sig", "original signature"),
      ("trust.json", trust),
      ("bundle.pub", "original key"),
    ] {
    let writer = root.create_writer(name + ".stage", 4096L).unwrap()
    writer.append(@utf8.encode(body)).unwrap()
    writer.seal(name).unwrap() |> ignore
  }
  root.close().unwrap()
  let (journal, close) = open_fixed_account_test_journal(
    path,
    "account.json",
    epoch_test_crypto(),
    root_opening,
    configuration_files=[
      "host.json", "site.json", "runtime.json", "runtime.sig", "trust.json", "bundle.pub",
    ],
  )
  defer close()
  assert_true(
    journal.execution_site_originals_in_original_read()
    is Err(OriginalResourceScopePending),
  )
  let originals = journal
    .with_original_read(_ => journal.execution_site_originals_in_original_read())
    .unwrap()
    .unwrap()
    .unwrap()
  assert_eq(originals.site_binding, b"original Site")
  assert_eq(originals.bundle_manifest, b"original bundle")
  assert_eq(originals.bundle_signature, b"original signature")
  assert_eq(originals.bundle_trust.length(), 1)
  let trust = originals.bundle_trust[0]
  assert_eq(trust.authority.issuer_authority, "bundle-operator")
  assert_eq(trust.authority.key_id, "site-key")
  assert_eq(trust.authority.public_key_pem, "original key")
  assert_true(trust.admit_new_bundles)
}
