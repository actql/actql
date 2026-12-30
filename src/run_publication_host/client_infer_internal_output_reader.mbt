///|
/// An internal receiving port records the real producer read and the
/// completed Model output, without issuing a Result or Manifest.
struct ClientInferInternalOutputReaderOriginal {
  occurrence : ClientInferOccurrence
  read : @execution.ProducerRead
  output : @execution.CompletedOutput
  output_cid : String
  restored_input : (String, String)?
}

///|
pub fn client_infer_internal_output_reader_retained(
  reader : ClientInferInternalOutputReaderOriginal,
) -> Bool {
  @execution.producer_read_available(reader.read) &&
  @execution.completed_output_available(reader.output)
}

///|
pub fn client_infer_internal_output_reader_cid(
  reader : ClientInferInternalOutputReaderOriginal,
) -> String {
  reader.output_cid
}

///|
pub fn client_infer_call_scope_matches_internal_output_reader(
  scope : ClientInferCallScope,
  reader : ClientInferInternalOutputReaderOriginal,
) -> Bool {
  client_infer_occurrence_matches_plan(reader.occurrence, scope.plan) &&
  physical_equal(reader.occurrence.owner, scope.owner) &&
  (match (scope.saved_origin, reader.restored_input) {
    (None, None) =>
      @execution.producer_read_matches_completed_output(
        reader.read,
        scope.input,
      )
    (Some(saved), Some(identity)) =>
      (saved.available)() &&
      @publication.model_input_artifact_relation_identities(scope.artifact) ==
      Some(identity)
    _ => false
  }) &&
  client_infer_internal_output_reader_retained(reader)
}

///|
/// The producer's current completion must be an actual ancestor of the exact
/// checked receiving read. The output receipt supplies only the logical CID
/// of that completion. Its admission contributes the already verified floor.
pub fn verify_client_infer_internal_output_dependency(
  captured : @strategy.CapturedDAG,
  occurrence : ClientInferOccurrence,
  dependency : ClientInferDependencyEdge,
  read : @execution.ProducerRead,
  producer : ClientInferCallScope,
  admission : ClientInferEgressAdmission,
  output : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
  restored_input : @execution.CompletedRelationExportReceipt?,
  declared : @environment.DataClassification,
  max_work : Int32,
) -> Result[
  (ClientInferInternalOutputReaderOriginal, ClientInferEgressDependencyOriginal),
  ClientInferEgressIssue,
] {
  let graph = occurrence.owner.graph
  guard dependency is InternalOperation(edge_index, edge) &&
    physical_equal(occurrence.owner, producer.owner) &&
    @strategy.graph_data_at(graph, edge_index) is Some(original_edge) &&
    physical_equal(edge, original_edge) &&
    @strategy.data_edge_consumer(edge) == occurrence.task &&
    @strategy.data_edge_operation_input(edge) is Some((step, input)) &&
    step == occurrence.step &&
    @strategy.data_edge_input(edge) == input &&
    @execution.producer_read_matches_operation_input(
      read,
      occurrence.preparation,
      step,
      input,
    ) &&
    @execution.producer_read_original_output(read) is Some(receiving_input) &&
    @execution.completed_output_matches_port(
      output,
      producer.plan.occurrence.preparation,
      @pipeline.Step(producer.source_ordinal),
    ) &&
    @strategy.captured_operation_input_matches_model(
      captured,
      graph,
      occurrence.task,
      (step, input),
      @execution.producer_read_source_occurrence(read),
      producer.plan.occurrence.task,
      output,
      occurrence.step,
      max_work,
    ) &&
    @execution.completed_relation_export_is_unprojected(receipt) &&
    @execution.completed_relation_export_matches_output(receipt, output) &&
    client_infer_egress_matches_scope(admission, producer) &&
    client_infer_result_input_inventory_current(producer) else {
    return Err(ForeignOwner)
  }
  let restored = match restored_input {
    None => None
    Some(value) => {
      guard @execution.completed_relation_export_is_unprojected(value) &&
        @execution.completed_relation_export_matches_output(
          value, receiving_input,
        ) else {
        return Err(ForeignOwner)
      }
      Some(
        (
          @execution.logical_relation_cid(
            @execution.completed_relation_export_identity(value),
          ),
          @execution.relation_schema_cid(
            @execution.completed_relation_export_schema_identity(value),
          ),
        ),
      )
    }
  }
  check_client_infer_egress_observation(admission).bind(_ => {
    let reader = {
      occurrence,
      read,
      output,
      output_cid: @execution.logical_relation_cid(
        @execution.completed_relation_export_identity(receipt),
      ),
      restored_input: restored,
    }
    if !client_infer_internal_output_reader_retained(reader) {
      return Err(ForeignOwner)
    }
    Ok(
      (
        reader,
        {
          occurrence,
          input,
          producer: producer.plan,
          actual: admission.classification,
          declared,
          edge: InternalOperation(edge_index, edge),
        },
      ),
    )
  })
}

///|
pub fn client_infer_egress_dependency_classification(
  original : ClientInferEgressDependencyOriginal,
) -> @environment.DataClassification {
  original.actual
}
