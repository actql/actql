///|
test "original Local Host returns its Read only after the Journal and Runtime close" {
  let pending = Ref(true)
  let order = []
  let close_journal = () => {
    order.push("journal")
    Ok(())
  }
  let close_runtime = () => {
    order.push("runtime")
    if pending.val {
      Err("close pending")
    } else {
      Ok(())
    }
  }
  let close_read = () => {
    order.push("read")
    Ok(())
  }
  assert_eq(
    close_original_local_host_in_order(close_journal, close_runtime, close_read),
    Err("close pending"),
  )
  assert_eq(order, ["journal", "runtime"])
  order.clear()
  pending.val = false
  assert_eq(
    close_original_local_host_in_order(close_journal, close_runtime, close_read),
    Ok(()),
  )
  assert_eq(order, ["journal", "runtime", "read"])
  order.clear()
  assert_eq(
    close_original_local_host(
      () => (None, None),
      () => None,
      None,
      _ => "unexpected close issue",
      return_read_children=close_read,
    ),
    Ok(()),
  )
  assert_eq(order, ["read"])
}

///|
#cfg(target="js")
test "SDK Product does not initialize a root containing a malformed retired format marker" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  let marker = "host-format.json"
  let original = b"wrong-format"
  local_adoption_write(root, marker, original).unwrap() |> ignore
  let generation = root.inspect_generation(marker).unwrap()

  let filesystem = @node_filesystem.node_local_filesystem()
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let database_opens = Ref(0)
  let adoption = Ref(None)
  let journal = Ref(None)
  let opening = prepare_native_local_retained_product_opening(
    path,
    4096,
    host,
    pair,
    read,
    epoch_test_crypto(),
    0L,
    journal_open=(path, fresh, limit) => {
      database_opens.val += 1
      @local_journal.open_configured_https_host_journal(path, fresh, limit)
    },
    root_primitives=filesystem,
    shared=true,
  )
  defer close_original_local_host(
    () => (Some(opening), adoption.val),
    () => None,
    Some(resources),
    issue => issue,
  ).unwrap()
  assert_true(
    opening.open_adopted_sdk_journal(
      filesystem.read_effective_account,
      value => adoption.val = Some(value),
      value => journal.val = Some(value),
      operator_home=path,
      source_profile=None,
      require_mock=false,
      https=None,
      fresh_at=Some("1970-01-01T00:00:01.000Z"),
    )
    is Err(AdoptedSdkObservation(Filesystem(GenerationMismatch))),
  )
  assert_true(adoption.val is None && journal.val is None)
  assert_eq(database_opens.val, 0)
  assert_eq(root.inspect_generation(marker).unwrap(), generation)
  assert_eq(local_adoption_read(root, marker, 4096L).unwrap().0, original)
  let names : Array[String] = []
  let scanned : Result[Result[Unit, Unit], @filesystem.NativeFilesystemIssue] = root.scan_file_names(
    4L,
    name => {
      names.push(name)
      Ok(())
    },
  )
  assert_true(scanned is Ok(Ok(_)))
  assert_eq(names, [marker])
}

///|
#cfg(target="js")
test "SDK Product retains its initial Account through one Journal and a cold Read" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/sdk-installation"
  let filesystem = @node_filesystem.node_local_filesystem()
  let opens = []
  let account_cids = []
  let connections : Array[NativeLocalHostConnection] = []
  for fresh_at in [Some("1970-01-01T00:00:01.000Z"), None] {
    let resources = open_fixed_test_read_resources()
    let (host, read, pair) = resources.originals().unwrap()
    let opening = prepare_native_local_retained_product_opening(
      path,
      4096,
      host,
      pair,
      read,
      epoch_test_crypto(),
      0L,
      journal_open=(filename, fresh, limit) => {
        opens.push(fresh)
        @local_journal.open_host_journal(filename, fresh, limit)
      },
      root_primitives=filesystem,
      shared=true,
    )
    let adoption = Ref(None)
    let journal = Ref(None)
    defer close_original_local_host(
      () => (Some(opening), adoption.val),
      () => None,
      Some(resources),
      issue => issue,
    ).unwrap()
    assert_eq(
      opening
      .open_adopted_sdk_journal(
        filesystem.read_effective_account,
        value => adoption.val = Some(value),
        value => journal.val = Some(value),
        operator_home=parent,
        source_profile=None,
        require_mock=false,
        https=None,
        fresh_at~,
      )
      .unwrap(),
      None,
    )
    let journal = journal.val.unwrap()
    guard journal.opening is JournalAcquired(connection) else {
      fail("Missing Journal")
    }
    assert_true(journal.journal_durability() is Some(Durable))
    assert_true(connection.journal_durability() is Some(Durable))
    connections.push(connection)
    let (account_id, account_cid) = journal
      .with_original_read(_ => {
        let account = journal.configuration_in_original_read().unwrap()
        (account.account_id(), account.configuration_cid())
      })
      .unwrap()
    let (principal, _) = @host.client_local_product_default_control()
    assert_eq(account_id, principal)
    account_cids.push(account_cid)
  }
  assert_eq(opens, [true, false])
  for connection in connections {
    assert_true(connection.journal_durability() is None)
  }
  assert_eq(account_cids.length(), 2)
  assert_eq(account_cids[0], account_cids[1])
}

///|
#cfg(target="js")
test "SDK Product refuses oversized single-Site settings before transferring adoption ownership" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let parent = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  parent.create_directory("source").unwrap() |> ignore
  let source = local_adoption_open_child(parent, "source", custody).unwrap()
  let source_file = "source-installation.json"
  let site_file = "site.json"
  let operator : Json = {
    "version": "actql-config/0.1",
    "account_config": "account.json",
    "native": {
      "check_environment": {
        "file": "environment.json",
        "evidence_bundle_cid": "environment",
      },
      "local": {
        "account_id": "operator",
        "principal": "operator",
        "connection": "cli",
        "state_parent": Json::string(path),
        "state_name": "state",
        "managed_root": Json::string(path),
        "sqlite_library": "/runtime/libsqlite3",
        "signature_library": "/runtime/libcrypto",
        "submission_ttl_ms": 60000,
        "journal_record_limit": 8,
        "journal_snapshot_bytes": 8388608,
        "installation_files": [
          Json::string(site_file),
          Json::string(source_file),
        ],
        "source_file": Json::string(source_file),
      },
    },
  }
  let config = @utf8.encode(operator.stringify())
  local_adoption_write(source, "config.json", config).unwrap() |> ignore
  let source_body : Json = {
    "version": "actql-config/0.1",
    "native": {
      "source": {
        "kind": "https_site",
        "site_file": Json::string(site_file),
        "profile_wire": "{}",
      },
    },
  }
  let text = source_body.stringify()
  let limit = 65536
  let bounded = text + " ".repeat(limit - @utf8.encode(text).length())
  let exact = @utf8.encode(bounded)
  let generation = local_adoption_write(source, source_file, exact).unwrap()

  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let database_opens = Ref(0)
  let account_reads = Ref(0)
  let adoption = Ref(None)
  let opening = prepare_native_local_retained_product_opening(
    path,
    4096,
    host,
    pair,
    read,
    epoch_test_crypto(),
    0L,
    journal_open=(filename, fresh, limits) => {
      database_opens.val += 1
      @local_journal.open_host_journal(filename, fresh, limits)
    },
    root_primitives=@node_filesystem.node_local_filesystem(),
    shared=true,
  )
  opening.acquisition.parent = Some(parent)
  opening.acquisition.source_root = Some(source)
  defer close_original_local_host(
    () => (Some(opening), adoption.val),
    () => None,
    Some(resources),
    issue => issue,
  ).unwrap()

  let selected = opening.resources
    .stage(@arena.HostRead, () => {
      opening.select_operator_adoption("config.json", path, None)
    })
    .unwrap()
  let original = selected.source.unwrap()
  assert_eq(original.configuration_originals(), [(source_file, exact)])
  assert_true(original.https_site() is Some(_))
  source.reclaim_generation(source_file, generation).unwrap()
  let over = @utf8.encode(bounded + " ")
  let over_generation = local_adoption_write(source, source_file, over).unwrap()
  assert_eq(over_generation.size, limit.to_int64() + 1L)

  // The funded read can load an external inventory above 64 KiB. The
  // selected single-Site settings still exceed their own ceiling before
  // SDK ownership can transfer.
  opening.settings = Some((config, @host.OperatorProduct("config.json"), ""))
  assert_true(
    opening.open_sdk_journal(
      _ => {
        account_reads.val += 1
        0
      },
      value => adoption.val = Some(value),
      operator_home=path,
    )
    is Err(AdoptionOriginal(ConfigurationLimit)),
  )
  assert_true(adoption.val is None && opening.operator_source is None)
  assert_eq(database_opens.val, 0)
  assert_eq(account_reads.val, 0)
  assert_eq(parent.inspect_directory("state").unwrap(), None)
  assert_eq(
    source.inspect_generation(source_file).unwrap(),
    Some(over_generation),
  )
}

///|
#cfg(target="js")
test "a saved Run Read keeps the adopted Source identity while its file is absent" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let parent = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  parent.create_directory("source").unwrap() |> ignore
  let source = local_adoption_open_child(parent, "source", custody).unwrap()
  let source_file = "source-installation.json"
  let config : Json = {
    "version": "actql-config/0.1",
    "account_config": "account.json",
    "native": {
      "check_environment": {
        "file": "environment.json",
        "evidence_bundle_cid": "environment",
      },
      "local": {
        "account_id": "operator",
        "principal": "operator",
        "connection": "cli",
        "state_parent": path,
        "state_name": "state",
        "managed_root": path,
        "sqlite_library": "/runtime/libsqlite3",
        "signature_library": "/runtime/libcrypto",
        "submission_ttl_ms": 60000,
        "journal_record_limit": 8,
        "journal_snapshot_bytes": 8388608,
        "installation_files": ["site.json", source_file],
        "source_file": source_file,
      },
    },
  }
  let config_body = @utf8.encode(config.stringify())
  let source_body = @utf8.encode(
    (
      #|{"version":"actql-config/0.1","native":{"source":{"kind":"https_site","site_file":"site.json","profile_wire":"{}"}}}
    ),
  )
  let generation = local_adoption_write(source, source_file, source_body).unwrap()
  local_adoption_write(source, "config.json", config_body).unwrap() |> ignore
  local_adoption_write(source, "site.json", b"{}").unwrap() |> ignore
  let crypto = epoch_test_crypto()
  let names = ["config.json", "site.json", source_file]
  let selected = select_native_local_configuration(
    source,
    "account.json",
    names,
    None,
    crypto,
  ).unwrap()
  let database = epoch_test_database("saved-run-source-configuration")
  defer database.close()
  database.begin_immediate().unwrap()
  for row in selected.original.rows() {
    database
    .insert(row.target.namespace_name, row.target.key, row.body)
    .unwrap()
    |> ignore
  }
  database.commit().unwrap()

  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let opening = prepare_native_local_retained_product_opening(
    path,
    4096,
    host,
    pair,
    read,
    crypto,
    0L,
    journal_open=@local_journal.open_host_journal,
    root_primitives=@node_filesystem.node_local_filesystem(),
    shared=true,
  )
  opening.acquisition.parent = Some(parent)
  opening.acquisition.source_root = Some(source)
  defer close_original_local_host(
    () => (Some(opening), None),
    () => None,
    Some(resources),
    issue => issue,
  ).unwrap()
  let observe = access => {
    opening.resources.audit_read_stage(database, crypto, queries => {
      queries.with_original_journal_snapshot(queries.access(), () => {
        opening.restore_unavailable_source(
          queries,
          selected.original.manifest_original(),
          "config.json",
          access,
        )
      })
    })
  }
  assert_true(observe(RequireSourceOriginal) is Ok(_))
  assert_true(opening.unavailable_source is None)
  source.reclaim_generation(source_file, generation).unwrap()
  guard observe(RequireSourceOriginal)
    is Err(SourceOriginalUnavailable as issue) else {
    fail("missing live Source must be a distinct authorization refusal")
  }
  assert_eq(
    issue.source_access_code("ClientConnectionDenied"),
    "LocalSourceOriginalUnavailable",
  )
  assert_eq(
    NativeLocalAdoptionIssue::Journal(AuthorizationDenied).source_access_code(
      "ClientConnectionDenied",
    ),
    "ClientConnectionDenied",
  )
  assert_true(observe(SavedRunRead) is Ok(_))
  assert_true(
    opening.authorize_source_access(RequireSourceOriginal)
    is Err(SourceOriginalUnavailable),
  )
  guard opening.unavailable_source
    is Some((retained, { profile: SiteProfile(_), })) else {
    fail("the absent file's adopted settings were unavailable")
  }
  assert_eq(retained.generation, generation)
  assert_eq(retained.body, source_body)
  let cold = select_native_local_configuration(
    source,
    "account.json",
    names,
    None,
    crypto,
    unavailable_source=Some(retained),
  ).unwrap()
  assert_eq(cold.manifest, selected.manifest)
  assert_true(cold.check_source(source) is Ok(_))
  local_adoption_write(source, source_file, source_body).unwrap() |> ignore
  assert_true(cold.check_source(source) is Err(SourceChanged))
}

///|
#cfg(target="js")
fn seed_protected_sdk_cancellation(
  capture : NativeLocalJournalCapture,
  policy : NativeLocalRunPolicyBinding,
) -> (
  NativeClientSubmissionReference,
  NativeRetainedCancellationRequest,
  String,
) {
  let (principal, connection) = policy.subjects()
  let store = policy.sdk_publication_store().unwrap()
  let scope = policy.scope
  let id = "protected-sdk-cancellation"
  let epoch = capture
    .issue_epoch_in_original_read(principal, connection, scope, 1000.0)
    .unwrap()
  let reference = prepare_native_client_submission_reference(epoch, id).unwrap()
  let (intent, preparation, request, compiled, _) = submitted_run_test_input(
    reference,
    id,
    scope~,
  ) catch {
    _ => abort("protected SDK original fixture would not prepare")
  }
  let definition = @host.issue_client_compiled_run_definition(
    compiled,
    store.namespace_id,
    id,
    "2026-10-10T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  capture
  .record_submitted_intent_in_original_read(
    principal, connection, scope, reference, intent, 1001.0,
  )
  .unwrap()
  |> ignore
  capture
  .accept_submitted_run_in_original_read(
    principal, connection, scope, reference, preparation, request, compiled, definition,
    1002.0,
  )
  .unwrap()
  |> ignore
  let publication = capture
    .combined_cancellation_publication(
      reference,
      store.store_authority_cid,
      store.namespace_id,
      store.store_record_bytes,
    )
    .unwrap()
  capture
  .bind_installed_publication_in_original_read(
    principal, connection, request, publication,
  )
  .unwrap()
  let revision = capture
  .with_original_journal_queries((host, queries) => {
    host.journal
    .retained(request, reads=Some(queries.access()))
    .map_err(issue => Journal(issue))
  })
  .unwrap()
  .unwrap().revision.to_int()
  let original = capture
    .cancel_operation_in_original_read(
      principal,
      connection,
      scope,
      request,
      store.namespace_id,
      id,
      revision,
      publication,
      None,
    )
    .unwrap()
  let lookup : NativeRetainedCancellationRequest = {
    namespace_id: store.namespace_id,
    scope,
    definition_cid: @publication.publication_contract_identity(definition),
    cancel_id: id,
    expected_revision: revision,
    attempt_id: None,
  }
  (reference, lookup, @host.client_cancellation_lookup_wire(original).unwrap())
}

///|
#cfg(target="js")
test "protected SDK adoption retains the exact Account without signing ports" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/protected"
  let filesystem = @node_filesystem.node_local_filesystem()
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"local-cli","entries":[{"entry_id":"block","outcome":"deny","principal":{"all":true},"connection":{"all":true},"resource":{"any_of":["source-free-values"]},"operation":{"any_of":["write"]},"exclusions":[]},{"entry_id":"control","outcome":"allow","principal":{"all":true},"connection":{"all":true},"resource":{"any_of":["run"]},"operation":{"any_of":["cancel","submit"]},"exclusions":[]}]}
  let original = @utf8.encode(wire)
  let other = @utf8.encode(wire.replace(old="deny", new="allow"))
  let opens = []
  let saved = Ref(None)
  for account in [b"", original, other, original] {
    let resources = open_fixed_test_read_resources()
    let (host, read, pair) = resources.originals().unwrap()
    let opening = prepare_native_local_retained_product_opening(
      path,
      4096,
      host,
      pair,
      read,
      epoch_test_crypto(),
      0L,
      journal_open=(filename, fresh, limit) => {
        opens.push(fresh)
        @local_journal.open_host_journal(filename, fresh, limit)
      },
      root_primitives=filesystem,
      shared=true,
    )
    let adoption = Ref(None)
    let journal = Ref(None)
    defer close_original_local_host(
      () => (Some(opening), adoption.val),
      () => None,
      Some(resources),
      issue => issue,
    ).unwrap()
    let result = opening.open_adopted_sdk_journal(
      filesystem.read_effective_account,
      value => adoption.val = Some(value),
      value => journal.val = Some(value),
      operator_home=parent,
      source_profile=None,
      require_mock=false,
      https=None,
      fresh_at=Some("1970-01-01T00:00:01.000Z"),
      protected_account=Some(account),
    )
    if account.is_empty() {
      assert_true(result is Err(AdoptedSdkObservation(InvalidInput)))
      assert_true(opens.is_empty())
      continue
    }
    if account == other {
      assert_true(result is Err(AdoptedSdkObservation(SourceChanged)))
      assert_true(journal.val is None)
      continue
    }
    ignore(result.unwrap())
    let selected = journal.val.unwrap()
    let (denied, read_denied, same_original, foreign_denied) = selected
      .with_original_read(_ => {
        let cancel = selected
          .bind_adopted_sdk_policy(LookupOriginalCancellation, None, None)
          .unwrap()
        let (principal, connection) = cancel.subjects()
        let (submission, lookup, expected) = match saved.val {
          Some(original) => original
          None => {
            let original = seed_protected_sdk_cancellation(selected, cancel)
            saved.val = Some(original)
            original
          }
        }
        let read_denied = selected.bind_adopted_sdk_run_policy_in_original_read()
          is Err(Journal(AuthorizationDenied)) &&
          selected.lookup_retained_sdk_run_in_original_read(
            cancel,
            lookup.namespace_id,
            lookup.scope,
            lookup.definition_cid,
          )
          is Err(Journal(AuthorizationDenied))
        let sdk = selected
          .retained_adopted_cancellation_in_original_read(lookup)
          .unwrap()
        let cli = (caller, request) => {
          selected.retained_public_cancellation_in_original_read(
            (caller, connection),
            SubmittedCancellationRun(submission, 1003.0),
            None,
            request,
          )
        }
        let same_original = sdk == expected &&
          cli(principal, lookup) is Ok(wire) &&
          wire == expected
        let foreign_denied = cli("another-principal", lookup)
          is Err(Epoch(ScopeMismatch)) &&
          selected.retained_adopted_cancellation_in_original_read({
            ..lookup,
            scope: "sha256:" + "0".repeat(64),
          })
          is Err(Epoch(ScopeMismatch))
        selected.with_current_adoption_material_in_original_read((
          host,
          material,
          _,
        ) => {
          selected
          .operation_account(host, material, {
            principal: "local-cli",
            connection: "local",
            resource: "source-free-values",
            operation: "write",
          })
          .map(outcome => (outcome, read_denied, same_original, foreign_denied))
        })
      })
      .unwrap()
      .unwrap()
    assert_true(denied is Deny(Explicit("block")))
    assert_true(read_denied)
    assert_true(same_original)
    assert_true(foreign_denied)
  }
}

///|
#cfg(target="js")
test "a retained opening borrows live contracts only from its own Host Read" {
  let resources = open_fixed_test_read_resources()
  let (host, read, pair) = resources.originals().unwrap()
  let runtime = local_runtime_empty(
    Some((host, read)),
    original_resources=Some(pair),
  )
  let assets = @host.client_local_product_assets()
  let contracts = @local.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  runtime.assets = Some(assets)
  runtime.installed_contracts = Some(contracts)
  runtime.ready = true
  let foreign_resources = open_fixed_test_read_resources()
  let (foreign_host, foreign_read, foreign_pair) = foreign_resources
    .originals()
    .unwrap()
  let foreign = prepare_native_local_retained_product_opening(
    "/unused",
    4096,
    foreign_host,
    foreign_pair,
    foreign_read,
    epoch_test_crypto(),
    0L,
    journal_open=@local_journal.open_configured_https_host_journal,
    runtime=Some(runtime),
  )
  assert_true(foreign.runtime is None)
  foreign_resources.close().unwrap()
  let opening = prepare_native_local_retained_product_opening(
    "/unused",
    4096,
    host,
    pair,
    read,
    epoch_test_crypto(),
    0L,
    journal_open=@local_journal.open_configured_https_host_journal,
    runtime=Some(runtime),
  )
  let borrowed = opening.runtime.unwrap()
  assert_true(physical_equal(borrowed.installed_assets().unwrap().1, contracts))
  runtime.close().unwrap()
  assert_true(borrowed.installed_assets() is Err(_))
  assert_true(borrowed.installed_contracts is None)
  resources.close().unwrap()
}
