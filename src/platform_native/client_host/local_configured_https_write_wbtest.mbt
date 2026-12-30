///|
#cfg(target="js")
test "configured HTTPS refuses an invalid initial Account before creating or opening a Journal" {
  let (parent, root_opening, custody) = product_staging_test_roots()
  let filesystem = @node_filesystem.node_local_filesystem()
  let root = local_adoption_open_private_root(parent, custody, root_opening~).unwrap()
  defer root.close().unwrap()
  for (name, account) in [("missing-account", b""), ("invalid-account", b"{")] {
    let path = parent + "/" + name
    let principal = "operator"
    let connection = "actql-remote-host"
    let scope = @host.client_configured_host_scope_cid(
      path,
      principal,
      None,
      None,
    )
    let resources = open_fixed_test_read_resources()
    let (host, read, pair) = resources.originals().unwrap()
    let database_opens = Ref(0)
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
    let adoption = Ref(None)
    defer close_original_local_host(
      () => (Some(opening), adoption.val),
      () => None,
      Some(resources),
      issue => issue,
    ).unwrap()
    assert_true(
      opening.open_initial_configured_https_journal(
        parent,
        name,
        principal,
        connection,
        scope,
        account,
        "1970-01-01T00:00:01.000Z",
        604800000.0,
        1000,
        67108864L,
        67108864L,
        filesystem.read_effective_account,
        selected => adoption.val = Some(selected),
      )
      is Err(AdoptionOriginal(Configuration(_))),
    )
    assert_true(adoption.val is None)
    assert_eq(database_opens.val, 0)
    assert_eq(root.inspect_directory(name).unwrap(), None)
  }
}

///|
#cfg(target="js")
test "configured HTTPS records a named write only in its authorized original Read" {
  let (parent, _, _) = product_staging_test_roots()
  let path = parent + "/configured"
  let principal = "operator"
  let connection = "actql-remote-host"
  let scope = @host.client_configured_host_scope_cid(
    path,
    principal,
    None,
    None,
  )
  let account =
    #|{"version":"actql-execution-account-config/0.1","account_id":"configured-fixture","entries":[{"entry_id":"write","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["actql-remote-host"]},"resource":{"any_of":["selected-realization"]},"operation":{"any_of":["write"]},"exclusions":[]}]}
  let delegated = @utf8.encode(account.replace(old="allow", new="delegate"))
  let account = @utf8.encode(account)
  let filesystem = @node_filesystem.node_local_filesystem()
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
    journal_open=@local_journal.open_configured_https_host_journal,
    root_primitives=filesystem,
    shared=true,
  )
  let retained = Ref(None)
  let (journal, _) = opening
    .open_initial_configured_https_journal(
      parent,
      "configured",
      principal,
      connection,
      scope,
      account,
      "1970-01-01T00:00:01.000Z",
      604800000.0,
      1000,
      67108864L,
      67108864L,
      filesystem.read_effective_account,
      adoption => retained.val = Some(adoption),
    )
    .unwrap()
  defer close_original_local_host(
    () => (Some(opening), retained.val),
    () => None,
    Some(resources),
    issue => issue,
  ).unwrap()
  assert_true(journal.accepts_configured_https_peer("remote", principal))
  assert_false(journal.accepts_configured_https_peer("remote", "other"))
  assert_false(journal.accepts_configured_https_peer("local", principal))
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    preparation_values_document() +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let current_account = Ref(Some(account))
  let (
    write,
    refused,
    did_deny_read,
    did_deny_other,
    stored,
    accepted,
    request,
    cancellation,
  ) = journal
    .with_original_read(host => {
      let did_deny_read = journal.admit_configured_https_run_read_in_original_read(
          principal, account,
        )
        is Err(RunReadDenied)
      guard journal.configured_https_write_observation(
          principal,
          "selected-realization",
          () => Some(delegated),
        )
        is Ok((_, _, _, Delegate(_))) &&
        journal.admit_configured_https_write_in_original_read(
          principal,
          () => Some(delegated),
          "selected-realization",
        )
        is Err(ConfiguredHttpsWriteDenied as delegated_issue) &&
        delegated_issue.refusal_code() == Some("ClientRunStartDenied") else {
        abort("delegated realization must not issue submission authority")
      }
      let did_deny_other = match
        journal.admit_configured_https_write_in_original_read(
          principal,
          () => Some(account),
          "another-realization",
        ) {
        Err(issue) =>
          issue.refusal_code() is Some(@authorization.ACCOUNT_NO_MATCH_CODE)
        Ok(_) => false
      }
      let (_, epoch) = journal
        .issue_configured_https_epoch_in_original_read(
          principal, account, 1000.0,
        )
        .unwrap()
      let reference = prepare_native_client_submission_reference(epoch, "write").unwrap()
      let refused = prepare_native_client_submission_reference(epoch, "refused").unwrap()
      let write = journal
        .admit_configured_https_write_in_original_read(
          principal,
          () => current_account.val,
          "selected-realization",
        )
        .unwrap()
      // Resuming a target also authenticates the original Run under the
      // installed Account. Reading that distinct object must not displace
      // the authenticated HTTPS Account bound to this same Read.
      let installed = host.session.configuration
      let selected = write.authority.configured_read_account.unwrap()
      guard !selected.belongs_to(installed) &&
        journal.evaluate_read_account(installed, {
          principal,
          connection,
          resource: "run",
          operation: "read",
        })
        is Deny(_) &&
        write.current(journal, principal, connection, scope) else {
        abort("an installed Run lookup displaced the current HTTPS Account")
      }
      let stored = journal.record_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        reference,
        intent,
        1001.0,
        https_write=Some(write),
      )
      let (_, preparation, request, unselected, _) = submitted_run_test_input(
        reference,
        "write",
        scope~,
      ) catch {
        _ => abort("configured HTTPS fixture could not prepare the original")
      }
      let result_policy = @host.client_local_product_assets().result_policy
      let compiled = @host.with_client_source_free_result_policy(
        unselected,
        "sha256:" + @sha.hex(@utf8.encode(result_policy)),
        result_policy,
        65536,
        8192,
        64,
      ).unwrap()
      let binding = journal
        .bind_configured_https_write_policy_in_original_read(write)
        .unwrap()
      let prepared = journal.prepare_run_policy_in_original_read(
        binding, reference, preparation, request, "1970-01-01T00:00:01.002Z", 1002.0,
      )
      guard prepared.map(
          NativeLocalRunPolicyPreparation::compiled_run_preparation,
        )
        is Ok(PrepareCompiledRun(retention, issued_at, valid_until)) else {
        abort("configured HTTPS write did not prepare the original lifetime")
      }
      let definition = @host.issue_client_compiled_run_definition(
        compiled, "local", "write", issued_at, valid_until,
      ).unwrap()
      let accepted = journal.accept_local_compiled_run_in_original_read(
        binding,
        reference,
        preparation,
        request,
        compiled,
        definition,
        retention,
        issued_at,
        () => 1003.0,
      )
      guard preparation.preparation is Computation(program) else {
        abort("configured HTTPS fixture did not retain its checked Program")
      }
      let retained = journal
        .retain_admitted_values_policy_in_original_read(
          principal,
          connection,
          scope,
          request,
          program,
          compiled,
          definition,
          https_write=Some(write),
        )
        .unwrap()
        .unwrap()
      guard retained.publication_policy_originals is Some(_) else {
        abort("publication policy was not retained by the original Journal")
      }
      let installation = binding.sdk_publication_store().unwrap()
      let store = open_node_publisher_test_store(
        host,
        installation.store_authority_cid,
      )
      defer store.close().unwrap() |> ignore
      journal
      .bind_original_cancellation_publication(
        principal,
        connection,
        request,
        store,
        installation.namespace_id,
        65536,
        https_write=Some(write),
      )
      .unwrap()
      let publisher = journal
        .with_current_adoption_material_in_original_read((host, _, operations) => {
          Ok(
            host.bind_run_publisher_with_operations(
              journal.crypto,
              principal,
              connection,
              request,
              definition,
              binding.run_installation_name(),
              store,
              operations~,
              capture=Some(journal),
              sdk_policy=Some(binding),
            ),
          )
        })
        .unwrap()
        .unwrap()
      guard publisher.current() else {
        abort("publisher did not retain the selected named write and Store")
      }
      guard host.prepare_publication_observation_authority(publisher)
        is Ok(observation) &&
        !observation.belongs_to_original_run_read(journal) else {
        abort("publication observation must not grant public RunRead")
      }
      current_account.val = None
      guard !publisher.current() else {
        abort("publisher accepted a withdrawn current Account")
      }
      current_account.val = Some(account)
      let source = ResidentSourceRefs(["duckdb:records"])
      guard write.authority.configured_https_source_authorization(
          source,
          journal,
          NoSourceReadGrant,
        )
        is Err(AccountDenied(_)) else {
        abort("a realization write did not authorize the Source")
      }
      current_account.val = Some(
        @utf8.encode(
          (
            #|{"version":"actql-execution-account-config/0.1","account_id":"configured-fixture","entries":[{"entry_id":"read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["actql-remote-host"]},"resource":{"any_of":["duckdb:records"]},"operation":{"any_of":["read"]},"exclusions":[]},{"entry_id":"write","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["actql-remote-host"]},"resource":{"any_of":["selected-realization"]},"operation":{"any_of":["write"]},"exclusions":[]}]}
          ),
        ),
      )
      guard write.authority.configured_https_source_authorization(
          source,
          journal,
          NoSourceReadGrant,
        )
        is Ok(_) else {
        abort("the current Account authorized both original operations")
      }
      guard !write.matches_original_read(journal, principal, connection, scope) else {
        abort("a different current Account retained the earlier write binding")
      }
      guard write.authority.configured_https_source_authorization(
          ResidentSourceRefs(["duckdb:other"]),
          journal,
          NoSourceReadGrant,
        )
        is Err(AccountDenied(_)) else {
        abort("a different Source must have its own read permission")
      }
      current_account.val = Some(
        @utf8.encode(
          (
            #|{"version":"actql-execution-account-config/0.1","account_id":"configured-fixture","entries":[{"entry_id":"read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["actql-remote-host"]},"resource":{"any_of":["duckdb:records"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
          ),
        ),
      )
      guard write.authority.configured_https_source_authorization(
          source,
          journal,
          NoSourceReadGrant,
        )
        is Err(OtherDenied) else {
        abort("a Source read did not authorize the realization")
      }
      current_account.val = Some(account)
      let revision = journal
        .with_original_journal_queries((owner, queries) => {
          owner.journal
          .retained(request, reads=Some(queries.access()))
          .map_err(issue => Journal(issue))
        })
        .unwrap()
        .unwrap().revision
      let cancellation : NativeRetainedCancellationRequest = {
        namespace_id: installation.namespace_id,
        scope,
        definition_cid: @publication.publication_contract_identity(definition),
        cancel_id: "https-cancel",
        attempt_id: Some("https-cancel-attempt"),
        expected_revision: revision.to_int(),
      }
      (
        write, refused, did_deny_read, did_deny_other, stored, accepted, request,
        cancellation,
      )
    })
    .unwrap()
  assert_true(journal.configured_decisions is None)
  assert_true(did_deny_read)
  assert_true(did_deny_other)
  let stored = stored.unwrap()
  assert_true(native_local_submission_record_phase(stored) is AwaitingAdmission)
  assert_eq(native_client_submitted_intent_revision(stored), 0L)
  assert_true(accepted is Ok(AcceptedCompiledRun(_)))
  let (stale, absent) = journal
    .with_original_read(_ => {
      let stale = journal.record_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        refused,
        intent,
        1004.0,
        https_write=Some(write),
      )
      let absent = journal
        .with_original_journal_queries((owner, queries) => {
          Ok(
            owner.journal.retained_submission(
              refused,
              reads=Some(queries.access()),
            ),
          )
        })
        .unwrap()
      (stale, absent)
    })
    .unwrap()
  assert_true(stale is Err(Journal(AuthorizationDenied)))
  let remains_current = journal
    .with_original_read(host => {
      write.authority.current_for(host.journal, request)
    })
    .unwrap()
  assert_true(remains_current)
  journal
  .with_original_read(_ => {
    let recovery_account = Ref(account)
    let recovery_write = journal
      .admit_configured_https_write_in_original_read(
        principal,
        () => Some(recovery_account.val),
        "selected-realization",
      )
      .unwrap()
    guard journal.lookup_submitted_intent_in_original_read(
        principal,
        connection,
        scope,
        stored.reference,
        1004.0,
        https_write=Some(recovery_write),
      )
      is Ok(Submitted(original)) &&
      original.unstarted_run_replay else {
      abort("configured HTTPS fixture must retain the unstarted Run")
    }
    guard journal.resume_retained_submission_in_original_read(
        original,
        scope,
        principal,
        connection,
        https_write=Some(recovery_write),
      )
      is Err(_) else {
      abort("a realization write did not authorize recovery of the Run")
    }
    let read_account =
      #|{"version":"actql-execution-account-config/0.1","account_id":"configured-fixture","entries":[{"entry_id":"read","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["actql-remote-host"]},"resource":{"any_of":["run"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    recovery_account.val = @utf8.encode(read_account)
    guard journal.resume_retained_submission_in_original_read(
        original,
        scope,
        principal,
        connection,
        https_write=Some(recovery_write),
      )
      is Ok(true) else {
      abort("the current Account authorized recovery of the original Run")
    }
  })
  .unwrap()
  current_account.val = Some(
    @utf8.encode(
      (
        #|{"version":"actql-execution-account-config/0.1","account_id":"configured-fixture","entries":[]}
      ),
    ),
  )
  let revoked = journal
    .with_original_read(host => {
      write.authority.current_for(host.journal, request)
    })
    .unwrap()
  assert_false(revoked)
  assert_true(absent is Ok(None))
  let cancel_account = @utf8.encode(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"configured-fixture","entries":[{"entry_id":"cancel","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["actql-remote-host"]},"resource":{"any_of":["run"]},"operation":{"any_of":["cancel"]},"exclusions":[]}]}
    ),
  )
  let cancel = (who, read_account, selection) => {
    journal
    .with_original_read(_ => {
      journal.retained_configured_https_cancellation_in_original_read(
        who, read_account, selection,
      )
    })
    .unwrap()
  }
  assert_true(
    cancel(principal, () => Some(account), cancellation)
    is Err(Journal(AuthorizationDenied)),
  )
  assert_true(
    cancel("foreign", () => Some(cancel_account), cancellation)
    is Err(Journal(AuthorizationDenied)),
  )
  let selected = Ref(true)
  let changed = cancel(
    principal,
    () => {
      if selected.val {
        selected.val = false
        Some(cancel_account)
      } else {
        Some(account)
      }
    },
    cancellation,
  )
  let refused = @json.parse(changed.unwrap())
  guard refused is Object(fields) else {
    abort("missing authorization refusal")
  }
  assert_eq(fields.get("kind"), Some(Json::string("refused")))
  assert_eq(fields.get("reason"), Some(Json::string("authorization")))
  let lookup = { ..cancellation, attempt_id: None, }
  let unseen = @json.parse(
    cancel(principal, () => Some(cancel_account), lookup).unwrap(),
  )
  guard unseen is Object(fields) else { abort("missing cancellation lookup") }
  assert_eq(fields.get("kind"), Some(Json::string("unknown")))
  let recorded = @json.parse(
    cancel(principal, () => Some(cancel_account), cancellation).unwrap(),
  )
  guard recorded is Object(fields) else {
    abort("missing recorded cancellation")
  }
  assert_eq(fields.get("kind"), Some(Json::string("accepted")))
  let restored = @json.parse(
    cancel(principal, () => Some(cancel_account), lookup).unwrap(),
  )
  guard restored is Object(fields) else {
    abort("missing recorded cancellation lookup")
  }
  assert_eq(fields.get("kind"), Some(Json::string("found")))
  assert_true(
    cancel(principal, () => Some(account), lookup)
    is Err(Journal(AuthorizationDenied)),
  )
}

///|
#cfg(target="js")
test "configured Effect Reviewer keeps original owner and delegation under the current Account" {
  for actor in ["operator", "reviewer"] {
    let (path, root_opening, custody) = product_staging_test_roots()
    let (_, _, prepared) = source_policy_preparation()
    let root = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
    let account = @utf8.encode(
      (
        #|{"version":"actql-execution-account-config/0.1","account_id":"operator","entries":[{"entry_id":"owner","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["resolve"]},"exclusions":[]},{"entry_id":"reviewer","outcome":"allow","principal":{"any_of":["reviewer"]},"connection":{"any_of":["cli"]},"resource":{"any_of":["run"]},"operation":{"any_of":["resolve"]},"exclusions":[]}]}
      ),
    )
    let revoked = b"{\"version\":\"actql-execution-account-config/0.1\",\"account_id\":\"operator\",\"entries\":[]}"
    let reviewer_text = local_reviewer_selection_wire.replace(
      old="\"operator\"",
      new="\"" + actor + "\"",
    )
    let public_key = admit_native_local_effect_reviewer_selection(reviewer_text).unwrap().public_key_pem
    let reviewer_wire = @utf8.encode(reviewer_text)
    let host_wire = @utf8.encode(
      (
        #|{"version":"actql-host/0.1","signers":{"approved":{"principal":"ACTOR","key_id":"release-approver-2026","private_key":"./private.pem","public_key":"./public.pem","checkpoint_kinds":["effect_set"]}}}
      ).replace(old="ACTOR", new=actor),
    )
    for
      (name, wire) in [
        ("account.json", account),
        ("host.json", host_wire),
        ("public.pem", @utf8.encode(public_key)),
        ("reviewer.json", reviewer_wire),
      ] {
      local_adoption_write(root, name, wire).unwrap() |> ignore
    }
    root.close().unwrap()
    let crypto = epoch_test_crypto()
    defer crypto.close_checked().unwrap()
    let (capture, close) = open_fixed_account_test_journal(
      path,
      "account.json",
      crypto,
      root_opening,
      configuration_files=["host.json", "public.pem", "reviewer.json"],
      journal_open=@local_journal.open_configured_https_host_journal,
    )
    defer close()
    let original = capture.original_resources.unwrap()
    let opening = prepare_native_local_retained_product_opening(
      path,
      4096,
      original.host,
      original.pair,
      original.read,
      crypto,
      0L,
      journal_open=@local_journal.open_configured_https_host_journal,
      shared=true,
    )
    let owner = capture.original_host().unwrap()
    let settings = {
      ..admit_native_local_operator_settings(
        native_local_operator_settings_cursor(
          None,
          source_authority_operator_fixture(),
        ),
      ),
      reviewer_file: Some("reviewer.json"),
    }
    let selected = (settings, "environment.json", "evidence.json")
    opening.operator_settings = Some(selected)
    // Mount the routing context around the real adopted files, Account and Read.
    capture.opening = JournalAcquired({
      ..owner,
      session: {
        ..owner.session,
        retained_product: Some(opening),
        operator_settings: Some(selected),
        settings: {
          ..owner.session.settings,
          execution_site_host: Ok(
            Some(
              admit_native_local_public_host_configuration(host_wire).unwrap(),
            ),
          ),
        },
      },
    })
    defer {
      capture.opening = JournalAcquired(owner)
    }
    let verify = fn() raise {
      let scope = capture
        .bind_configured_https_operator_in_original_read(
          "operator", "cli", account,
        )
        .unwrap()
      let current_account = Ref(account)
      let current = subject => {
        if subject == actor {
          Some(current_account.val)
        } else {
          None
        }
      }
      let request = @host.prepare_client_request_identity(
        prepared,
        scope,
        "presented-effect-reviewer",
        @host.source_free_caller_input_intent_cid(),
      ).unwrap()
      let origin = ConfiguredHttpsCheckpointAnswer(actor, current, "fixture")
      let presented = () => {
        capture.select_presented_effect_reviewer(
          origin,
          "operator",
          "cli",
          @checkpoint.EffectSet,
          request,
        )
      }
      guard presented() is Ok(RegisteredEffectProofReviewer(first)) else {
        fail("the configured presenter must select the registered Reviewer")
      }
      let installed = capture
        .configured_effect_answer_reviewer(actor, current, scope)
        .unwrap()
      assert_true(first.reviewer == installed.reviewer)
      assert_true(first.effect_answer_kind_current(@checkpoint.EffectSet))
      assert_eq(installed.reviewer.principal, actor)
      assert_eq(installed.reviewer.key_id, "release-approver-2026")
      assert_eq(
        capture.accepts_configured_https_effect_resolver("remote", actor),
        actor != "operator",
      )
      assert_false(
        capture.accepts_configured_https_effect_resolver("remote", "operator"),
      )
      assert_true(
        capture.configured_effect_answer_reviewer("other", current, scope)
        is Err(Journal(AuthorizationDenied)),
      )
      assert_true(
        capture.configured_effect_answer_reviewer(
          actor,
          current,
          scope + "-foreign",
        )
        is Err(Journal(AuthorizationDenied)),
      )
      current_account.val = revoked
      assert_false(first.current())
      assert_false(installed.current())
      assert_true(
        presented()
        is Err(SavedResolutionOriginal(Journal(AuthorizationDenied))),
      )
      assert_true(
        capture.configured_effect_answer_reviewer(actor, current, scope)
        is Err(Journal(AuthorizationDenied)),
      )
      current_account.val = account
      assert_true(installed.current())
      guard presented() is Ok(RegisteredEffectProofReviewer(replayed)) else {
        fail("the same presenter must recover its registered Reviewer")
      }
      assert_true(replayed.reviewer == installed.reviewer)
    }
    capture
    .with_original_read(_ => Ok(verify()) catch { error => Err(error) })
    .unwrap()
    .unwrap()
  }
}
