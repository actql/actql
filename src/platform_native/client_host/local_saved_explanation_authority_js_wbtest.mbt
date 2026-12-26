///|
#cfg(target="js")
test "saved explanation binds the current RunRead to exactly one original Read" {
  let (_, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let principal = "operator"
  let connection = "actql-remote-host"
  let account = @utf8.encode(wire)
  let (_, epoch) = capture
    .with_original_read(_ => {
      capture
      .issue_configured_https_epoch_in_original_read(principal, account, 1000.0)
      .unwrap()
    })
    .unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "saved-explanation",
  ).unwrap()
  let (intent, _, request, compiled, definition) = submitted_run_test_input(
    reference,
    "saved-explanation",
    scope~,
  )
  let namespace_id = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  capture
  .with_original_read(_ => {
    let write = capture
      .admit_configured_https_write_in_original_read(
        principal,
        () => Some(account),
        "selected-realization",
      )
      .unwrap()
    capture
    .record_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      reference,
      intent,
      1001.0,
      https_write=Some(write),
      preparing_attempt=Some(("local", "saved-explanation")),
    )
    .unwrap()
    |> ignore
    capture
    .with_original_journal_queries((host, queries) => {
      host.journal
      .accept_original_submitted_run(
        host.epoch,
        reference,
        @host.client_submitted_intent_cid(intent),
        request,
        definition,
        scope,
        true,
        request_observed_at=Some(1002.0),
        run_observation_originals=Some(
          @host.capture_client_run_observation_originals(compiled, definition).unwrap(),
        ),
        current_fence=Some(() => {
          write.current(capture, principal, connection, scope)
        }),
        operations=queries.operation_access(),
      )
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    })
    .unwrap()
    |> ignore
  })
  .unwrap()
  let select = current => {
    capture.select_configured_https_saved_run_in_original_read(
      principal, current, namespace_id, scope, definition_cid,
    )
  }
  let limits = (65536, 10000, 64)
  let observe = (authority, selected, context) => {
    capture.saved_run_explanation_in_original_read(
      authority, selected, limits, context,
    )
  }
  let (original, selected, revision, first) = capture
    .with_original_read(_ => {
      let (authority, selected, revision) = select(account).unwrap()
      (
        authority,
        selected,
        revision,
        observe(authority, selected, false).unwrap(),
      )
    })
    .unwrap()
  guard @json.parse(first) is Object(answer) else {
    fail("missing Run explanation")
  }
  assert_eq(answer["run_ref"], {
    "namespaceId": Json::string(namespace_id),
    "authorityScopeCid": Json::string(scope),
    "runDefinitionCid": Json::string(definition_cid),
  })
  assert_eq(answer["explanation"], {
    "state": "not_projected",
    "reason": "not_retained",
  })
  let withdrawn = @utf8.encode(
    wire.replace(
      old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
      new="\"entry_id\":\"read-run\",\"outcome\":\"deny\"",
    ),
  )
  @authorization.admit_account_configuration_json(@utf8.decode(withdrawn)).unwrap()
  |> ignore
  let (refused, stale, stale_context) = capture
    .with_original_read(_ => {
      (
        select(withdrawn),
        observe(original, selected, false),
        observe(original, selected, true),
      )
    })
    .unwrap()
  assert_true(refused is Err(Journal(AuthorizationDenied)))
  assert_true(stale is Err(Journal(AuthorizationDenied)))
  assert_true(stale_context is Err(Journal(AuthorizationDenied)))
  let other = @host.issue_client_compiled_run_definition(
    compiled, namespace_id, "other-run", "1970-01-01T00:00:01.003Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let delegated = @utf8.encode(
    wire.replace(
      old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
      new="\"entry_id\":\"read-run\",\"outcome\":\"delegate\"",
    ),
  )
  let settings = row_source_policy_settings(
    "connector://fixture/main/r#v", "source-reader",
  )
  let settings = {
    ..settings,
    account_id: "fixture",
    read_answering_authorities: ["read-reviewer"],
  }
  let saved = capture.session.operator_settings
  let current = Ref(delegated)
  let original_resources = capture.original_resources.unwrap()
  let retained_before = original_resources.metadata_retained()
  let prepare = (metadata : NativeLocalReadMetadata?) => {
    capture
    .with_original_read(
      _ => {
        capture.prepare_read_transfer_in_original_read(
          definition_cid,
          Some(scope),
          None,
          Some((principal, () => Some(current.val))),
        )
      },
      retained_metadata?=metadata,
    )
    .unwrap()
    .unwrap()
  }
  assert_true(prepare(None) is None)
  capture.session.operator_settings = Some(
    (settings, "environment.json", "evidence.json"),
  )
  let reads = Ref(0)
  for
    scenario in [
      "deny", "untrusted", "changed", "restored", "withdrawn", "permit",
    ] {
    current.val = delegated
    let metadata = capture.lend_original_read_metadata().unwrap()
    defer ignore(capture.return_original_read_metadata(metadata))
    let read = prepare(Some(metadata)).unwrap()
    assert_true(original_resources.metadata_retained() > retained_before)
    let request = read.pending().unwrap()
    assert_false(capture.original_read_is_entered())
    let subject = request.subject()
    assert_true(subject.boundary is Transfer)
    assert_eq(subject.tuple.resource, "run")
    assert_eq(request.answering_authorities(), ["read-reviewer"])
    let binding : @authorization.AnswerBinding = {
      subject,
      authority: "read-reviewer",
    }
    let answer : @authorization.HostAnswer = match scenario {
      "deny" => Reject(binding)
      "untrusted" => Permit({ ..binding, authority: "source-reader", }, [])
      "changed" => {
        current.val = account
        Permit(binding, [])
      }
      "restored" => {
        assert_true(
          capture.with_original_read(_ => select(withdrawn)).unwrap()
          is Err(Journal(AuthorizationDenied)),
        )
        Permit(binding, [])
      }
      "withdrawn" => {
        capture.session.operator_settings = Some(
          (
            { ..settings, read_answering_authorities: ["another"], },
            "environment.json",
            "evidence.json",
          ),
        )
        Permit(binding, [])
      }
      _ => Permit(binding, [])
    }
    let received = capture
      .with_original_read(_ => read.receive_in_original_read(capture, answer))
      .unwrap()
    capture.session.operator_settings = Some(
      (settings, "environment.json", "evidence.json"),
    )
    let lookup = () => {
      capture.with_original_read(
        _ => {
          reads.val += 1
          let (authorized, run, _) = select(current.val).unwrap()
          observe(authorized, run, false)
        },
        transfer=Some(read),
      )
    }
    if scenario != "permit" {
      assert_true(received is Err(Journal(AuthorizationDenied)))
      assert_true(lookup() is Err(Journal(AuthorizationDenied)))
      assert_eq(reads.val, 0)
      continue
    }
    received.unwrap()
    assert_true(read.pending() is None)
    for _ in 0..<2 {
      assert_eq(lookup().unwrap().unwrap(), first)
    }
    current.val = withdrawn
    assert_true(lookup() is Err(Journal(AuthorizationDenied)))
    assert_eq(reads.val, 2)
    assert_true(
      capture.with_original_read(_ => select(delegated)).unwrap()
      is Err(Journal(AuthorizationDenied)),
    )
  }
  assert_eq(original_resources.metadata_retained(), retained_before)
  capture.session.operator_settings = saved
  let (again, foreign, retained) = capture
    .with_original_read(_ => {
      let (authority, current, _) = select(account).unwrap()
      let foreign = observe(authority, { ..current, definition: other, }, false)
      let again = observe(authority, current, false).unwrap()
      let retained = capture
        .with_original_journal_queries((host, queries) => {
          host.journal
          .retained(request, reads=Some(queries.access()))
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        })
        .unwrap()
        .unwrap()
      (again, foreign, retained)
    })
    .unwrap()
  assert_eq(again, first)
  assert_eq(retained.revision, revision)
  assert_true(foreign is Err(Journal(ForeignRun)))
  assert_false(retained.dispatch_reserved)
  assert_false(retained.physical_start_claimed)
}

///|
#cfg(target="js")
test "a delegated HTTPS Result grants only its own name and original Run" {
  let (_, _, prepared) = source_policy_preparation()
  let peer = "operator"
  let connection = "actql-remote-host"
  let (capture, close, scope, wire) = open_source_policy_https_test(
    prepared,
    read=Some((connection, "result/main")),
  )
  defer close()
  let account = @utf8.encode(
    wire.replace(
      old="\"entry_id\":\"read-run\",\"outcome\":\"allow\"",
      new="\"entry_id\":\"read-run\",\"outcome\":\"deny\"",
    ),
  )
  let settings = row_source_policy_settings("result/main", "source-reader")
  capture.session.operator_settings = Some(
    (
      {
        ..settings,
        account_id: "fixture",
        read_answering_authorities: ["reader"],
      },
      "environment.json",
      "evidence.json",
    ),
  )
  let definition = "sha256:" + "a".repeat(64)
  let http = Some((peer, () => Some(account)))
  let select = name => {
    capture.admit_configured_https_result_read_in_original_read(
      peer, account, name,
    )
  }
  let read = capture
    .with_original_read(_ => {
      capture.prepare_read_transfer_in_original_read(
        definition,
        Some(scope),
        Some("main"),
        http,
      )
    })
    .unwrap()
    .unwrap()
    .unwrap()
  let subject = read.pending().unwrap().subject()
  assert_eq(subject.tuple.resource, "result/main")
  assert_eq(subject.subject_cid, definition)
  let permit = @authorization.Permit({ subject, authority: "reader", }, [])
  capture
  .with_original_read(_ => read.receive_in_original_read(capture, permit))
  .unwrap()
  .unwrap()
  let (named, other, run, request) = capture
    .with_original_read(
      _ => {
        (
          select("main"),
          select("other"),
          capture.admit_configured_https_run_read_in_original_read(
            peer, account,
          ),
          capture.lookup_installed_request_in_original_read(
            definition,
            Some((peer, account)),
          ),
        )
      },
      transfer=Some(read),
    )
    .unwrap()
  assert_true(named is Ok(_))
  assert_true(other is Err(RunReadDenied))
  assert_true(run is Err(RunReadDenied))
  assert_true(request is Err(Journal(AuthorizationDenied)))
  assert_true(
    capture.with_original_read(_ => select("main")).unwrap()
    is Err(RunReadDenied),
  )
}
