///|
#cfg(target="js")
fn fixture_source_file_selector(
  version : String,
) -> NativeLocalSourceFileSelector? {
  guard version == "actql-installed-fixture-source/0.1" else { return None }
  Some(profile => {
    guard profile.fields(["connectorId", "publicationPath"]) is Ok(fields) &&
      @decode.nonempty_text_field(fields, "connectorId") is Some(_) &&
      @local.installed_http_source_absolute_path(fields, "publicationPath")
      is Some(path) else {
      return Err(Profile)
    }
    Ok([path])
  })
}

///|
#cfg(target="js")
fn additional_source_settings_fixture(
  bytes : Int32,
) -> (String, NativeLocalInstalledSources, Bytes) raise {
  let (path, _, _) = funded_adoption_settings_fixture(
    environment_bytes=2,
    inventory_bytes=256,
  )
  let root = open_private_host_test_root(path~)
  defer root.close().unwrap()
  let file = "source-installation.json"
  let original = root.inspect_file_generation(file).unwrap().unwrap()
  root.reclaim_file_generation(file, original).unwrap()
  let profile = "{\"version\":\"actql-installed-fixture-source/0.1\",\"connectorId\":\"fixture\",\"publicationPath\":" +
    Json::string(path + "/publication.json").stringify() +
    "}"
  let inventory = "{\"version\":\"actql-config/0.1\",\"native\":{\"source\":{\"kind\":\"https_site\",\"sites\":[{\"site_file\":\"site.json\",\"profile_wire\":" +
    Json::string(profile).stringify() +
    "}]}}}"
  let inventory = @utf8.encode(inventory)
  let body = @utf8.encode("{}" + " ".repeat(bytes - 2))
  ignore(local_adoption_write(root, file, inventory).unwrap())
  ignore(local_adoption_write(root, "publication.json", body).unwrap())
  let source = admit_native_local_source_original(file, inventory, funding=(
    _,
    _,
  ) => true)
  (path, { originals: [source], row_read_bindings: None, }, body)
}

///|
#cfg(target="js")
test "only the registered additional document uses its own funded Journal extent" {
  let limit = @host.CLIENT_RUN_JOURNAL_BODY_BYTES
  for size in [limit, limit + 1] {
    let (path, sources, body) = additional_source_settings_fixture(size)
    let extents : Array[(String, Int64)] = []
    let registration = @local_journal.registration()
    let open_journal = (filename, fresh, limit) => {
      guard fresh else { return Err(@sqlite.Collision) }
      (registration.connect)(filename, @local_backend.Fresh, None).map(pair => {
        let connection = pair.0
        @sqlite.use_pinned_local_journal(
          {
            ..connection,
            mutate_record: (mutation, target, body, extent) => {
              if target.namespace_name == "client_local_settings" {
                extents.push((target.key, extent))
              }
              (connection.mutate_record)(mutation, target, body, extent)
            },
          },
          limit,
        )
      })
    }
    let additional_names = ["publication.json"]
    with_funded_adoption_settings(
      path,
      sources,
      true,
      (journal, issue) => {
        check_funded_adoption_settings_read(journal, issue, [
          ("publication.json", body),
        ])
      },
      open_journal~,
      additional_names~,
      resolve_source_files=fixture_source_file_selector,
    )
    assert_eq(
      extents.iter().find_first(entry => entry.0 == "file:publication.json"),
      Some(("file:publication.json", size.to_int64())),
    )
    for
      key in [
        "file:environment.json", "file:site.json", "file:source-installation.json",
      ] {
      assert_eq(
        extents.iter().find_first(entry => entry.0 == key),
        Some((key, limit.to_int64())),
      )
    }
    with_funded_adoption_settings(
      path,
      sources,
      false,
      (journal, issue) => {
        check_funded_adoption_settings_read(journal, issue, [
          ("publication.json", body),
        ])
      },
      additional_names~,
      resolve_source_files=fixture_source_file_selector,
    )
    replace_funded_adoption_settings_body(
      funded_adoption_settings_database(path),
      "file:publication.json",
      Bytes::make(size, 42),
    )
    with_funded_adoption_settings(
      path,
      sources,
      false,
      (_, issue) => {
        assert_true(
          issue
          is Some(
            JournalAdoption(CustodyLost | DatabasePending(_, CustodyLost)),
          ),
        )
      },
      additional_names~,
      resolve_source_files=fixture_source_file_selector,
    )
  }
}

///|
#cfg(target="js")
test "refusing the additional document rolls back the first Journal transaction" {
  let size = @host.CLIENT_RUN_JOURNAL_BODY_BYTES + 1
  let (path, sources, _) = additional_source_settings_fixture(size)
  let steps = []
  let settled = []
  let registration = @local_journal.registration()
  let open_journal = (filename, fresh, limit) => {
    guard fresh else { return Err(@sqlite.Collision) }
    (registration.connect)(filename, @local_backend.Fresh, None).map(pair => {
      let connection = pair.0
      @sqlite.use_pinned_local_journal(
        {
          ..connection,
          transaction_step: step => {
            steps.push(step)
            (connection.transaction_step)(step)
          },
          mutate_record: (mutation, target, body, extent) => {
            if target.namespace_name == "client_local_settings" &&
              target.key == "file:publication.json" {
              settled.push((target.key, extent))
              return Err(@sqlite.CapacityExceeded)
            }
            let result = (connection.mutate_record)(
              mutation, target, body, extent,
            )
            if target.namespace_name == "client_local_settings" &&
              target.key == "file:environment.json" &&
              result is Ok(0L) {
              settled.push((target.key, extent))
            }
            result
          },
        },
        limit,
      )
    })
  }
  with_funded_adoption_settings(
    path,
    sources,
    true,
    (_, issue) => {
      assert_true(
        issue
        is Some(
          JournalAdoption(
            DatabasePending(_, Physical(@sqlite.CapacityExceeded)),
          ),
        ),
      )
    },
    open_journal~,
    additional_names=["publication.json"],
    resolve_source_files=fixture_source_file_selector,
  )
  assert_eq(settled, [
    ("file:environment.json", @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()),
    ("file:publication.json", size.to_int64()),
  ])
  assert_true(steps.last() is Some(@host.Rollback))
  assert_false(steps.iter().any(step => step is @host.Commit))
  let manifest = @host.client_local_journal_settings_manifest_point()
  let database = funded_adoption_settings_database(path)
  assert_true(
    initial_adoption_receipt(
      database,
      manifest.key.namespace_name,
      manifest.key.key,
    ).is_empty(),
  )
  assert_true(
    initial_adoption_receipt(
      database, "client_local_settings", "file:environment.json",
    ).is_empty(),
  )
  assert_true(
    initial_adoption_receipt(
      database, "client_local_settings", "file:publication.json",
    ).is_empty(),
  )
}

///|
#cfg(target="js")
test "the registered document cannot lend a larger ordinary Site file or an unselected path" {
  let (path, sources, _) = additional_source_settings_fixture(131073)
  guard sources.https_site() is Some(site) else {
    fail("Expected registered Source")
  }
  assert_true(
    site.additional_configuration_names(
      path,
      ["site.json"],
      (_, _) => true,
      resolve=fixture_source_file_selector,
    )
    is Err(HttpSourceConfiguration(Profile)),
  )
  let root = open_private_host_test_root(path~)
  defer root.close().unwrap()
  let old_site = root.inspect_file_generation("site.json").unwrap().unwrap()
  root.reclaim_file_generation("site.json", old_site).unwrap()
  let crypto = epoch_test_crypto()
  let at_limit = Bytes::make(65536, 32)
  let site_generation = local_adoption_write(root, "site.json", at_limit).unwrap()
  assert_true(
    read_native_local_configuration_file(root, "site.json", crypto, None)
    is Ok(original) &&
    original.body == at_limit,
  )
  root.reclaim_file_generation("site.json", site_generation).unwrap()
  ignore(
    local_adoption_write(root, "site.json", Bytes::make(65537, 32)).unwrap(),
  )
  assert_true(
    site.additional_configuration_names(
      path,
      ["site.json", "publication.json"],
      (_, _) => true,
      resolve=fixture_source_file_selector,
    )
    is Ok(["publication.json"]),
  )
  assert_true(
    read_native_local_configuration_file(root, "site.json", crypto, None)
    is Err(ConfigurationLimit),
  )
}
