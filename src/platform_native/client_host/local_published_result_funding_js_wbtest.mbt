///|
#cfg(target="js")
async test "published Values is selected before its first Result delivery" {
  with_published_values_for_read_test((
    capture,
    store,
    operation,
    policy,
    reference,
  ) => {
    verify_published_values_first_result_read(
      capture, store, operation, policy, reference,
    )
  })
}

///|
#cfg(target="js")
async test "a published Run cannot borrow another Run's business Store for status" {
  with_published_values_for_read_test((
    capture,
    store,
    operation,
    policy,
    reference,
  ) => {
    let namespace_id = policy.sdk_store.unwrap().namespace_id
    let (principal, connection) = policy.subjects()
    let now = @env.now().reinterpret_as_int64()
    let run = capture
      .with_original_read(_ => {
        capture.lookup_submitted_run_original_by_reference_in_original_read(
          principal,
          connection,
          policy.scope,
          reference,
        )
      })
      .unwrap()
      .unwrap()
      .unwrap()
    let definition = @publication.publication_contract_identity(
      run.definition(),
    )
    let sibling = "sha256:" + @sha.hex(b"sibling-model")
    let ((same, different, wrong_scope, wrong_namespace, refusal), _) = operation.with_original_run_control(
      namespace_id,
      policy.scope,
      sibling,
      () => {
        let refusal = capture.with_original_read(_ => {
          let authority = capture
            .admit_run_read_in_original_read(principal, connection)
            .unwrap()
          capture.observe_status_original_in_original_read(
            authority, run, store, namespace_id, operation, now,
          )
        })
        (
          operation.status_store_loan(namespace_id, policy.scope, sibling),
          operation.status_store_loan(namespace_id, policy.scope, definition),
          operation.status_store_loan(namespace_id, "foreign-scope", sibling),
          operation.status_store_loan(
            "foreign-namespace",
            policy.scope,
            sibling,
          ),
          refusal,
        )
      },
    )
    assert_true(same is StatusStoreReadable)
    assert_true(different is StatusStoreAwaitingReturn)
    assert_true(wrong_scope is StatusStoreAwaitingReturn)
    assert_true(wrong_namespace is StatusStoreAwaitingReturn)
    assert_true(refusal is Ok(Err(StatusForeignOriginal)))
    // ACK for the borrowed control does not turn its business Store into a
    // general observation Store. The caller must select a new physical Read.
    assert_true(
      operation.status_store_loan(namespace_id, policy.scope, definition)
      is StatusStoreAwaitingReturn,
    )
  })
}

///|
#cfg(target="js")
async test "Source receipt Write borrows the same original Read before and after transport return" {
  with_published_values_for_read_test((capture, _, operation, _, _) => {
    let writes = Ref(0)
    let write = () => {
      operation.with_original_source_receipt_read(current => {
        guard physical_equal(current, capture) else {
          return Err(Journal(ForeignRun))
        }
        current.with_borrowed_journal_in_original_read(
          () => Err(Journal(ForeignRun)),
          (host, _, operations, _) => {
            host.journal
            .transaction_with_reads(
              () => {
                writes.val += 1
                Ok(())
              },
              reads=Some(operations.reads),
            )
            .map_err(issue => Journal(issue))
          },
        )
      })
    }
    assert_true(
      write()
      is Err(
        OriginalOperation(OriginalOperation(None, StoreOperationUnavailable)),
      ),
    )
    assert_eq(writes.val, 0)
    let (restored_business, borrowed_after_return, pending) = capture
      .with_original_read(_ => {
        operation.enter_business_from_original_read().unwrap()
        write().unwrap()
        let restored_business = operation.receiver.borrowed_read
        operation.return_business_to_original_read().unwrap()
        write().unwrap()
        (
          restored_business,
          operation.receiver.borrowed_read,
          operation.pending_scope().unwrap(),
        )
      })
      .unwrap()
    assert_true(restored_business)
    assert_false(borrowed_after_return)
    assert_false(pending)
    assert_eq(writes.val, 2)
  })
}

///|
#cfg(target="js")
async test "carrier cleanup returns the original Store stage before resuming child cleanup" {
  let refuse_return = Ref(false)
  let refused_returns = Ref(0)
  with_published_values_for_read_test(
    refuse_unlink=name => {
      if refuse_return.val && name.has_suffix("/output-graph") {
        refused_returns.val += 1
        true
      } else {
        false
      }
    },
    (capture, store, operation, policy, reference) => {
      let (principal, connection) = policy.subjects()
      let run = capture
        .with_original_read(_ => {
          capture.lookup_submitted_run_original_by_reference_in_original_read(
            principal,
            connection,
            policy.scope,
            reference,
          )
        })
        .unwrap()
        .unwrap()
        .unwrap()
      let snapshots = NativeLocalCarrierSnapshots::new(store, run.definition())
      let stage = store
        .prepare_carrier_snapshot_stage(run.definition(), 0, 64)
        .unwrap()
      let body = b"original carrier"
      capture
      .with_original_read(_ => {
        operation.enter_business_from_original_read().unwrap()
        stage.open().unwrap()
        stage.append(body).unwrap()
        stage.seal("sha256:" + @sha.hex(body), body.length()).unwrap()
        operation.return_business_to_original_read().unwrap()
      })
      .unwrap()
      snapshots.pending[0] = stage
      let resources = capture.original_resources.unwrap()
      guard operation.receiver.domain is StoreBusinessDomain(execution) else {
        fail("carrier requires its original execution")
      }
      let arena = resources.host
      let observed = () => {
        operation
        .with_returned_business_stop_read(() => {
          capture.with_original_read(_ => store.capacity_usage())
        })
        .unwrap()
        .unwrap()
      }
      let before = observed()
      let foreign = prepare_native_local_original_store_operation(
        capture,
        operation.receiver.runtime,
        PinnedJournal,
      ).unwrap()
      assert_false(snapshots.retry_cleanup_in_original_operation(foreign))
      operation.suspend_retained_carrier_journal().unwrap()
      foreign.close_checked().unwrap()
      assert_false(snapshots.retry_cleanup_in_original_operation(operation))
      assert_false(stage.release_confirmed())
      operation.resume_retained_carrier_journal().unwrap()
      assert_eq(observed().reserved_bytes, before.reserved_bytes)
      let (active, cleanup) = arena.resume_domain_retained_execution_cleanup(
        execution,
      )
      assert_true(active)
      cleanup.unwrap()
      refuse_return.val = true
      assert_false(snapshots.retry_cleanup_in_original_operation(operation))
      assert_eq(refused_returns.val, 1)
      assert_false(stage.release_confirmed())
      assert_true(
        snapshots.pending.get(0) is Some(original) &&
        physical_equal(original, stage),
      )
      arena.leave_domain_retained_execution(execution).unwrap()
      let retained = observed()
      assert_eq(retained.reserved_bytes, before.reserved_bytes)
      assert_eq(retained.reserved_objects, before.reserved_objects)
      let (active, cleanup) = arena.resume_domain_retained_execution_cleanup(
        execution,
      )
      assert_true(active)
      cleanup.unwrap()
      refuse_return.val = false
      assert_true(snapshots.retry_cleanup_in_original_operation(operation))
      assert_true(stage.release_confirmed())
      assert_true(snapshots.pending.is_empty())
      assert_true(snapshots.retry_cleanup_in_original_operation(operation))
      assert_true(
        arena.observe_domain_retained_execution_cleanup_scope(execution)
        is Ok(@resources.RetainedReadEntered),
      )
      assert_true(
        arena.require_domain_retained_execution_current(execution) is Err(_),
      )
      arena.leave_domain_retained_execution(execution).unwrap()
      let after = observed()
      assert_eq(
        before.reserved_bytes - after.reserved_bytes,
        body.length().to_int64(),
      )
      assert_eq(before.reserved_objects - after.reserved_objects, 1L)
    },
  )
}

///|
#cfg(target="js")
async fn with_published_values_for_read_test(
  verify : async (
    NativeLocalJournalCapture,
    @publication_store.Store,
    NativeLocalStoreOperation,
    NativeLocalRunPolicyBinding,
    NativeClientSubmissionReference,
  ) -> Unit,
  refuse_unlink~ : (String) -> Bool = _ => false,
) -> Unit {
  let filesystem = @node_filesystem.node_local_filesystem()
  let store_filesystem = {
    ..filesystem,
    unlink: name => {
      if refuse_unlink(name) {
        Err(@filesystem.Cleanup("fixture refused the original carrier return"))
      } else {
        (filesystem.unlink)(name)
      }
    },
  }
  let crypto = @crypto.bind_local_crypto(@node_filesystem.node_local_crypto()).unwrap()
  defer crypto.close_checked().unwrap()
  let (parent, _, _) = product_staging_test_roots()
  let policy_limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let request_limits = {
    ..policy_limits,
    retained_bytes: 32L * 1048576L,
    execution_bytes: 32L * 1048576L,
  }
  let (opened, journal, close, _) = open_initial_recovery_fixture(
    parent + "/sdk-installation",
    parent,
    filesystem,
    @local_journal.open_host_journal,
    () => Ok(()),
    Some(request_limits),
    crypto,
  )
  defer close().unwrap()
  assert_true(opened is Ok(None))
  let capture = journal.unwrap()
  let request = capture.original_resources.unwrap().host.prepare_local_request_scope(
    (),
  )
  defer request.close().unwrap()
  let execution = request
    .acquire_nonmodel(
      request_limits.retained_bytes + request_limits.execution_bytes,
      request_limits,
      grow_in_process_window=false,
    )
    .unwrap()
  let host = capture.original_host().unwrap()
  let runtime = local_runtime_empty(None)
  runtime.ready = true
  defer runtime.close().unwrap()
  let assets = @host.client_local_product_assets()
  let contracts = native_values_work_test_installed_contracts()
  let operation = prepare_native_local_original_store_operation(
    capture,
    runtime,
    PinnedJournal,
    execution~,
  ).unwrap()
  defer operation.close_checked().unwrap()
  let opened_store : Ref[@publication_store.Store?] = Ref(None)
  defer (if opened_store.val is Some(store) {
    assert_true(store.close().unwrap())
  })
  let now = () => @env.now().to_double()
  let at = @values.epoch_milliseconds_timestamp(
    @env.now().reinterpret_as_int64(),
  ).unwrap()
  let (policy, reference) = capture
    .with_original_read(_ => {
      let policy = capture
        .bind_adopted_sdk_run_policy_in_original_read()
        .unwrap()
      let (principal, connection) = policy.subjects()
      let epoch = capture
        .issue_epoch_in_original_read(
          principal,
          connection,
          policy.scope,
          now(),
        )
        .unwrap()
      (
        policy,
        prepare_native_client_submission_reference(
          epoch, "published-values-read",
        ).unwrap(),
      )
    })
    .unwrap()
  let installed = policy.sdk_store.unwrap()
  let namespace_id = installed.namespace_id
  let directory = installed.store_name
  let owner = match host.session.parent.inspect_directory(directory).unwrap() {
    Some(owner) => owner
    None => host.session.parent.create_directory(directory).unwrap()
  }
  let (principal, connection) = policy.subjects()
  host.packaged_runtime = Some({
    current: runtime,
    installed_assets: (assets, contracts),
    files: [],
    pair: None,
    principal,
    connection,
    scope: policy.scope,
  })
  defer {
    host.packaged_runtime = None
  }
  let (intent, preparation, request_identity, compiled, _) = submitted_run_test_input(
    reference,
    "published-values-read",
    scope=policy.scope,
  )
  guard preparation.preparation is Computation(prepared) else {
    fail("expected checked Values input")
  }
  let authoring = @host.prepare_client_authoring_context(
    prepared, 65536, 8192, 64,
  ).unwrap()
  @host.finish_prepared_client_authoring_context(authoring).unwrap() |> ignore
  let values_work : Ref[NativeClientValuesWork?] = Ref(None)
  let published_receipt : Ref[NativeLocalObservedRunState?] = Ref(None)
  let publication_result = capture
    .with_original_read_async(_ => {
      let submitted = capture.record_submitted_intent_in_original_read(
        principal,
        connection,
        policy.scope,
        reference,
        intent,
        now(),
        preparing_attempt=Some((namespace_id, "values-read-publication")),
      )
      guard submitted is Ok(original) else {
        return Err(CompiledRun(Acceptance(submitted.unwrap_err())))
      }
      let selection : NativeLocalValuesRunSelection = {
        original,
        attempt: "values-read-publication",
        preparation,
        request: request_identity,
        namespace_id,
        result_payload_bytes: installed.result_payload_bytes,
        installation_name: policy.run_installation_name(),
        sdk_policy: Some(policy),
      }
      let ports : NativeLocalValuesRunPorts[
        NativeClientSavedRunState,
        NativeLocalValuesRunIssue,
      ] = {
        clock: now,
        issue_time: at,
        compile: _ => Ok(compiled.compilation),
        adopt: _ => Ok(None),
        observe: () => Err(Authority),
        selection_current: None,
        open_store: () => {
          operation
          .activate()
          .map_err(issue => {
            NativeLocalValuesRunIssue::Publication(BusinessEntry(issue))
          })
          .bind(_ => {
            @publication_store.open_original_local_store_with_custody(
              CombinedJournal(operation.combined_journal_original().unwrap()),
              Some(operation.sqlite_original().unwrap()),
              host.session.parent_path + "/" + directory,
              installed.store_authority_cid,
              installed.store_capacity_bytes,
              installed.store_objects,
              installed.store_record_bytes,
              root_ownership=Some(owner),
              root_primitives=store_filesystem,
            )
            .map(store => {
              opened_store.val = Some(store)
              (operation, store)
            })
            .map_err(_ => CancellationInstallation)
          })
        },
        before_publisher: None,
        authoring: Some(authoring),
        retain: stage => {
          if stage is ObservedReceipt(receipt) {
            published_receipt.val = Some(receipt)
          }
        },
        finish: (_, state, issue) => {
          match issue {
            None => Ok(state)
            Some(issue) => Err(issue)
          }
        },
        refuse: issue => issue,
      }
      let requirements = @local.prepare_source_free_runtime_requirements_result(
        prepared,
        contracts,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
        source_free_max_work=Some(1000),
      ).unwrap()
      capture.run_original_local_work(
        host,
        policy,
        prepared,
        selection,
        ports,
        {
          values: Some({
            result_policy_cid: "sha256:" +
            @sha.hex(@utf8.encode(assets.result_policy)),
            result_policy_wire: assets.result_policy,
            installed_contracts: contracts,
            values_body: assets.values,
            fragment_body: Some(assets.fragment),
            ordered_body: assets.ordered,
            requirements: Some(requirements),
            borrow_managed: () => Ok(None),
            retain_work: work => values_work.val = work.to_option(),
          }),
          check_source_refs: false,
          file: None,
        },
      )
    })
    .unwrap()
  guard publication_result is Ok(state) else {
    match publication_result {
      Err(CompiledRun(_)) =>
        fail("published Values could not admit its original compilation")
      Err(Authority) =>
        fail("published Values could not observe its admitted Run")
      Err(CancellationInstallation) =>
        fail("published Values could not open its original Store")
      Err(CancellationBinding(_)) =>
        fail("published Values could not bind its original Store")
      Err(Publisher(SelectionMismatch)) =>
        fail("published Values Store or Publisher differs from adoption")
      Err(Publisher(AuthorizationDenied | Journal(AuthorizationDenied))) =>
        fail("published Values current Account did not admit its publisher")
      Err(Publisher(_)) =>
        fail("published Values could not bind its original publisher")
      Err(Publication(BusinessEntry(_))) =>
        fail("published Values could not enter its original business scope")
      Err(Publication(ValuesWork(_))) =>
        fail("published Values could not execute its original work")
      Err(Publication(Preparation(_))) =>
        fail("published Values could not prepare its original publication")
      Err(Publication(Commit(_))) =>
        fail("published Values could not commit its original publication")
      Err(Publication(_)) =>
        fail("published Values could not complete the original publication")
      Err(Authoring) =>
        fail("published Values is missing its original authoring")
      _ => fail("published Values could not prepare its original Run")
    }
  }
  assert_true(state.has_published_manifest())
  operation.retry_scope_cleanup().unwrap()
  request.enter().unwrap()
  let returned_work = values_work.val.unwrap().close()
  request.leave().unwrap()
  if !returned_work {
    fail("the published Values work did not return")
  }
  let receipt = published_receipt.val.unwrap()
  let returned = match
    operation.with_returned_business_stop_read(() => {
      capture.retain_published_run_stop_in_original_read(reference, receipt, [])
    }) {
    Ok(returned) => returned
    Err(issue) => {
      let tags = []
      test_observe_adoption(issue, tag => tags.push(tag), 8)
      fail(
        "The original published stop could not be retained: " +
        @debug.to_string(tags),
      )
    }
  }
  assert_true(
    native_model_resume_observation(None, Some(returned)) is Some((wire, true)) &&
    returned is RetainedRun(_, state) &&
    wire == state.state_wire() &&
    wire.contains("\"physical_stop\":\"confirmed\""),
  )
  // The one-byte refusal fences its Read, so keep it after the stop write.
  verify(capture, opened_store.val.unwrap(), operation, policy, reference)
}

///|
#cfg(target="js")
fn verify_published_values_first_result_read(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  operation : NativeLocalStoreOperation,
  policy : NativeLocalRunPolicyBinding,
  reference : NativeClientSubmissionReference,
) -> Unit raise {
  let host = capture.original_host().unwrap()
  let namespace_id = policy.sdk_store.unwrap().namespace_id
  let (principal, connection) = policy.subjects()
  let now = () => @env.now().to_double()
  let at = @values.epoch_milliseconds_timestamp(
    @env.now().reinterpret_as_int64(),
  ).unwrap()
  let policy_limits = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap()
  let run = capture
    .with_original_read(_ => {
      capture.lookup_submitted_run_original_by_reference_in_original_read(
        principal,
        connection,
        policy.scope,
        reference,
      )
    })
    .unwrap()
    .unwrap()
    .unwrap()
  let run_key = @host.client_request_scope_cid(run.request())
  let attempt_id = "first-published-values-delivery"
  let attempt_key = @publication.delivery_attempt_storage_key(attempt_id)
  let snapshot = () => {
    capture
    .with_original_read(_ => {
      capture.with_borrowed_journal_in_original_read(
        () => Err(Journal(CustodyLost)),
        (_, _, _, write) => {
          let rows = write.rows.read_access()
          let saved = rows.read("client_runs", run_key).unwrap()
          Ok(
            (
              saved.revision,
              saved.body,
              rows.read(
                @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
                attempt_key,
              )
              is Err(@sqlite.NotFound),
              rows.read(
                @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
                attempt_key,
              )
              is Err(@sqlite.NotFound),
            ),
          )
        },
      )
    })
    .unwrap()
    .unwrap()
  }
  let bind = fund => {
    capture.bind_requested_original_result_read_in_original_read(
      policy,
      run,
      None,
      namespace_id,
      "answer",
      now(),
      fund,
    )
  }
  let before = snapshot()
  assert_true(before.2 && before.3)
  let first_quote : Ref[(Int64, Int64)?] = Ref(None)
  let baseline = capture
    .with_original_read(_ => {
      bind((retained, working) => {
        if first_quote.val is None {
          first_quote.val = Some((retained, working))
        }
        capture.fund_saved_result_read_metadata(retained, working)
      })
    })
    .unwrap()
  assert_true(baseline is Ok(_))
  let (quote_retained, quote_working) = first_quote.val.unwrap()
  assert_true(quote_retained > 0L && quote_retained == quote_working)
  let (budget, limits) = @arena.installed_local_read_budget(
    policy_limits,
    8L * 1048576L,
  )
  let available = limits.execution_bytes -
    budget.bootstrap_execution -
    budget.workspace_execution -
    budget.read_execution
  let resources = capture.original_resources.unwrap()
  for shortage in [0L, 1L] {
    let writes_before = host.database.read_data_version().unwrap()
    let funded = Ref(false)
    let returned = Ref(false)
    let calls = Ref(0)
    let first = Ref(None)
    let selected = Ref(None)
    let returned_read = capture.with_original_read(_ => {
      let active = resources.metadata_read
      let pressure = resources.lend_metadata()
      resources.metadata_read = Some(pressure)
      funded.val = capture.fund_saved_result_read_metadata(
        available - resources.metadata_retained() - quote_working + shortage,
        0L,
      )
      resources.metadata_read = active
      let result = bind((retained, working) => {
        let admitted = capture.fund_saved_result_read_metadata(
          retained, working,
        )
        if calls.val == 0 {
          first.val = Some((retained, working, admitted))
          if admitted {
            returned.val = resources.return_metadata(pressure)
          }
        }
        calls.val += 1
        admitted
      })
      if !returned.val {
        returned.val = resources.return_metadata(pressure)
      }
      selected.val = Some(result)
    })
    match returned_read {
      Ok(_) if shortage == 0L => ()
      Err(
        OriginalResources(
          @arena.Read(
            @arena.Read(@resources.Resource(@resources.ExecutionLimit))
            | @arena.Domain(Accounting(Resource(ExecutionLimit))),
          ),
        ),
      ) if shortage == 1L => ()
      Err(OriginalResources(@arena.Read(@arena.Read(issue)))) =>
        fail(
          "unexpected metadata Read capacity at shortage " +
          shortage.to_string() +
          ": " +
          @debug.to_string(issue),
        )
      Err(OriginalResources(@arena.Read(@arena.Buffer(_)))) =>
        fail(
          "unexpected metadata workspace refusal at shortage " +
          shortage.to_string(),
        )
      Err(
        OriginalResources(
          @arena.Read(@arena.Domain(Accounting(Resource(issue)))),
        ),
      ) =>
        fail(
          "unexpected metadata domain refusal at shortage " +
          shortage.to_string() +
          ": " +
          @debug.to_string(issue),
        )
      Err(OriginalResourceLeave(_, _)) =>
        fail("metadata Read return was not acknowledged")
      Err(Journal(CapacityExceeded)) =>
        fail("metadata Read capacity was refused")
      _ =>
        fail(
          "metadata Read failed after publication at shortage " +
          shortage.to_string(),
        )
    }
    assert_true(funded.val && returned.val)
    assert_eq(first.val, Some((quote_retained, quote_working, shortage == 0L)))
    let result = selected.val.unwrap()
    if shortage == 1L {
      assert_eq(calls.val, 1)
      assert_true(result is Err(Adoption(OriginalResourceScopePending)))
      operation.retry_scope_cleanup().unwrap()
      operation.retry_scope_cleanup().unwrap()
      assert_eq(host.database.read_data_version().unwrap(), writes_before)
    } else {
      let binding = result.unwrap()
      let (delivery, _) = binding
        .saved_result_delivery_request(
          principal,
          "answer",
          _ => attempt_id,
          "jsonl",
        )
        .unwrap()
      let initial = capture
        .with_original_read(_ => {
          binding.read_saved_result_in_original_read(
            run,
            store,
            namespace_id,
            delivery,
            at,
            cause => cause,
          )
        })
        .unwrap()
      assert_true(initial.reply is Ok(_))
      assert_true(initial.artifact_cid is Some(_))
    }
    assert_false(capture.original_read_is_entered())
    assert_true(
      resources.metadata_read is None && resources.active_phase is None,
    )
    assert_true(resources.read.physical_control_scope_clear())
    assert_false(operation.pending_scope().unwrap())
    if shortage == 0L {
      let after = snapshot()
      assert_eq(after.0, before.0)
      assert_true(after.1 == before.1 && after.2 && after.3)
    }
  }
}
