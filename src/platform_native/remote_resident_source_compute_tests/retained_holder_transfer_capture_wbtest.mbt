///|
/// Join separately admitted producer/consumer Runtime owners through the actual
/// receiver holding. Equal original materials are not shared object handles.
/// The optional Provider branch observes real HTTPS rows and retains the
/// original review Checkpoint. Approval, write and Cloud commit are separate.
fn retained_holder_effect_transfer_capture(
  holder : @resident.ResidentRetainedConsumer,
  journal : @dispatch_journal.Journal,
  producer : @resident.ResidentEffectProducerExecuted,
  producer_journal : @dispatch_journal.Journal,
  input : @host.ClientRetainedTaskInput,
  site : @site.ExecutionSite,
  provider~ : Bool = false,
  root_path~ : String = "",
  name~ : String = "",
) -> Unit raise {
  let source_owner = producer.source_for_capture(producer_journal).unwrap()
  let sender_materials = producer
    .materials_for_capture(producer_journal)
    .unwrap()
  let consumer = holder.effect_computation(journal).unwrap()
  let materials = consumer.effect_materials_for_capture().unwrap()
  assert_false(physical_equal(sender_materials.prepared, materials.prepared))
  assert_eq(
    @publication.publication_contract_identity(sender_materials.run_definition),
    @publication.publication_contract_identity(materials.run_definition),
  )
  let source_usage = source_owner.usage()
  let consumer_usage = consumer.usage()
  let source_record = producer_journal
    .observation(producer.executed.request)
    .unwrap()
  let original_observation = @dispatch_journal.recovered_site_dispatch_source_observation(
    source_record,
  ).unwrap()
  let original = @remote.remote_source_observation_projection(
    original_observation,
  )
  let acquired = producer
    .acquired_evidence_for_capture(
      producer_journal,
      retained_compute_effect_retention(),
      resident_compute_limits(),
      65536,
      4096,
      64,
    )
    .unwrap()
  let (source, _) = acquired
  assert_eq(
    @publication.run_evidence_value_json(
      @host.client_effect_acquired_observation(source),
    ),
    original.1,
  )
  let original_invocation = producer
    .invocation_for_capture(producer_journal, 65536, 4096, 64)
    .unwrap()
  let (original_observation_set, original_run_invocation) = original_invocation
  let original_observation_set_wire = @publication.run_evidence_value_json(
    original_observation_set,
  )
  assert_true(
    original_observation_set_wire.contains(
      "\"capture_started_at\":\"" + original.3 + "\"",
    ),
  )
  assert_true(
    original_observation_set_wire.contains(
      "\"capture_completed_at\":\"" + original.4 + "\"",
    ),
  )
  assert_true(
    original_observation_set_wire.contains(
      @publication.run_evidence_value_identity(
        @host.client_effect_acquired_observation(source),
      ),
    ),
  )
  assert_eq(
    producer.invocation_for_capture(producer_journal, 65536, 4096, 64).unwrap().1
    |> @publication.publication_contract_identity,
    @publication.publication_contract_identity(original_run_invocation),
  )
  assert_true(
    producer.invocation_for_capture(producer_journal, 1, 4096, 64)
    is Err(Invocation(_)),
  )
  if provider {
    retained_holder_context_review(
      holder, journal, producer, producer_journal, root_path, name,
    )
    assert_eq(source_owner.usage().held_bytes, source_usage.held_bytes)
    assert_eq(consumer.usage().held_bytes, consumer_usage.held_bytes)
    return
  }
  let dependency = retained_effect_producer_dependency(
    source_owner,
    sender_materials,
    acquired,
    original_invocation=Some(original_invocation),
  )
  let { artifact: sender, manifest: sender_manifest, token, .. } = dependency.proof
  let {
    inputs: sender_inputs,
    receipt: sender_receipt,
    pins: producer_pins,
    ..
  } = dependency
  assert_eq(
    @host.client_effect_local_artifact_invocation_cid(sender),
    @host.client_effect_local_invocation_cid(
      @host.client_effect_acquired_invocation(source),
    ),
  )
  assert_eq(
    @host.client_effect_local_artifact_run_definition_cid(sender),
    Some(
      @publication.publication_contract_identity(
        sender_materials.run_definition,
      ),
    ),
  )
  assert_eq(
    producer.request_for_capture(producer_journal),
    sender_materials.request,
  )
  let inputs = @strategy.pin_captured_effect_sources(
    consumer.effect_run().unwrap(),
    4,
  ).unwrap()
  assert_eq(
    consumer.request_for_effect_review(inputs),
    sender_materials.request,
  )
  let captured = @strategy.capture_effect_result_import(inputs, 1, 0, 10000).unwrap()
  let mut root_index = -1
  for index in 0..<@strategy.captured_effect_local_result_count(inputs) {
    let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
    if @strategy.captured_effect_result_import_matches(
        captured, inputs, 1, result,
      ) {
      assert_eq(root_index, -1)
      root_index = index
    }
  }
  assert_true(root_index >= 0)
  let fixture = retained_effect_receiver_fixture(
    consumer, materials, inputs, captured, 1, root_index, sender, sender_manifest,
    token,
  )
  let exported = fixture.exported
  let receipt = fixture.receipt
  let receiver = fixture.artifact
  let imported = fixture.imported
  assert_eq(
    @host.client_effect_local_result_artifact_json(receiver),
    @host.client_effect_local_result_artifact_json(sender),
  )
  assert_eq(
    @host.client_effect_local_artifact_invocation_cid(receiver),
    @host.client_effect_local_artifact_invocation_cid(sender),
  )
  // The original sender context cannot stand in for the checked receiver's
  // imported evidence. The transfer supplies an exact receiver-owned context.
  assert_true(
    @host.issue_client_effect_local_manifest(
      materials.prepared,
      @host.client_effect_acquired_invocation(source),
      [receiver],
      65536,
      4096,
      64,
    )
    is Err(ForeignInvocation),
  )
  let receiver_invocation = @host.client_effect_local_artifact_invocation(
    receiver,
  )
  assert_true(
    @host.client_effect_local_invocation_matches(
      receiver_invocation,
      materials.prepared,
      0,
    ),
  )
  assert_false(
    @host.client_effect_local_invocation_matches(
      receiver_invocation,
      sender_materials.prepared,
      0,
    ),
  )
  let retry = consumer
    .bind_effect_retained_result_artifact(
      materials, inputs, captured, exported, receipt, token,
    )
    .unwrap()
  assert_eq(
    @host.client_effect_local_result_artifact_json(retry),
    @host.client_effect_local_result_artifact_json(receiver),
  )
  assert_eq(
    @host.client_effect_local_invocation_json(
      @host.client_effect_local_artifact_invocation(retry),
    ),
    @host.client_effect_local_invocation_json(receiver_invocation),
  )
  // A mismatching admission is refused even when its caller copies the correct
  // Run definition and uses the actually completed consumer's preparation.
  assert_true(
    consumer.bind_effect_retained_result_artifact(
      { ..materials, allowed: sender_materials.allowed, },
      inputs,
      captured,
      exported,
      receipt,
      token,
    )
    is Err(ForeignInput),
  )
  let current = @host.install_client_retained_input_current(
    () => site,
    () => @remote.dispatch_request_journal_key(producer.executed.request)[0],
    () => 1791504000000L,
    (_, _) => true,
  )
  let callbacks = Ref(0)
  let returned = Ref(false)
  assert_true(
    @host.bind_transferred_client_effect_local_result_artifact(
      materials,
      inputs,
      captured,
      exported,
      receipt,
      token,
      input,
      current,
      () => {
        callbacks.val += 1
        if callbacks.val == 2 {
          @execution.cancel_completed_relation_export_receipt(sender_receipt)
          returned.val = @strategy.release_captured_effect_local_unit_inputs(
            sender_inputs,
          )
        }
        true
      },
    )
    is Err(Unavailable),
  )
  assert_eq(callbacks.val, 2)
  assert_true(returned.val)
  assert_false(
    @strategy.release_captured_effect_local_unit_inputs(sender_inputs),
  )
  assert_true(@strategy.release_captured_completed_unit_results(producer_pins))
  assert_false(@strategy.release_captured_completed_unit_results(producer_pins))
  assert_true(
    consumer.bind_effect_retained_result_artifact(
      materials, inputs, captured, exported, receipt, token,
    )
    is Err(Unavailable),
  )
  // Confirmed receiver evidence remains usable after its sender semantic borrow
  // is returned. The independent physical producer stays Runtime-owned.
  assert_true(
    @host.client_effect_local_result_payload_binding(
      receiver,
      materials.run_definition,
    )
    is Ok(_),
  )
  @execution.cancel_completed_relation_export_receipt(receipt)
  @execution.cancel_completed_result_relation_export(
    @strategy.captured_effect_local_result_export_preparation(exported),
  )
  |> ignore
  let (run_observation, invocation) = original_invocation
  // Only normalization metadata is a fixture. The original Source observation,
  // transferred import and completed Native Result are actual Owner outputs.
  let normalization = @publication.seal_run_evidence_value(
    "normalization_journal",
    "{\"version\":\"actql-normalization-journal/0.1\",\"rule_catalog_cid\":\"" +
    retained_compute_cid("d") +
    "\",\"entries\":[]}",
    65536,
    4096,
    64,
  ).unwrap()
  let result = consumer
    .capture_effect_result(
      materials,
      inputs,
      imported,
      invocation,
      run_observation,
      retained_compute_effect_retention(),
      normalization,
      [],
      [],
      [@host.client_effect_acquired_observation(source)],
      resident_compute_limits(),
      65536,
      4096,
      64,
    )
    .unwrap()
  assert_eq(
    result.output.result_schema_wire().unwrap(),
    retained_effect_expected_schema(provider),
  )
  assert_eq(result.output.row_count().unwrap(), 1)
  let read = result.output.replay().unwrap()
  let rows = StringBuilder()
  while read.next().unwrap() is Some(chunk) {
    rows.write_string(chunk)
  }
  rows.write_string(read.finish().unwrap())
  assert_eq(rows.to_string(), retained_effect_expected_rows(provider))
  @publication.validate_run_publication_chain(
    materials.run_definition,
    invocation,
    [result.definition],
    [result.artifact],
    result.manifest,
    65536,
    4096,
    64,
  ).unwrap()
  |> ignore
  result.output.cancel()
  assert_true(@strategy.release_captured_effect_inputs(inputs))
  assert_true(consumer.request_for_effect_review(inputs) is None)
  assert_eq(source_owner.usage().held_bytes, source_usage.held_bytes)
  assert_eq(
    source_owner.usage().reserved_execution_bytes,
    source_usage.reserved_execution_bytes,
  )
  assert_eq(consumer.usage().held_bytes, consumer_usage.held_bytes)
  assert_eq(
    consumer.usage().reserved_execution_bytes,
    consumer_usage.reserved_execution_bytes,
  )
  assert_true(source_owner.effect_run() is Some(_))
  assert_true(consumer.effect_run() is Some(_))
  let (again, _) = producer
    .acquired_evidence_for_capture(
      producer_journal,
      retained_compute_effect_retention(),
      resident_compute_limits(),
      65536,
      4096,
      64,
    )
    .unwrap()
  assert_eq(
    @publication.run_evidence_value_json(
      @host.client_effect_acquired_observation(again),
    ),
    original.1,
  )
  assert_eq(
    @remote.remote_source_observation_json(
      @dispatch_journal.recovered_site_dispatch_source_observation(
        producer_journal.observation(producer.executed.request).unwrap(),
      ).unwrap(),
    ),
    @remote.remote_source_observation_json(original_observation),
  )
}
