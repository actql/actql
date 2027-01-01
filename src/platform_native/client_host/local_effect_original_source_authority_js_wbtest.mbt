///|
#cfg(target="js")
fn installed_effect_source_authority_run(
  capture : NativeLocalJournalCapture,
  scope : String,
) -> (@host.ClientRequestIdentity, NativeClientRunRecord) raise {
  let host = capture.original_host().unwrap()
  let authority = host.epoch_authority().unwrap()
  let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
  let reference = prepare_native_client_submission_reference(
    epoch, "original-submit",
  ).unwrap()
  let intent = @host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    native_client_effect_fixture_document +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = native_client_effect_fixture_preparation(intent)
  let (request, allowed, definition) = native_client_effect_fixture_run(
    preparation,
    reference,
    "original-effect",
    scope~,
  )
  let journal = host.run_journal().unwrap()
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  // Trusted fixture setup retains the original Run even for later authority
  // denial; the production acquisition entry still rechecks the real Host.
  journal
  .accept_submitted_effect_run(
    authority, reference, preparation, request, allowed, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  guard journal.lookup(request, true) is Ok(Retained(record)) else {
    abort("missing original Effect Run")
  }
  (request, record)
}

///|
#cfg(target="js")
test "installed Effect start and Source read check independent grants in the original Read" {
  let source = "connector://crm/main/r#v"
  for
    (submit, read) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ] {
    let (capture, release) = fixed_submit_account_journal(
      local_source_authority_test_account(submit, read),
    )
    defer release()
    let host = capture.original_host().unwrap()
    let scope = capture
      .with_original_read(_ => {
        capture.authority_scope_cid_in_original_read("operator", "cli").unwrap()
      })
      .unwrap()
    let (request, original) = installed_effect_source_authority_run(
      capture, scope,
    )
    let retained = Ref(0)
    let claim = (principal, connection) => {
      capture
      .with_original_read(_ => {
        capture.claim_effect_start_in_original_read(
          request,
          principal,
          connection,
          () => true,
          _ => retained.val += 1,
          NoPendingSourceInventory,
        )
      })
      .unwrap()
    }
    assert_true(claim("other", "cli") is Ok(Err(AuthorizationDenied)))
    assert_true(claim("operator", "other") is Ok(Err(AuthorizationDenied)))
    assert_eq(retained.val, 0)
    guard host.journal.lookup(request, true) is Ok(Retained(untouched)) else {
      fail("missing Effect Run after foreign claims")
    }
    assert_eq(untouched.revision, original.revision)
    assert_false(untouched.dispatch_reserved)
    assert_false(untouched.physical_start_claimed)
    assert_true(untouched.checkpoint is None)
    let start = claim("operator", "cli")
    guard host.journal.lookup(request, true) is Ok(Retained(before_source)) else {
      fail("missing Effect Run after claim")
    }
    if !submit {
      assert_true(start is Ok(Err(AuthorizationDenied)))
      assert_eq(retained.val, 0)
      assert_eq(before_source.revision, original.revision)
      assert_false(before_source.dispatch_reserved)
      assert_false(before_source.physical_start_claimed)
      assert_true(before_source.checkpoint is None)
      continue
    }
    let first = start.unwrap().unwrap()
    assert_eq(retained.val, 1)
    assert_true(before_source.physical_start_claimed)
    let require_source = (connection, resource) => {
      capture
      .with_original_read(_ => {
        capture.require_effect_source_in_original_read(
          first,
          request,
          "operator",
          "cli",
          connection,
          resource,
          () => true,
        )
      })
      .unwrap()
    }
    assert_true(require_source("other", source) is Ok(Err(AuthorizationDenied)))
    assert_true(
      require_source("cli", "connector://crm/main/other#v")
      is Ok(Err(AuthorizationDenied)),
    )
    let source_authority = require_source("cli", source)
    if read {
      assert_true(source_authority is Ok(Ok(_)))
    } else {
      assert_true(source_authority is Ok(Err(AuthorizationDenied)))
    }
    guard host.journal.lookup(request, true) is Ok(Retained(after_source)) else {
      fail("missing Effect Run after Source authorization")
    }
    assert_eq(after_source.revision, before_source.revision)
    assert_true(after_source.checkpoint is None)
    remove_local_source_authority_test_adoption(host)
    assert_true(host.check_binding() is Err(CustodyLost))
    let lost = capture.with_original_read(_ => {
      capture.require_effect_source_in_original_read(
        first,
        request,
        "operator",
        "cli",
        "cli",
        source,
        () => true,
      )
    })
    assert_true(lost is Err(CustodyLost))
    assert_true(
      host.database.read("client_local_adoption", "adoption")
      is Err(@sqlite.NotFound),
    )
  }
}
