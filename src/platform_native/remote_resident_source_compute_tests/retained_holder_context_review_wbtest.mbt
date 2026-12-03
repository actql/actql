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
  let prepare = (stage, index, pins, work) => {
    holder.prepare_effect_review_inputs(
      journal,
      producer,
      producer_journal,
      stage,
      index,
      retained_compute_effect_retention(),
      resident_compute_limits(),
      pins,
      work,
      65536,
      4096,
      64,
    )
  }
  assert_true(
    prepare(1, 0, 0, 10000) is Err({ issue: InvalidLimits, pending: None, }),
  )
  assert_true(
    prepare(1, 0, 4, 1) is Err({ issue: Producer(WorkLimit), pending: None, }),
  )
  assert_true(
    prepare(0, 0, 4, 10000) is Err({ issue: Import(_), pending: None, }),
  )
  assert_true(
    prepare(1, 1, 4, 10000) is Err({ issue: Import(_), pending: None, }),
  )
  assert_eq(source.usage().held_bytes, source_usage.held_bytes)
  assert_eq(consumer.usage().held_bytes, consumer_usage.held_bytes)
  let invocation = producer
    .invocation_for_capture(producer_journal, 65536, 4096, 64)
    .unwrap()
  // A failed Result capture owns only this connection's private pins/export.
  // Prepare it before the independent successful context to respect the
  // existing Named Result export pin ceiling; no limit is raised here.
  // The production path refuses absent original normalization custody before
  // Result export or Provider I/O and closes only its own context pins.
  let missing_journal = prepare(1, 0, 4, 10000).unwrap()
  let missing_facts = missing_journal.facts(journal).unwrap()
  assert_true(
    @effect_provider.prepare_native_resident_effect_review_from_original_materials(
      holder,
      journal,
      missing_journal,
      retained_holder_review_policy(
        holder,
        journal,
        missing_facts.inputs,
        invocation.1,
      ),
    )
    is Err({ issue: Normalization(MissingOriginalJournal), pending: None, }),
  )
  assert_true(missing_journal.facts(journal) is None)
  assert_true(missing_journal.close())
  assert_eq(source.usage().held_bytes, source_usage.held_bytes)
  assert_eq(consumer.usage().held_bytes, consumer_usage.held_bytes)
  assert_eq(
    consumer.usage().reserved_retention_bytes,
    consumer_usage.reserved_retention_bytes,
  )
  let rejected_context = prepare(1, 0, 4, 10000).unwrap()
  assert_true(
    @effect_provider.prepare_native_resident_effect_review_from_context(
      holder,
      journal,
      rejected_context,
      invocation.0,
      retained_holder_review_policy(
        holder,
        journal,
        rejected_context.facts(journal).unwrap().inputs,
        invocation.1,
      ),
    )
    is Err(
      {
        issue: Result(
          Receipt(ReceiptIssuanceWrongContract("normalization_journal")),
        ),
        pending: None,
      },
    ),
  )
  assert_true(rejected_context.facts(journal) is None)
  assert_true(rejected_context.close())
  assert_eq(source.usage().held_bytes, source_usage.held_bytes)
  assert_eq(consumer.usage().held_bytes, consumer_usage.held_bytes)
  assert_eq(
    consumer.usage().reserved_retention_bytes,
    consumer_usage.reserved_retention_bytes,
  )
  let context = prepare(1, 0, 4, 10000).unwrap()
  let facts = context.facts(journal).unwrap()
  let original_binding_cid = context.source_binding_cid(journal).unwrap()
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
  assert_eq(
    holder.effect_source_binding_cid(journal, facts.inputs),
    Some(original_binding_cid),
  )
  assert_true(context.source_binding_cid(producer_journal) is None)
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
  let foreign_binding_context = prepare(1, 0, 4, 10000).unwrap()
  let foreign_binding_policy = retained_holder_review_policy(
    holder,
    journal,
    foreign_binding_context.facts(journal).unwrap().inputs,
    invocation.1,
  )
  // Reject the initial Source producer identity before normalization, export
  // or Provider access; close only the rejected context's existing pins.
  assert_true(
    @effect_provider.prepare_native_resident_effect_review_from_original_materials(
      holder,
      journal,
      foreign_binding_context,
      { ..foreign_binding_policy, source_binding_cid: producer_binding_cid, },
    )
    is Err({ issue: Unavailable, pending: None, }),
  )
  assert_true(foreign_binding_context.source_binding_cid(journal) is None)
  let materials = consumer.effect_materials_for_capture().unwrap()
  assert_eq(facts.materials.request, materials.request)
  assert_eq(
    @host.client_effect_local_result_artifact_json(facts.receiver),
    @host.client_effect_local_result_artifact_json(facts.producer.artifact),
  )
  assert_eq(
    @host.client_effect_imported_relation_bodies(facts.imported).length(),
    1,
  )
  assert_eq(
    @publication.publication_contract_identity(facts.producer.invocation),
    @publication.publication_contract_identity(invocation.1),
  )
  assert_eq(
    @publication.run_evidence_value_json(facts.producer.observation),
    @publication.run_evidence_value_json(invocation.0),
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
    facts.materials,
    facts.inputs,
    @resident.resident_retained_consumer_request(holder),
    facts.producer.invocation,
    facts.producer.observation,
    facts.producer,
    facts.receiver,
    facts.imported,
    facts.root_index,
    root_path,
    name,
    context,
    normalization,
    () => prepare(1, 0, 4, 10000),
  )
  assert_true(context.close())
  assert_true(context.close())
  assert_true(context.facts(journal) is None)
  assert_true(context.source_binding_cid(journal) is None)
  assert_true(
    context.capture_result(journal, normalization, 65536, 4096, 64)
    is Err(Unavailable),
  )
  assert_true(consumer.request_for_effect_review(facts.inputs) is None)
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
