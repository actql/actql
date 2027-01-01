///|
priv struct RetainedHolderReviewFixture {
  materials : @host.ClientEffectRunMaterials
  inputs : @strategy.CapturedEffectInputs
  producer : RetainedEffectProducerFixture
  receiver : @host.ClientEffectLocalResultArtifact
  imported : @host.ClientEffectImportedEvidence
  root_index : Int32
}

///|
fn retained_holder_review_fixture(
  holder : @resident.ResidentRetainedConsumer,
  journal : @dispatch_journal.Journal,
  producer : @resident.ResidentEffectProducerExecuted,
  producer_journal : @dispatch_journal.Journal,
) -> RetainedHolderReviewFixture raise {
  let consumer = holder.effect_computation(journal).unwrap()
  let materials = consumer.effect_materials_for_capture().unwrap()
  let producer_materials = producer
    .materials_for_capture(producer_journal)
    .unwrap()
  assert_eq(producer.request_for_capture(producer_journal), materials.request)
  assert_eq(producer_materials.request, materials.request)
  let source = producer.source_for_capture(producer_journal).unwrap()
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
  let proof = retained_effect_producer_dependency(
    source,
    producer_materials,
    acquired,
    original_invocation=Some(
      producer
      .invocation_for_capture(producer_journal, 65536, 4096, 64)
      .unwrap(),
    ),
  )
  let run = consumer.effect_run().unwrap()
  assert_true(@strategy.pin_captured_effect_sources(run, 0) is Err(_))
  let inputs = @strategy.pin_captured_effect_sources(run, 4).unwrap()
  assert_true(
    @strategy.capture_effect_result_import(inputs, 0, 0, 10000)
    is Err(ForeignCandidate),
  )
  assert_true(
    @strategy.capture_effect_result_import(inputs, 1, 1, 10000)
    is Err(ForeignCandidate),
  )
  assert_true(
    @strategy.capture_effect_result_import(inputs, 1, 0, 1)
    is Err(PreviewWorkLimit),
  )
  let imported = @strategy.capture_effect_result_import(inputs, 1, 0, 10000).unwrap()
  let mut root_index = -1
  for index in 0..<@strategy.captured_effect_local_result_count(inputs) {
    let output = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
    if @strategy.captured_effect_result_import_matches(
        imported, inputs, 1, output,
      ) {
      assert_eq(root_index, -1)
      root_index = index
    }
  }
  assert_true(root_index >= 0)
  let receiver = retained_effect_receiver_fixture(
    consumer,
    materials,
    inputs,
    imported,
    1,
    root_index,
    proof.proof.artifact,
    proof.proof.manifest,
    proof.proof.token,
  )
  @execution.cancel_completed_relation_export_receipt(receiver.receipt)
  @execution.cancel_completed_result_relation_export(
    @strategy.captured_effect_local_result_export_preparation(receiver.exported),
  )
  |> ignore
  {
    materials,
    inputs,
    producer: proof,
    receiver: receiver.artifact,
    imported: receiver.imported,
    root_index,
  }
}

///|
fn RetainedHolderReviewFixture::capture_result(
  self : Self,
  consumer : @resident.ResidentSourceCompute,
  normalization : @publication.RunEvidenceValue,
) -> Result[
  @resident.ResidentEffectResultCapture,
  @resident.ResidentEffectResultCaptureIssue,
] {
  match
    @host.client_effect_run_receipt_bindings(self.materials, 65536, 4096, 64) {
    Ok(_) => ()
    Err(issue) => return Err(Bindings(issue))
  }
  let producer = self.producer.proof
  consumer.capture_effect_result(
    self.materials,
    self.inputs,
    self.imported,
    producer.invocation,
    producer.observation,
    retained_compute_effect_retention(),
    normalization,
    [],
    [],
    [@host.client_effect_acquired_observation(producer.acquired)],
    resident_compute_limits(),
    65536,
    4096,
    64,
  )
}

///|
fn RetainedHolderReviewFixture::prepare_review(
  self : Self,
  holder : @resident.ResidentRetainedConsumer,
  journal : @dispatch_journal.Journal,
  result : @resident.ResidentEffectResultCapture,
  policy : @effect_provider.NativeResidentEffectReviewPolicy,
) -> Result[
  @effect_provider.NativeResidentEffectReview,
  @effect_provider.NativeResidentEffectReviewIssue,
] {
  let producer = self.producer.proof
  @effect_provider.prepare_native_resident_effect_review(
    holder,
    journal,
    self.materials,
    self.inputs,
    producer,
    self.receiver,
    self.imported,
    self.root_index,
    result,
    producer.invocation,
    producer.observation,
    policy,
  )
}

///|
fn RetainedHolderReviewFixture::return_inputs(self : Self) -> Unit raise {
  assert_true(@strategy.release_captured_effect_inputs(self.inputs))
  assert_false(@strategy.release_captured_effect_inputs(self.inputs))
  @execution.cancel_completed_relation_export_receipt(self.producer.receipt)
  assert_true(
    @strategy.release_captured_effect_local_unit_inputs(self.producer.inputs),
  )
  assert_false(
    @strategy.release_captured_effect_local_unit_inputs(self.producer.inputs),
  )
  assert_eq(
    @strategy.captured_completed_unit_result_count(self.producer.pins),
    1,
  )
  assert_true(
    @strategy.release_captured_completed_unit_results(self.producer.pins),
  )
  assert_false(
    @strategy.release_captured_completed_unit_results(self.producer.pins),
  )
}

///|
/// The actual original holders use the production checked-edge join. No test
/// joins their imported input evidence or supplies a replacement observation.
fn retained_holder_context_review(
  holder : @resident.ResidentRetainedConsumer,
  journal : @dispatch_journal.Journal,
  producer : @resident.ResidentEffectProducerExecuted,
  producer_journal : @dispatch_journal.Journal,
  root_path : String,
  name : String,
) -> Unit raise {
  let consumer = holder.effect_computation(journal).unwrap()
  let source = producer.source_for_capture(producer_journal).unwrap()
  let source_usage = source.usage()
  let consumer_usage = consumer.usage()
  let fixture = retained_holder_review_fixture(
    holder, journal, producer, producer_journal,
  )
  let invocation = fixture.producer.proof
  let original_binding_cid = holder
    .effect_source_binding_cid(journal, fixture.inputs)
    .unwrap()
  assert_true(
    @host.restore_client_effect_run_normalization(fixture.materials)
    is Err(MissingOriginalJournal),
  )
  assert_true(
    fixture.capture_result(consumer, invocation.observation)
    is Err(Receipt(ReceiptIssuanceWrongContract("normalization_journal"))),
  )
  let original_attempt = @remote.dispatch_request_attempt_identity(
    @resident.resident_retained_consumer_request(holder),
  ).unwrap()
  let original_envelope = @remote.admit_remote_poll_dispatch_json(
    journal.dispatch_envelope(original_attempt).unwrap().unwrap(),
  ).unwrap()
  assert_eq(
    original_binding_cid,
    @remote.remote_input_binding_cid(
      @remote.remote_poll_dispatch_input_binding(original_envelope),
    ),
  )
  assert_true(
    holder.effect_source_binding_cid(producer_journal, fixture.inputs) is None,
  )
  let producer_attempt = @remote.dispatch_request_attempt_identity(
    producer.executed.request,
  ).unwrap()
  let producer_envelope = @remote.admit_remote_poll_dispatch_json(
    producer_journal.dispatch_envelope(producer_attempt).unwrap().unwrap(),
  ).unwrap()
  let producer_binding_cid = @remote.remote_input_binding_cid(
    @remote.remote_poll_dispatch_input_binding(producer_envelope),
  )
  assert_false(original_binding_cid == producer_binding_cid)
  assert_eq(
    @host.client_effect_local_result_artifact_json(fixture.receiver),
    @host.client_effect_local_result_artifact_json(invocation.artifact),
  )
  // Normalization policy is still a fixture, not a production normalization
  // journal issued by this connection. Original acquisition and input custody
  // above are actual Native Owner outputs.
  let normalization = @publication.seal_run_evidence_value(
    "normalization_journal",
    "{\"version\":\"actql-normalization-journal/0.1\",\"rule_catalog_cid\":\"" +
    retained_compute_cid("d") +
    "\",\"entries\":[]}",
    65536,
    4096,
    64,
  ).unwrap()
  retained_holder_provider_review(
    holder,
    journal,
    consumer,
    source,
    fixture,
    @resident.resident_retained_consumer_request(holder),
    root_path,
    name,
    normalization,
    producer_binding_cid,
  )
  assert_true(
    fixture.capture_result(consumer, normalization) is Err(Unavailable),
  )
  assert_true(holder.effect_source_binding_cid(journal, fixture.inputs) is None)
  assert_eq(source.usage().held_bytes, source_usage.held_bytes)
  assert_eq(
    source.usage().reserved_execution_bytes,
    source_usage.reserved_execution_bytes,
  )
  assert_eq(consumer.usage().held_bytes, consumer_usage.held_bytes)
  assert_eq(
    consumer.usage().reserved_execution_bytes,
    consumer_usage.reserved_execution_bytes,
  )
}
