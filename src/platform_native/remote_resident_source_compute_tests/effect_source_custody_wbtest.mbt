// Actual Native consumer export and SQLite/filesystem custody. Publication
// attempt/material/codec are explicit protocol fixtures. The numeric case uses
// target metadata fixtures; the Provider case observes its target over HTTPS.
// Reopening this Store retains the live execution Ledger owner; it does not
// establish Host restart, approval, encrypted Preview persistence or Cloud use.

///|
fn retained_effect_source_store(
  consumer : @resident.ResidentSourceCompute,
  materials : @host.ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  artifact : @host.ClientEffectLocalResultArtifact,
  source : @publication.CapturedEffectSourceArtifact,
  local_result : Int32,
  stop_custodies : Array[(@resident.ResidentEffectSourceCustody, @store.Store)],
  provider~ : Bool = false,
  custody_probe? : RetainedEffectCustodyProbe,
) -> Unit raise {
  let root_path = @env.get_env_var("ACTQL_TEST_NATIVE_RETAINED_TASK_ROOT").unwrap()
  let root = @filesystem.open_root(root_path).unwrap()
  let child = "effect-source-custody-" + @env.now().to_string()
  root.create_directory(child).unwrap() |> ignore
  let path = root_path + "/" + child
  let library = @sqlite.load_library(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
  ).unwrap()
  let authority = @publication.captured_effect_source_store_authority_cid(
    source,
  )
  let open = () => {
    @store.open_store(library, path, authority, 536870912L, 8L, 262144L).unwrap()
  }
  let definition = @host.issue_captured_client_effect_local_result_definition(
    materials.prepared,
    inputs,
    0,
    65536,
    4096,
    64,
  ).unwrap()
  let ordering = @publication.admit_publication_contract(
    "ordering_evidence",
    @host.client_effect_local_result_ordering_json(artifact),
    65536,
    4096,
    64,
  ).unwrap()
  let (logical, schema, rows, _) = @publication.captured_effect_source_payload_facts(
    source,
    materials.run_definition,
  ).unwrap()
  let request = (token : String, schema : String, max_bytes : Int64) => {
    @payload.prepare_publication_payload_request(
      authority,
      "sha256:" + @sha.hex(@utf8.encode(token + "-fixture-attempt")),
      "sha256:" + @sha.hex(@utf8.encode(token + "-fixture-material")),
      @host.client_effect_local_result_definition_cid(definition),
      logical,
      schema,
      @publication.publication_contract_identity(ordering),
      retained_compute_cid("f"),
      max_bytes,
      rows,
    ).unwrap()
  }
  println("retained-effect-custody: native facts admitted")
  let mut store = open()
  let closed = Ref(false)
  let allocations = Ref(0)
  store.observe_allocation(step => {
    if step == "allocated" {
      allocations.val += 1
    }
  })
  let baseline = consumer.usage().reserved_retention_bytes
  assert_true(
    consumer.persist_effect_source_payload(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      request("wrong-local-result", schema, 64L),
      local_result + 100,
      resident_compute_limits(),
    )
    is Err(
      { issue: ForeignInput, custody: None, writer: None, cleanup_issue: None, },
    ),
  )
  assert_eq(allocations.val, 0)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)

  let rejected = consumer.retain_effect_source_custody(
    store,
    materials,
    inputs,
    0,
    artifact,
    source,
    request("foreign", retained_compute_cid("b"), 64L),
  )
  assert_true(rejected is Err({ issue: Binding(_), custody: None, }))
  assert_eq(allocations.val, 0)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)
  assert_true(
    consumer.retain_effect_source_custody(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      request("too-large", schema, 536870913L),
    )
    is Err({ issue: Capacity(_), custody: None, }),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)

  // A lost intent persistence reply produces no writer. The same live prepared
  // owner keeps its original reservation and reconciles the committed record.
  store.observe_allocation(step => {
    if step == "effect-custody-intent-saved" {
      closed.val = store.close().unwrap()
    }
  })
  let first_request = request("normal", schema, 64L)
  let failed = consumer.retain_effect_source_custody(
    store, materials, inputs, 0, artifact, source, first_request,
  )
  guard failed is Err({ issue: Store(Closed), custody: Some(custody), }) else {
    fail("lost custody reply dropped its owner or admitted a writer")
  }
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  assert_true(closed.val)
  closed.val = false
  store = open()
  custody.restore_store(store).unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  let duplicate = consumer
    .retain_effect_source_custody(
      store, materials, inputs, 0, artifact, source, first_request,
    )
    .unwrap()
  assert_true(physical_equal(duplicate, custody))
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  println("retained-effect-custody: original intent reconciled")
  store.observe_allocation(step => {
    if step == "allocated" {
      allocations.val += 1
    }
  })
  let saved = consumer
    .persist_effect_source_payload(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      first_request,
      local_result,
      resident_compute_limits(),
    )
    .unwrap()
  assert_true(physical_equal(saved, custody))
  // A zero export budget would reject a fresh Native read below. A sealed
  // retry must verify the original payload without another output traversal.
  let duplicate = consumer
    .persist_effect_source_payload(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      first_request,
      local_result,
      { ..resident_compute_limits(), max_rows: 0, },
    )
    .unwrap()
  assert_true(physical_equal(duplicate, custody))
  assert_eq(allocations.val, 1)
  println("retained-effect-custody: product operation sealed the exact payload")
  assert_true(custody.begin_payload() is Err(Store(ExistingPayload)))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  assert_true(store.close().unwrap())
  store = open()
  custody.restore_store(store).unwrap()
  let reader = custody.open_reader().unwrap()
  assert_true(custody.retry_cleanup() is Err(Store(ReaderBusy)))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  let restored = StringBuilder()
  while true {
    let chunk = reader.next(3).unwrap()
    restored.write_string(@utf8.decode_lossy(chunk.bytes))
    if chunk.eof {
      break
    }
  }
  reader.finish().unwrap()
  assert_eq(restored.to_string(), retained_effect_expected_rows(provider))
  // The physical Owner has reclaimed its payload, but a lost terminal metadata
  // write still keeps the execution reservation and exact cleanup responsibility.
  store.observe_allocation(step => {
    if step == "effect-custody-before-terminal" {
      closed.val = store.close().unwrap()
    }
  })
  assert_true(custody.retry_cleanup() is Err(Store(Closed)))
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  assert_true(closed.val)
  closed.val = false
  store = open()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  custody.restore_store(store).unwrap()
  assert_true(custody.retry_cleanup().unwrap())
  assert_false(custody.retry_cleanup().unwrap())
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)

  // Intent persistence fails before a commit: retain the same prepared owner,
  // then reconcile its original intent and release it without payload allocation.
  store.observe_allocation(step => {
    if step == "effect-custody-before-intent" {
      closed.val = store.close().unwrap()
    }
  })
  let failed = consumer.retain_effect_source_custody(
    store,
    materials,
    inputs,
    0,
    artifact,
    source,
    request("no-write", schema, 64L),
  )
  guard failed is Err({ issue: Store(Closed), custody: Some(uncommitted), }) else {
    fail("uncommitted custody lost its prepared cleanup owner")
  }
  assert_true(closed.val)
  closed.val = false
  store = open()
  uncommitted.restore_store(store).unwrap()
  assert_true(uncommitted.retry_cleanup().unwrap())
  assert_false(uncommitted.retry_cleanup().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)

  // A partial writer remains the same cleanup obligation; no replacement writer
  // or source/consumer execution is admitted to conceal its incomplete outcome.
  let partial = consumer
    .retain_effect_source_custody(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      request("partial", schema, 64L),
    )
    .unwrap()
  let writer = partial.begin_payload().unwrap()
  writer.append(b"[").unwrap()
  assert_true(partial.retry_cleanup() is Err(Store(CleanupPending)))
  assert_true(partial.begin_payload() is Err(Store(RecoveryRequired)))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  writer.cancel().unwrap()
  assert_true(partial.retry_cleanup().unwrap())
  assert_false(partial.retry_cleanup().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)
  // Refuse a seal into a foreign filesystem entry. The operation returns
  // its original writer, not a replacement export or permission to recompute.
  let blocked_request = request("seal-blocked", schema, 64L)
  let payload_root = root.open_child(child).unwrap()
  let object_name = @payload.publication_payload_object_name(blocked_request)
  let obstacle = payload_root.create_directory(object_name).unwrap()
  let failed = consumer.persist_effect_source_payload(
    store,
    materials,
    inputs,
    0,
    artifact,
    source,
    blocked_request,
    local_result,
    resident_compute_limits(),
  )
  guard failed
    is Err(
      {
        issue: Custody(Store(_)),
        custody: Some(seal_custody),
        writer: Some(seal_writer),
        cleanup_issue: None,
      },
    ) else {
    fail("failed seal dropped the original writer or pretended to persist")
  }
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  assert_true(
    consumer.persist_effect_source_payload(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      blocked_request,
      local_result,
      resident_compute_limits(),
    )
    is Err(
      {
        issue: Custody(Store(RecoveryRequired)),
        custody: Some(_),
        writer: None,
        cleanup_issue: None,
      },
    ),
  )
  assert_true(seal_custody.retry_cleanup() is Err(Store(CleanupPending)))
  assert_true(payload_root.remove_directory(object_name, obstacle).unwrap())
  seal_writer.seal().unwrap() |> ignore
  seal_custody.confirm_payload().unwrap() |> ignore
  let reconciled = consumer
    .persist_effect_source_payload(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      blocked_request,
      local_result,
      resident_compute_limits(),
    )
    .unwrap()
  assert_true(physical_equal(reconciled, seal_custody))
  assert_true(seal_custody.retry_cleanup().unwrap())
  assert_false(seal_custody.retry_cleanup().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)

  // A failed bounded Native export cancels its writer but retains the same
  // cleanup owner/charge. It never repeats Source or consumer execution.
  let limits = { ..resident_compute_limits(), max_rows: 0, }
  let failed = consumer.persist_effect_source_payload(
    store,
    materials,
    inputs,
    0,
    artifact,
    source,
    request("export-failed", schema, 64L),
    local_result,
    limits,
  )
  guard failed
    is Err(
      { custody: Some(failed_custody), writer: None, cleanup_issue: None, .. },
    ) else {
    fail("failed Native export lost custody or writer cleanup failed")
  }
  assert_eq(consumer.usage().reserved_retention_bytes, baseline + 64L)
  assert_true(failed_custody.retry_cleanup().unwrap())
  assert_false(failed_custody.retry_cleanup().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(consumer.usage().reserved_retention_bytes, baseline)

  // Leave an original custody live until the caller stops this same consumer.
  // Its retained input is still borrowed while physical cleanup remains pending.
  let stop_custody = consumer
    .retain_effect_source_custody(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      request("stop-before-payload", schema, 64L),
    )
    .unwrap()
  stop_custodies.push((stop_custody, store))
  if custody_probe is Some(probe) {
    let loan = consumer
      .prepare_result_export(resident_compute_limits())
      .unwrap()
    assert_eq(loan.next().unwrap(), Some("[{\"id\":3}"))
    probe.result = Some(loan)
    let lost = Ref(false)
    let interrupted = request("custody-lost-during-append", schema, 64L)
    let staging = @payload.publication_payload_staging_name(interrupted)
    let object_name = @payload.publication_payload_object_name(interrupted)
    assert_eq(rows, 1L)
    probe.current = Some(() => {
      // The only row is already staged. An erroneously invoked tail would
      // finish that export and call this predicate again before writing ']'.
      guard !lost.val else { abort("tail callback ran after custody loss") }
      match payload_root.inspect_file_generation(staging).unwrap() {
        Some({ size, .. }) if size > 0L => {
          guard size == b"[{\"id\":3}".length().to_int64() else {
            abort(
              "custody must be lost after staging the row and before its tail",
            )
          }
          let pending = store.capacity_usage().unwrap()
          guard pending.reserved_bytes > 0L && pending.reserved_objects > 0L else {
            abort("the original writer had no live Store reservation")
          }
          lost.val = true
          if consumer.close() {
            abort("the original Work closed despite its live Result and writer")
          }
          false
        }
        _ => true
      }
    })
    let failed = consumer.persist_effect_source_payload(
      store,
      materials,
      inputs,
      0,
      artifact,
      source,
      interrupted,
      local_result,
      resident_compute_limits(),
    )
    probe.current = None
    assert_true(lost.val)
    guard failed
      is Err(
        {
          issue: Unavailable,
          custody: Some(interrupted_custody),
          writer: None,
          cleanup_issue: None,
        },
      ) else {
      fail("custody loss did not stop and clean the original writer")
    }
    assert_eq(payload_root.inspect_file_generation(staging).unwrap(), None)
    assert_eq(payload_root.inspect_file_generation(object_name).unwrap(), None)
    assert_true(store.reconcile_payload(interrupted) is Err(RecoveryRequired))
    let usage = store.capacity_usage().unwrap()
    assert_eq(usage.reserved_bytes, 0L)
    assert_eq(usage.reserved_objects, 0L)
    let retained = consumer.usage().reserved_retention_bytes
    assert_true(retained >= 64L)
    assert_true(interrupted_custody.retry_cleanup().unwrap())
    assert_false(interrupted_custody.retry_cleanup().unwrap())
    assert_eq(consumer.usage().reserved_retention_bytes, retained - 64L)
  }

  println(
    "retained-effect-custody: exact Native bytes restored; pending cleanup retried once",
  )
}
