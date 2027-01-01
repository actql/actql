///|
#cfg(target="js")
fn save_observed_run_fixture(
  capture : NativeLocalJournalCapture,
  scope : String,
  account : Bytes,
) -> (
  NativeClientSubmissionReference,
  @host.ClientSubmittedIntent,
  @host.ClientRequestIdentity,
  @host.ClientCompiledRun,
  @publication.PublicationContract,
) raise {
  let principal = "operator"
  let connection = "actql-remote-host"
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
  (reference, intent, request, compiled, definition)
}

///|
#cfg(target="js")
test "saved explanation binds the current RunRead to exactly one original Read" {
  let (_, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let account = @utf8.encode(wire)
  let (_, _, request, compiled, definition) = save_observed_run_fixture(
    capture, scope, account,
  )
  let principal = "operator"
  let namespace_id = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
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

///|
#cfg(target="js")
fn saved_journal_decoder_execution_boundary(
  submission : Bool,
  shortage : Int64,
) -> Unit raise {
  let (_, _, prepared) = source_policy_preparation()
  let (capture, close, scope, wire) = open_source_policy_https_test(prepared)
  defer close()
  let (reference, intent, request, _, definition) = save_observed_run_fixture(
    capture,
    scope,
    @utf8.encode(wire),
  )
  let policy_limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let (budget, limits) = @arena.installed_local_read_budget(
    policy_limits,
    8L * 1048576L,
  )
  let available = limits.execution_bytes -
    budget.bootstrap_execution -
    budget.workspace_execution -
    budget.read_execution
  let original = capture.original_resources.unwrap()
  let before = original.metadata_retained()
  let earlier = capture.lend_original_read_metadata().unwrap()
  let selected = capture.lend_original_read_metadata().unwrap()
  assert_true(
    capture
    .with_original_read(
      _ => capture.fund_saved_result_read_metadata(120L, 120L),
      retained_metadata=earlier,
    )
    .unwrap(),
  )
  let prefix = original.metadata_retained()
  assert_eq(prefix, before + 120L)
  let reached = Ref(0)
  let handed_off = Ref(0)
  let pressure_returned = Ref(false)
  let observed = Ref(None)
  let result = capture.with_original_read(
    _ => {
      observed.val = Some(
        capture.with_original_journal_queries((host, queries) => {
          let reads = queries.access()
          let version = reads.database.read_data_version().unwrap()
          let admit = (quote, construct) => {
            reached.val += 1
            let pressure = original.lend_metadata()
            original.metadata_read = Some(pressure)
            queries
            .fund_read_metadata(
              available - original.metadata_retained() - quote + shortage,
              0L,
            )
            .unwrap()
            original.metadata_read = Some(selected)
            let outcome = construct()
            pressure_returned.val = original.return_metadata(pressure)
            outcome
          }
          let restored = if submission {
            let reads = {
              ..reads,
              before_submitted_decode: Some(stage => {
                if stage is @host.SubmittedJournalIntent(_, _, _, _) {
                  return admit(
                    journal_submitted_decode_working(stage).unwrap().1,
                    () => queries.prepare_submitted_decode(stage),
                  )
                }
                if stage is @host.SubmittedJournalRetained(_, _, _, _) {
                  handed_off.val += 1
                }
                queries.prepare_submitted_decode(stage)
              }),
            }
            let run = Ref(None)
            host.journal
            .read_saved_submission_snapshot(reference, Some(reads), run)
            .map(snapshot => {
              snapshot is Some(saved) &&
              @host.client_saved_submission_record(saved).intent == intent &&
              @host.client_saved_submission_record(saved).reference.wire ==
              reference.wire &&
              run.val is Some(record) &&
              @host.client_request_scope_cid(record.request) ==
              @host.client_request_scope_cid(request) &&
              !(record.dispatch_reserved || record.physical_start_claimed)
            })
          } else {
            let reads = {
              ..reads,
              run_read_ownership: Standalone,
              before_run_decode: Some(stage => {
                if stage is @host.RunJournalDefinition(_, _, _, _, _) {
                  return admit(journal_run_decode_working(stage).unwrap().1, () => {
                    queries.prepare_run_decode(stage)
                  })
                }
                if stage is @host.RunJournalRetained(_, _, _, _) {
                  handed_off.val += 1
                }
                queries.prepare_run_decode(stage)
              }),
            }
            host.journal
            .retained(request, reads=Some(reads))
            .map(restored => {
              restored is Some(record) &&
              @publication.publication_contract_identity(record.definition) ==
              @publication.publication_contract_identity(definition) &&
              !(record.dispatch_reserved || record.physical_start_claimed)
            })
          }
          restored
          .map(same => {
            same &&
            reads.database.read_data_version() is Ok(current) &&
            current == version
          })
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        }),
      )
    },
    retained_metadata=selected,
  )
  assert_eq(reached.val, 1)
  assert_true(pressure_returned.val)
  if shortage == 0L {
    result.unwrap()
    assert_true(observed.val is Some(Ok(true)))
    assert_eq(handed_off.val, 1)
  } else {
    assert_true(
      result
      is Err(
        OriginalResources(
          @arena.Read(
            @arena.Domain(Accounting(Resource(ExecutionLimit)))
            | @arena.Read(Resource(ExecutionLimit)),
          ),
        ),
      ),
    )
    assert_eq(handed_off.val, 0)
  }
  assert_true(capture.return_original_read_metadata(selected))
  assert_eq(original.metadata_retained(), prefix)
  assert_true(capture.return_original_read_metadata(earlier))
  assert_eq(original.metadata_retained(), before)
}

///|
#cfg(target="js")
test "saved Run Definition uses exact execution and refuses one byte short before handoff" {
  saved_journal_decoder_execution_boundary(false, 0L)
  saved_journal_decoder_execution_boundary(false, 1L)
}

///|
#cfg(target="js")
test "saved Submission Intent uses exact execution and refuses one byte short before handoff" {
  saved_journal_decoder_execution_boundary(true, 0L)
  saved_journal_decoder_execution_boundary(true, 1L)
}
