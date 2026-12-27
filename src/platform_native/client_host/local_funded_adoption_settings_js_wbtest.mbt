///|
#cfg(target="js")
fn funded_adoption_settings_fixture(
  environment_bytes~ : Int32 = 3969549,
  inventory_bytes~ : Int32 = 169168,
) -> (String, NativeLocalInstalledSources, Array[(String, Bytes)]) raise {
  let path = create_epoch_test_directory()
  let root = open_private_host_test_root(path~)
  defer root.close().unwrap()
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[]}
  let environment = "{}"
  let inventory =
    #|{"version":"actql-config/0.1","native":{"source":{"kind":"https_site","sites":[{"site_file":"site.json","profile_wire":"{}"}]}}}
  let originals = [
    (
      "environment.json",
      @utf8.encode(
        environment + " ".repeat(environment_bytes - environment.length()),
      ),
    ),
    (
      "source-installation.json",
      @utf8.encode(inventory + " ".repeat(inventory_bytes - inventory.length())),
    ),
  ]
  local_adoption_write(root, "account.json", @utf8.encode(account)).unwrap()
  |> ignore
  local_adoption_write(root, "site.json", b"{}").unwrap() |> ignore
  for (name, body) in originals {
    local_adoption_write(root, name, body).unwrap() |> ignore
  }
  let (name, body) = originals[1]
  let source = admit_native_local_source_original(name, body, funding=(_, _) => {
    true
  })
  (path, { originals: [source], row_read_bindings: None, }, originals)
}

///|
#cfg(target="js")
fn with_funded_adoption_settings(
  path : String,
  sources : NativeLocalInstalledSources,
  fresh : Bool,
  observe : (NativeLocalJournalCapture, NativeLocalJournalCaptureIssue?) -> Unit raise,
  open_journal~ : NativeLocalJournalOpen = @local_journal.open_host_journal,
  additional_names~ : Array[String] = [],
  resolve_source_files~ : (String) -> NativeLocalSourceFileSelector? = registered_local_source_file_selector,
) -> Unit raise {
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let crypto = epoch_test_crypto()
  let filesystem = @node_filesystem.node_local_filesystem()
  let original = native_local_journal_original_resources(host, pair, read, 0L)
  let construction = Some(units => original.prepare_account_construction(units))
  let adoption = original
    .stage(@arena.HostRead, () => {
      prepare_local_existing_adoption_capture(
        {
          parent_path: path,
          state_name: @host.client_local_journal_state_directory(),
          source_path: path,
          source_name: "account.json",
          account_id: "operator",
          configuration_files: [
            "environment.json", "site.json", "source-installation.json", ..additional_names,
          ],
          managed_root_path: Some(
            path + "/" + @host.client_local_publication_results_directory(),
          ),
        },
        crypto,
        CurrentOriginalReadRoots(4096, Some(filesystem)),
        existing_only=!fresh,
        source_originals=Some(sources),
        environment_file=Some("environment.json"),
        construction~,
        resolve_source_files~,
      )
    })
    .unwrap()
  defer close_original_local_host(
    () => (None, Some(adoption)),
    () => None,
    Some(resources),
    issue => issue,
    crypto~,
    with_read_cleanup=close => {
      original.stage(@arena.HostRead, () => Ok(close()), cleanup=true).unwrap()
    },
  ).unwrap()
  let opened = original
    .stage(@arena.HostRead, () => {
      Ok(
        adoption.open(
          construction~,
          canonical_journal=true,
          journal_open=Some(open_journal),
          read_effective_account=filesystem.read_effective_account,
          initialization=SharedGenesis,
        ),
      )
    })
    .unwrap()
  assert_true(opened.issue() is None)
  let journal = adoption
    .capture_journal_with_original_resources(
      host,
      pair,
      read,
      60000.0,
      8,
      8388608L,
      metadata_retained=original.metadata_retained(),
    )
    .unwrap()
  let opened = journal.open()
  observe(journal, opened.issue())
}

///|
#cfg(target="js")
fn check_funded_adoption_settings_read(
  journal : NativeLocalJournalCapture,
  issue : NativeLocalJournalCaptureIssue?,
  originals : Array[(String, Bytes)],
) -> Unit raise {
  guard issue is None && journal.opening is JournalAcquired(connection) else {
    fail("the selected originals did not open")
  }
  for (name, body) in originals {
    let stored = journal
      .with_original_read(_ => {
        journal.with_original_journal_queries((_, queries) => {
          let manifest = connection.session.settings.manifest
          let point = @host.client_local_journal_settings_manifest_point(
            funded=true,
          )
          guard queries.funded_row(
              @host.ReadKey(point.key),
              point.max_body_bytes,
              NativeLocalJournalReadQueries::fund_bounded_row,
            )
            is Ok(row) &&
            row.revision == 0L &&
            row.body == manifest &&
            @host.client_local_retained_product_manifest_descriptions(row.body)
            is Ok(files) &&
            files.iter().find_first(file => file.name == name) is Some(expected) &&
            expected.size == body.length().to_int64() &&
            expected.content_cid == "sha256:" + @sha.hex(body) else {
            return Err(CustodyLost)
          }
          retained_product_settings_file(queries, expected)
        })
      })
      .unwrap()
      .unwrap()
    assert_true(stored == body)
  }
}

///|
#cfg(target="js")
test "funded adoption settings keep each original extent and CID on a cold Journal Read" {
  let (path, sources, originals) = funded_adoption_settings_fixture()
  for fresh in [true, false] {
    with_funded_adoption_settings(path, sources, fresh, (journal, issue) => {
      check_funded_adoption_settings_read(journal, issue, originals)
    })
  }
  let filename = funded_adoption_settings_database(path)
  let ordinary = @local_journal.open_host_journal(
    filename,
    false,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
  ).unwrap()
  ordinary.begin_journal_write().unwrap()
  for (name, body) in originals {
    assert_true(
      ordinary.insert("client_local_settings", "other:" + name, body)
      is Err(@sqlite.BodyTooLarge),
    )
  }
  ordinary.rollback_journal_write().unwrap()
  ordinary.close_checked().unwrap()
  for (name, body) in originals {
    let key = "file:" + name
    replace_funded_adoption_settings_body(
      filename,
      key,
      Bytes::make(body.length(), 42),
    )
    with_funded_adoption_settings(path, sources, false, (_, issue) => {
      assert_true(
        issue
        is Some(JournalAdoption(CustodyLost | DatabasePending(_, CustodyLost))),
      )
    })
    replace_funded_adoption_settings_body(filename, key, body)
  }
}

///|
#cfg(target="js")
fn funded_adoption_settings_database(path : String) -> String {
  path +
  "/" +
  @host.client_local_journal_state_directory() +
  "/" +
  @host.client_local_journal_database_filename()
}

///|
#cfg(target="js")
extern "js" fn replace_funded_adoption_settings_body(
  filename : String,
  key : String,
  body : Bytes,
) -> Unit =
  #| (filename, key, body) => {
  #|   const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|   const db = new DatabaseSync(filename);
  #|   try {
  #|     const change = db.prepare("UPDATE actql_records SET body=? WHERE namespace='client_local_settings' AND record_key=? AND revision=0 AND length(body)=?").run(body, key, body.length);
  #|     if (change.changes !== 1) throw new Error('expected the original settings row at revision zero');
  #|   } finally { db.close(); }
  #| }

///|
#cfg(target="js")
test "funded adoption settings capacity refusal rolls back an earlier original insert" {
  let (path, sources, originals) = funded_adoption_settings_fixture()
  let statements : Array[@host.ClientJournalPhysicalTransactionStep] = []
  let attempted_extents : Array[Int64] = []
  let registration = @local_journal.registration()
  let open_journal = (filename, fresh, limit) => {
    guard fresh else { return Err(@sqlite.Collision) }
    (registration.connect)(filename, @local_backend.Fresh, None).map(pair => {
      let connection = pair.0
      @sqlite.use_pinned_local_journal(
        {
          ..connection,
          transaction_step: step => {
            statements.push(step)
            (connection.transaction_step)(step)
          },
          mutate_record: (mutation, target, body, extent) => {
            // Refuse the second original at the physical boundary after
            // the first succeeded in the same real SQLite transaction.
            if target.namespace_name == "client_local_settings" &&
              target.key == "file:source-installation.json" {
              attempted_extents.push(extent)
              return Err(@sqlite.CapacityExceeded)
            }
            let result = (connection.mutate_record)(
              mutation, target, body, extent,
            )
            if target.namespace_name == "client_local_settings" &&
              target.key == "file:environment.json" &&
              result is Ok(0L) {
              attempted_extents.push(extent)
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
      assert_eq(
        attempted_extents,
        originals.map(file => file.1.length().to_int64()),
      )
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
  )
  assert_true(statements.last() is Some(@host.Rollback))
  assert_false(statements.iter().any(step => step is @host.Commit))
  let point = @host.client_local_journal_settings_manifest_point()
  assert_true(
    initial_adoption_receipt(
      funded_adoption_settings_database(path),
      point.key.namespace_name,
      point.key.key,
    ).is_empty(),
  )
}
