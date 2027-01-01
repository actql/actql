///|
priv struct NativeModelPendingEgress {
  selection : @host.ClientInferPendingEgress
  settings : NativeLocalConfigurationSelection
  original : NativeLocalSelectedFile
  policy : NativeModelOutputPolicy
}

///|
priv enum NativeModelHttpEgressSelection {
  NativeEgressReady(@host.ClientInferEgressAdmission, NativeLocalSelectedFile?)
  NativeEgressPending(NativeModelPendingEgress)
}

///|
fn admit_native_model_http_output_policy(
  cursor : @decode.Cursor,
  pending : @host.ClientInferPendingEgress,
  settings : NativeLocalConfigurationSelection,
  original : NativeLocalSelectedFile,
  binding : @publication.RunEvidenceValue,
  response : @environment.ModelResponseProfile,
) -> NativeModelPendingEgress? {
  let count = @host.client_infer_pending_egress_dependency_count(pending)
  guard read_native_model_output_policy(cursor, count) is Some(policy) &&
    policy.matches_receiving(
      pending,
      @environment.model_response_profile_task_cid(response),
      @environment.model_response_profile_identity(response),
      @publication.run_evidence_value_identity(binding),
    ) else {
    return None
  }
  Some({ selection: pending, settings, original, policy, })
}

///|
fn native_model_http_output_declaration_matches(
  declaration : NativeModelOutputDeclaration,
  installation : NativeModelHttpInstallation,
) -> Bool {
  let task = @environment.model_execution_task(installation.execution)
  let (_, _, task_cid) = @environment.model_task_identity(task)
  let (_, schema) = @environment.model_task_schema_cids(task)
  task_cid == declaration.task &&
  schema == declaration.schema &&
  @publication.run_evidence_value_identity(installation.binding) ==
  declaration.binding &&
  @environment.model_response_profile_identity(installation.response) ==
  declaration.profile
}

///|
/// An installation file is retained under one exact dependent occurrence.
/// The same adopted Task may also appear without a Model dependency.
fn native_model_http_output_policy_selected_once(
  installation : NativeModelHttpInstallation,
  occurrences : Array[NativeModelHttpInstallation],
) -> Bool {
  let selected = match installation.run_policy.egress {
    NativeEgressReady(_, selected) => selected
    NativeEgressPending(pending) => Some(pending.original)
  }
  guard selected is Some(file) else { return true }
  let mut matched = false
  for candidate in occurrences {
    guard candidate.run_policy.egress is NativeEgressPending(pending) &&
      physical_equal(pending.original, file) else {
      continue
    }
    if matched ||
      !physical_equal(candidate.capture, installation.capture) ||
      @environment.model_response_profile_task_cid(installation.response) !=
      pending.policy.receiving_task ||
      @environment.model_response_profile_identity(installation.response) !=
      pending.policy.receiving_profile ||
      !pending.policy.declarations.all(declaration => {
        declaration.receiving_binding ==
        @publication.run_evidence_value_identity(installation.binding)
      }) {
      return false
    }
    matched = true
  }
  matched
}

///|
/// Before accepting the compiled Run, bind every declaration to an installed
/// producing occurrence and the exact checked receiving import. The applied
/// settlement and live Reader for these pairs are checked at runtime.
pub fn native_model_http_output_policies_match(
  capture : NativeLocalJournalCapture,
  installations : Array[NativeModelHttpInstallation],
  plans : Array[@host.ClientInferPlanGraph],
) -> Bool {
  if installations.length() != plans.length() {
    return false
  }
  for index, installation in installations {
    guard physical_equal(installation.capture, capture) &&
      native_model_http_output_policy_selected_once(installation, installations) &&
      installation.originals_for(
        @host.client_infer_plan_graph_execution_contract(plans[index]),
      )
      is Some(_) else {
      return false
    }
    guard installation.run_policy.egress is NativeEgressPending(pending) else {
      continue
    }
    if capture.check_original_read_lifetime() is Err(_) ||
      !physical_equal(capture.session.settings, pending.settings) ||
      @environment.model_response_profile_task_cid(installation.response) !=
      pending.policy.receiving_task ||
      @environment.model_response_profile_identity(installation.response) !=
      pending.policy.receiving_profile {
      return false
    }
    let receiving = plans[index]
    if !@host.client_infer_pending_egress_matches(pending.selection, receiving) ||
      @host.check_client_infer_pending_egress_current(pending.selection)
      is Err(_) ||
      !pending.settings.files.any(file => physical_equal(file, pending.original)) {
      return false
    }
    if !pending.matches_original_producers(
        receiving,
        index,
        plans.length(),
        producer => plans[producer],
        (producer, declaration) => {
          native_model_http_output_declaration_matches(
            declaration,
            installations[producer],
          )
        },
      ) {
      return false
    }
    if capture.check_original_read_lifetime() is Err(_) {
      return false
    }
  }
  true
}

///|
priv struct NativeEffectModelDependencyInput {
  artifact : @host.ClientEffectLocalResultArtifact
  manifest : @host.ClientEffectLocalManifest
  exported : @strategy.CapturedEffectLocalResultExport
  evidence : @infer.PreconsumerModelUnitEvidence
}

///|
priv enum NativeModelDependencyInput {
  WholeModelInput(@host.ClientWholeUnitResultInput)
  EffectModelInput(NativeEffectModelDependencyInput)
  InternalModelInput(Int32, @strategy_view.DataEdge, @execution.ProducerRead)
}

///|
fn native_whole_model_dependency_input(
  inputs : NativeWholeModelResultInputs,
  index : Int32,
) -> NativeModelDependencyInput? {
  inputs
  .iter()
  .find_first(value => value.index == index)
  .map(value => WholeModelInput(value))
}

///|
type NativeModelDependencyInputs = Array[NativeModelDependencyInput]

///|
// Capture all real receiver ports before lending the original Journal Read.
// Its saved settlement check does not dispatch an input borrow callback.
fn[P] NativeClientMockModelWork::prepare_model_dependency_inputs(
  self : Self,
  works : Array[NativeClientMockModelWork],
  declared : (Int32) -> NativeModelDependencyInput?,
  dag : @strategy.CapturedDAG,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
  funding : @resources.PreparationDependencyFunding[P],
) -> Result[NativeModelDependencyInputs, NativeClientMockModelIssue] {
  guard self.pending_model_output_policy() is Some(pending) else {
    return Err(Egress(ForeignOwner))
  }
  let count = pending.policy.declarations.length().to_int64()
  guard @execution.preparation_array_representation(1L, count, true)
    is Some(array) &&
    @execution.preparation_representation_cost({
      ..array,
      record_headers: array.record_headers + 2L * count,
      reference_slots: array.reference_slots + 5L * count,
      scalar_words: array.scalar_words + count,
    })
    is Some(bytes) else {
    return Err(Original(ConfigurationLimit))
  }
  match funding.reserve(bytes, bytes) {
    Err(issue) => return Err(model_dependency_funding_issue(issue))
    Ok(_) => ()
  }
  let inputs = Array(capacity=pending.policy.declarations.length())
  for declaration in pending.policy.declarations {
    guard works
      .iter()
      .find_first(producer => {
        let (_, stage, step) = @host.client_infer_occurrence_coordinates(
          producer.graph.occurrence,
        )
        (stage, step) == (declaration.stage, declaration.step)
      })
      is Some(producer) else {
      return Err(Egress(ForeignOwner))
    }
    let input = match
      @host.client_infer_pending_egress_dependency_edge(
        pending.selection,
        self.graph,
        declaration.input,
        producer.graph,
      ) {
      Some(ResultImport) => {
        let input = declared(declaration.input)
        if input is Some(WholeModelInput(_)) {
          // The import proves ancestry. Lend the actual receiving operand
          // before the same retention check reads its prepared slot.
          guard @host.client_infer_occurrence_operand_edge(
              self.graph.occurrence,
              @strategy.captured_dag_graph(dag),
            )
            is Some((index, edge)) &&
            self.borrow_model_dependency_operand(
              dag, index, edge, borrow_managed,
            )
            is Some(_) else {
            return Err(Egress(ForeignOwner))
          }
        }
        input
      }
      Some(InternalOperation(index, edge)) =>
        self
        .borrow_model_dependency_operand(dag, index, edge, borrow_managed)
        .map(read => InternalModelInput(index, edge, read))
      None => None
    }
    guard input is Some(original) else { return Err(Egress(ForeignOwner)) }
    inputs.push(original)
  }
  Ok(inputs)
}

///|
fn NativeClientMockModelWork::borrow_model_dependency_operand(
  self : Self,
  dag : @strategy.CapturedDAG,
  index : Int32,
  edge : @strategy_view.DataEdge,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> @execution.ProducerRead? {
  @strategy.captured_task_input(
    dag,
    @strategy.data_edge_consumer(edge),
    self._retained_limits.identity.wire.max_columns,
    self._retained_limits.identity.wire.max_bytes,
    input_index=@strategy.data_edge_input(edge),
    data_index=index,
    borrow_managed~,
  ).to_option()
}

///|
fn NativeRetainedModelDependencyPort::entry_evidence(
  self : Self,
) -> NativeModelEntryDependencyEvidence? {
  match (self.input, self.reader) {
    (WholeModelInput(original), Some(WholeModelReader(_))) =>
      Some(
        DeclaredResult(
          @host.client_whole_local_result_artifact_cid(original.artifact),
          @host.client_whole_local_result_manifest_cid(original.manifest),
        ),
      )
    (EffectModelInput(original), Some(EffectModelReader(_))) =>
      Some(
        DeclaredResult(
          @host.client_effect_local_result_artifact_cid(original.artifact),
          @host.client_effect_local_manifest_cid(original.manifest),
        ),
      )
    (InternalModelInput(_, edge, _), Some(InternalModelReader(reader))) =>
      match
        (
          @strategy.data_edge_target(edge),
          @strategy.data_edge_operation_input(edge),
        ) {
        (
          @pipeline_typing.Step(producer_step),
          Some((consumer_step, consumer_port)),
        ) =>
          Some(
            InternalOutput(
              {
                producer_task: @strategy.data_edge_producer(edge),
                producer_step,
                consumer_task: @strategy.data_edge_consumer(edge),
                consumer_step,
                consumer_port,
              },
              @host.client_infer_internal_output_reader_cid(reader),
            ),
          )
        _ => None
      }
    _ => None
  }
}

///|
priv struct NativeRetainedModelDependencyPort {
  declaration : NativeModelOutputDeclaration
  producer_index : Int32
  producer : NativeClientMockModelWork
  held : @infer.OutputUse
  input : NativeModelDependencyInput
  mut reader : @infer.ModelDependencyReader?
}

///|
priv struct NativeRetainedModelDependencies {
  inputs : NativeModelDependencyInputs
  ports : Array[NativeRetainedModelDependencyPort]
  producers : Array[NativeCompletedModelDependencyOriginal?]
  mut finish_started : Bool
  mut scope : (
    @host.ClientInferCallScope,
    @publication.BoundModelInvocationScope,
  )?
  mut entry_dependency : NativeModelEntryDependency?
  mut egress : @host.ClientInferEgressAdmission?
  mut entered : NativeDependentModelEnteredOriginal?
}

///|
fn NativeClientMockModelWork::pending_model_output_policy(
  self : Self,
) -> NativeModelPendingEgress? {
  match self.provider_role {
    PortableHttp(http) =>
      if physical_equal(http.installation.capture, self.capture) &&
        http.installation.run_policy.egress is NativeEgressPending(pending) {
        Some(pending)
      } else {
        None
      }
    Mock(_) => self.mock_output_policy
  }
}

///|
fn NativeClientMockModelWork::requires_model_output_dependencies(
  self : Self,
) -> Bool {
  self.pending_model_output_policy() is Some(_)
}

///|
fn native_retained_model_dependency_capacity(
  producers : Int32,
  ports : Int32,
  in_read~ : Bool,
) -> (Int64, Int64)? {
  let producers = producers.to_int64()
  let ports = ports.to_int64()
  guard producers > 0L &&
    ports > 0L &&
    @execution.preparation_array_representation(1L, producers, true)
    is Some(proof_array) &&
    @execution.preparation_array_representation(1L, ports, true)
    is Some(port_array) &&
    @execution.compose_preparation_representation(
      if in_read {
        // The pending Work, snapshot arrays, per-port records and original
        // producer references remain held by the original Journal Read.
        [
          proof_array,
          port_array,
          {
            record_headers: 7L + 2L * ports + 2L * producers,
            reference_slots: 16L + 9L * ports + 3L * producers,
            scalar_words: 5L + 3L * ports,
            owned_utf16_units: 0L,
            owned_wire_bytes: 0L,
          },
        ]
      } else {
        // The original Compute retains Reader and egress members plus the
        // later exact receiving Scope and Entry dependency vectors.
        [
          proof_array,
          port_array,
          port_array,
          {
            record_headers: 13L + 5L * ports,
            reference_slots: 23L + 14L * ports,
            scalar_words: 8L + 6L * ports,
            owned_utf16_units: 142L,
            owned_wire_bytes: 0L,
          },
        ]
      },
    )
    is Some(inventory) &&
    @execution.preparation_representation_cost(inventory) is Some(bytes) else {
    return None
  }
  let block = Int64::max(
    @resources.managed_reference_array_placement(Int64::max(producers, ports)),
    @resources.managed_record_placement(10L, 0L),
  )
  Some((bytes, block))
}

///|
/// Authenticate the durable producers in the original HostRead. The
/// resulting observation does not admit B until its actual Source and Reader
/// originals have been checked in the restored Compute.
fn NativeClientMockModelWork::read_model_output_dependencies_in_original_read(
  self : Self,
  works : Array[NativeClientMockModelWork],
  completions : Array[@infer.OutputUse?],
  inputs : NativeModelDependencyInputs,
  effect_store~ : @publication_store.Store? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.pending_model_output_policy() is Some(pending) &&
    !self.advancing &&
    self.output_dependencies is None &&
    works.length() == completions.length() &&
    self.model_dependency_boundaries_current(pending) &&
    pending.policy.declarations.length() == inputs.length() &&
    pending.policy.declarations.length() ==
    @host.client_infer_pending_egress_dependency_count(pending.selection) else {
    return Err(Egress(ForeignOwner))
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let count = pending.policy.declarations.length()
  guard native_retained_model_dependency_capacity(
      works.length(),
      count,
      in_read=true,
    )
    is Some((bytes, block)) else {
    return Err(Original(ConfigurationLimit))
  }
  match self.capture.fund_model_http_material_in_original_read(bytes, block) {
    Ok(_) => ()
    Err(issue) => return Err(Transport(issue))
  }
  let ports : Array[NativeRetainedModelDependencyPort] = Array(capacity=count)
  // Snapshot all participants before observing any output or Reader.
  for index, declaration in pending.policy.declarations {
    let input = inputs[index]
    guard self.select_model_output_dependency_original(
        pending, declaration, works, completions, effect_store,
      )
      is Some((producer_index, producer, held)) else {
      return Err(Egress(ForeignOwner))
    }
    ports.push({
      declaration,
      producer_index,
      producer,
      held,
      input,
      reader: None,
    })
  }
  let staged : NativeRetainedModelDependencies = {
    inputs,
    ports,
    producers: Array::make(works.length(), None),
    finish_started: false,
    scope: None,
    entry_dependency: None,
    egress: None,
    entered: None,
  }
  let limit = Int64::min(self.capture.max_snapshot_bytes, 1048576L).to_int()
  for port in ports {
    if staged.producers[port.producer_index] is Some(_) {
      continue
    }
    match
      port.producer.read_completed_model_dependency_in_original_read(
        port.held,
        limit,
        port.input,
        effect_store~,
      ) {
      Err(issue) => return Err(issue)
      Ok(original) => staged.producers[port.producer_index] = Some(original)
    }
  }
  match self.capture.check_current_in_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  guard self.model_dependency_boundaries_current(pending) &&
    self.output_dependencies is None &&
    native_retained_model_dependencies_match(staged, works, completions, inputs) else {
    return Err(Egress(ForeignOwner))
  }
  self.output_dependencies = Some(staged)
  Ok(())
}

///|
/// Values and captured File Work use the same original scheduled Read to
/// authenticate the settled producer, then return to their own funded Compute.
fn[P] NativeClientMockModelWork::stage_model_output_dependencies(
  self : Self,
  operation : NativeLocalStoreOperation,
  works : Array[NativeClientMockModelWork],
  completions : Array[@infer.OutputUse?],
  declared : (Int32) -> NativeModelDependencyInput?,
  dag : @strategy.CapturedDAG,
  borrow : @strategy.CapturedManagedRelationRead?,
  store : @publication_store.Store?,
  funding : @resources.PreparationDependencyFunding[P],
) -> Result[Unit, NativeClientMockModelIssue] {
  self
  .prepare_model_dependency_inputs(works, declared, dag, borrow, funding)
  .bind(originals => {
    self
    .with_scheduled_model_original_read(
      operation,
      () => {
        self.read_model_output_dependencies_in_original_read(
          works,
          completions,
          originals,
          effect_store=store,
        )
      },
      issue => Start(OriginalOperation(OriginalOperation(None, issue))),
    )
    .bind(_ => {
      self.finish_model_output_dependencies_after_original_read(
        works, completions, originals, dag, funding,
      )
    })
  })
}

///|
fn NativeClientMockModelWork::model_dependency_boundaries_current(
  self : Self,
  pending : NativeModelPendingEgress,
) -> Bool {
  !self.closing &&
  !self.closed &&
  !self.open_attempted &&
  self.pending_model_output_policy() is Some(selected) &&
  physical_equal(selected, pending) &&
  physical_equal(self.capture.session.settings, pending.settings) &&
  pending.settings.files.any(file => physical_equal(file, pending.original)) &&
  @host.client_infer_pending_egress_matches(pending.selection, self.graph)
}

///|
/// The real retained File Sources can be observed once the original Compute
/// has resumed. Resolve exactly the already authenticated producers and
/// staged Readers here, before the receiving task registers or opens.
fn[P] NativeClientMockModelWork::finish_model_output_dependencies_after_original_read(
  self : Self,
  works : Array[NativeClientMockModelWork],
  completions : Array[@infer.OutputUse?],
  inputs : NativeModelDependencyInputs,
  dag : @strategy.CapturedDAG,
  funding : @resources.PreparationDependencyFunding[P],
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.pending_model_output_policy() is Some(pending) &&
    self.output_dependencies is Some(staged) &&
    !self.advancing &&
    !staged.finish_started &&
    self.model_dependency_boundaries_current(pending) &&
    native_retained_model_dependencies_match(staged, works, completions, inputs) else {
    return Err(Egress(ForeignOwner))
  }
  self.advancing = true
  staged.finish_started = true
  defer {
    self.advancing = false
  }
  let count = staged.ports.length()
  guard native_retained_model_dependency_capacity(
      works.length(),
      count,
      in_read=false,
    )
    is Some((bytes, _)) else {
    return Err(Original(ConfigurationLimit))
  }
  match funding.reserve(bytes, bytes) {
    Err(issue) => return Err(model_dependency_funding_issue(issue))
    Ok(_) => ()
  }
  guard self.model_dependency_boundaries_current(pending) &&
    self.output_dependencies is Some(current) &&
    physical_equal(current, staged) else {
    return Err(Egress(ForeignOwner))
  }
  let resolved = self.resolve_model_output_dependencies(
    pending, staged, dag, funding,
  )
  guard resolved is Ok(egress) else { return resolved.map(_ => ()) }
  guard self.model_dependency_boundaries_current(pending) &&
    self.output_dependencies is Some(current) &&
    physical_equal(current, staged) &&
    native_retained_model_dependency_readers_current(staged) &&
    native_retained_model_dependencies_match(staged, works, completions, inputs) else {
    return Err(Egress(ForeignOwner))
  }
  staged.egress = Some(egress)
  Ok(())
}

///|
fn[P] NativeClientMockModelWork::resolve_model_output_dependencies(
  self : Self,
  pending : NativeModelPendingEgress,
  staged : NativeRetainedModelDependencies,
  dag : @strategy.CapturedDAG,
  funding : @resources.PreparationDependencyFunding[P],
) -> Result[@host.ClientInferEgressAdmission, NativeClientMockModelIssue] {
  let members = Array(capacity=staged.ports.length())
  for port in staged.ports {
    guard staged.producers.get(port.producer_index) is Some(Some(original)) &&
      physical_equal(original.producer, port.producer) &&
      physical_equal(original.held, port.held) &&
      @publication.model_invocation_scope_provider_cid(original.scope) ==
      port.declaration.binding else {
      return Err(Egress(ForeignOwner))
    }
    let (reader, proof, classification) = match
      self.resolve_model_output_dependency(port, dag, funding) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if original.classification is Some(prior) && prior != classification {
      return Err(Egress(ChangedObservation))
    }
    original.classification = Some(classification)
    port.reader = Some(reader)
    members.push(proof)
  }
  @host.resolve_client_infer_pending_egress(
    pending.selection,
    self.graph,
    members,
    () => self.model_output_dependency_egress_current(staged),
  ).map_err(issue => NativeClientMockModelIssue::Egress(issue))
}

///|
fn[P] NativeClientMockModelWork::resolve_model_output_dependency(
  self : Self,
  port : NativeRetainedModelDependencyPort,
  dag : @strategy.CapturedDAG,
  funding : @resources.PreparationDependencyFunding[P],
) -> Result[
  (
    @infer.ModelDependencyReader,
    @host.ClientInferEgressDependencyOriginal,
    @environment.DataClassification,
  ),
  NativeClientMockModelIssue,
] {
  let occurrence = self.graph.occurrence
  let input = port.declaration.input
  let declared = port.declaration.classification
  match port.input {
    WholeModelInput(original) => {
      let { artifact, manifest, .. } = original
      guard original.index == input &&
        @host.retain_client_infer_whole_result_reader(occurrence, original)
        is Some(reader) else {
        return Err(Egress(ForeignOwner))
      }
      @infer.original_whole_model_egress(
        port.held,
        port.producer.compiled,
        port.producer.definition,
        port.producer.graph,
        artifact,
        manifest,
      )
      .map_err(issue => NativeClientMockModelIssue::Egress(issue))
      .bind(producer => {
        guard @host.client_infer_whole_egress_dependency_original(
            reader, producer, declared,
          )
          is Some(proof) else {
          return Err(Egress(ForeignOwner))
        }
        Ok(
          (
            WholeModelReader(reader),
            proof,
            @host.client_whole_model_egress_original_classification(producer),
          ),
        )
      })
    }
    EffectModelInput(original) => {
      guard @infer.preconsumer_model_unit_output_matches(
          original.evidence,
          port.held,
          port.producer.graph,
        ) &&
        @host.prepare_client_infer_effect_result_reader(
          occurrence,
          input,
          original.artifact,
          original.manifest,
        )
        is Some(reader) else {
        return Err(Egress(ForeignOwner))
      }
      @infer.preconsumer_effect_model_egress_original(
        original.evidence,
        port.held,
        original.exported,
        original.artifact,
        original.manifest,
      )
      .map_err(issue => NativeClientMockModelIssue::Egress(issue))
      .bind(producer => {
        guard @host.client_infer_effect_egress_dependency_original(
            reader, producer, declared,
          )
          is Some(proof) else {
          return Err(Egress(ForeignOwner))
        }
        Ok(
          (
            EffectModelReader(reader),
            proof,
            @host.client_effect_model_egress_original_classification(producer),
          ),
        )
      })
    }
    InternalModelInput(index, edge, read) => {
      let producer = port.producer
      guard @infer.borrow_original_model_observation_relations(
          port.held,
          producer.compiled,
          producer.definition,
          producer.graph,
        )
        is Some((_, output)) else {
        return Err(Egress(ForeignOwner))
      }
      let limits = producer._retained_limits
      let receipt = match
        scan_model_dependency_output(
          output,
          limits.output_rows,
          limits.output_values,
          limits.identity,
          funding,
          0L,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      defer @execution.cancel_completed_relation_export_receipt(receipt)
      let restored = if self.resumption.bind(resumed => resumed.input())
        is Some(_) {
        guard @execution.producer_read_original_output(read) is Some(input) &&
          @execution.completed_relation_export_retained_capacity(receipt)
          is Some(held) else {
          return Err(Egress(ForeignOwner))
        }
        let limits = self._retained_limits
        match
          scan_model_dependency_output(
            input,
            limits.identity.rows,
            limits.input.rows.output_values,
            limits.identity,
            funding,
            @execution.execution_capacity_execution_bytes(held),
          ) {
          Ok(value) => Some(value)
          Err(issue) => return Err(issue)
        }
      } else {
        None
      }
      defer (if restored is Some(value) {
        @execution.cancel_completed_relation_export_receipt(value)
      })
      @infer.original_internal_model_egress(
        port.held,
        producer.compiled,
        producer.definition,
        producer.graph,
        dag,
        occurrence,
        InternalOperation(index, edge),
        read,
        receipt,
        restored,
        declared,
        self._retained_limits.input.max_work,
      )
      .map_err(issue => NativeClientMockModelIssue::Egress(issue))
      .map(pair => {
        let (reader, proof) = pair
        (
          InternalModelReader(reader),
          proof,
          @host.client_infer_egress_dependency_classification(proof),
        )
      })
    }
  }
}

///|
// Reuse the current observed Account and clock from the receiving Work.
// Each producing Work keeps its original Raw registration and deadline.
fn NativeClientMockModelWork::model_output_dependency_issuers_current(
  self : Self,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
) -> Bool {
  guard self.requires_model_output_dependencies() else { return true }
  guard self.output_dependencies is Some(staged) else { return false }
  for item in staged.producers {
    guard item is Some(original) else { continue }
    let producer = original.producer
    if original.raw_read is Some(read) {
      guard producer.resumption is Some(resumed) &&
        resumed.mode is SettledPredecessor(previous) &&
        producer.provider_role is PortableHttp(upstream) &&
        upstream.registration is None &&
        producer.admission is None &&
        producer.scope is Some(scope) &&
        physical_equal(scope, original.scope) &&
        previous.check_predecessor(account, at) is Ok(_) &&
        read.check_at(account, at) is Ok(_) else {
        return false
      }
      continue
    }
    guard producer.admission is Some(dispatch) else { return false }
    match producer.provider_role {
      PortableHttp(upstream) =>
        if !(upstream.registration is Some(registration) &&
          @host.client_model_raw_capture_matches(
            registration,
            dispatch,
            original.scope,
          ) &&
          @host.check_client_model_raw_capture_at(registration, account, at)
          is Ok(_)) {
          return false
        }
      Mock(profile) =>
        if !(@environment.model_mock_profile_current(profile) &&
          @host.check_client_infer_dispatch_current_at(dispatch, account, at)
          is Ok(_)) {
          return false
        }
    }
  }
  true
}

///|
fn NativeClientMockModelWork::model_output_dependency_egress_current(
  self : Self,
  original : NativeRetainedModelDependencies,
) -> Bool {
  guard self.output_dependencies is Some(staged) &&
    physical_equal(staged, original) &&
    staged.egress is Some(_) &&
    self.current_step() is Ok((account, at)) &&
    self.model_output_dependency_issuers_current(account, at) else {
    return false
  }
  native_retained_model_dependency_readers_current(staged) &&
  native_retained_model_dependency_producers_current(staged)
}

///|
fn native_retained_model_dependency_readers_current(
  staged : NativeRetainedModelDependencies,
) -> Bool {
  staged.ports.all(port => {
    match port.reader {
      Some(WholeModelReader(reader)) =>
        @host.client_infer_whole_result_reader_retained(reader)
      Some(EffectModelReader(reader)) =>
        @host.client_infer_effect_result_reader_retained(reader)
      Some(InternalModelReader(reader)) =>
        @host.client_infer_internal_output_reader_retained(reader)
      None => false
    }
  })
}

///|
// Recheck all frozen pairs after the last callback. Earlier pairs may have
// been revoked during a later point read, even if their arrays are unchanged.
fn native_retained_model_dependencies_match(
  staged : NativeRetainedModelDependencies,
  works : Array[NativeClientMockModelWork],
  completions : Array[@infer.OutputUse?],
  inputs : NativeModelDependencyInputs,
) -> Bool {
  if !physical_equal(staged.inputs, inputs) ||
    works.length() != staged.producers.length() ||
    works.length() != completions.length() {
    return false
  }
  for index, port in staged.ports {
    guard works.get(port.producer_index) is Some(producer) &&
      physical_equal(producer, port.producer) &&
      completions.get(port.producer_index) is Some(Some(held)) &&
      physical_equal(held, port.held) &&
      inputs.get(index) is Some(input) &&
      physical_equal(port.input, input) else {
      return false
    }
  }
  native_retained_model_dependency_producers_current(staged)
}

///|
fn native_retained_model_dependency_producers_current(
  staged : NativeRetainedModelDependencies,
) -> Bool {
  for proof in staged.producers {
    guard proof is Some(original) else { continue }
    let producer = original.producer
    let held = original.held
    guard !producer.closing &&
      !producer.closed &&
      !producer.advancing &&
      producer.active is Some(active) &&
      physical_equal(active, held.owner) &&
      producer.scope is Some(scope) &&
      physical_equal(scope, original.scope) &&
      @infer.output(held) is Some(_) &&
      @infer.stopped_attempt_count(active) == Some(original.slots.length()) else {
      return false
    }
    for index, (slot, _, _, _) in original.slots {
      if @infer.stopped_attempt_slot(active, index) != Some(slot) {
        return false
      }
    }
  }
  true
}

///|
/// Lend the exact staged Reader to the existing completed-prefix issuer.
pub fn NativeClientMockModelWork::model_output_dependency_reader(
  self : Self,
  input : Int32,
) -> @host.ClientInferWholeResultReaderOriginal? {
  guard self.output_dependencies is Some(staged) && staged.egress is Some(_) else {
    return None
  }
  for port in staged.ports {
    if port.declaration.input == input &&
      port.reader is Some(WholeModelReader(reader)) {
      return Some(reader)
    }
  }
  None
}

///|
fn native_retained_model_dependency_call_scope_matches(
  active : @infer.Execution,
  staged : NativeRetainedModelDependencies,
  scope : @host.ClientInferCallScope,
) -> Bool {
  @host.client_infer_result_input_inventory_current(scope) &&
  staged.ports.all(port => {
    port.reader is Some(reader) &&
    active.matches_result_reader(scope, port.declaration.input, reader)
  }) &&
  native_retained_model_dependency_producers_current(staged)
}

///|
fn NativeClientMockModelWork::bind_model_output_dependency_scope(
  self : Self,
  scope : @host.ClientInferCallScope,
  bound : @publication.BoundModelInvocationScope,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.requires_model_output_dependencies() else { return Ok(()) }
  guard self.output_dependencies is Some(staged) &&
    staged.egress is Some(_) &&
    staged.scope is None &&
    staged.entry_dependency is None &&
    self.active is Some(active) &&
    native_retained_model_dependency_call_scope_matches(active, staged, scope) else {
    return Err(Egress(ForeignOwner))
  }
  let provider = @publication.model_invocation_scope_provider_cid(bound)
  if !staged.ports.all(port => port.declaration.receiving_binding == provider) {
    return Err(Egress(ForeignOwner))
  }
  let ports : Array[NativeModelEntryDependencyPort] = Array(
    capacity=staged.ports.length(),
  )
  for port in staged.ports {
    guard staged.producers.get(port.producer_index) is Some(Some(original)) &&
      port.entry_evidence() is Some(evidence) else {
      return Err(Egress(ForeignOwner))
    }
    ports.push({
      input: port.declaration.input,
      stage: port.declaration.stage,
      step: port.declaration.step,
      evidence,
      producer_scope: @publication.model_invocation_scope_cid(original.scope),
    })
  }
  let producers : Array[NativeModelEntryDependencyProducer] = Array(
    capacity=staged.producers.length(),
  )
  for proof in staged.producers {
    if proof is Some(original) {
      producers.push({
        scope: @publication.model_invocation_scope_cid(original.scope),
        slots: original.slots,
      })
    }
  }
  staged.entry_dependency = Some({
    scope: @publication.model_invocation_scope_cid(bound),
    ports,
    producers,
  })
  staged.scope = Some((scope, bound))
  Ok(())
}

///|
// Settlement borrows the same immutable dependency original as Entry. A
// completed transfer does not have to reacquire its live dispatch permission.
fn NativeClientMockModelWork::model_entry_dependency(
  self : Self,
  scope_cid : String,
) -> Result[NativeModelEntryDependency?, NativeClientRunJournalIssue] {
  guard self.requires_model_output_dependencies() else { return Ok(None) }
  guard self.output_dependencies is Some(staged) &&
    staged.scope is Some((_, bound)) &&
    self.scope is Some(original) &&
    physical_equal(original, bound) &&
    staged.entry_dependency is Some(dependency) &&
    dependency.scope == scope_cid else {
    return Err(ForeignRun)
  }
  Ok(Some(dependency))
}

///|
// The existing dispatch observer calls this before Entry and the final
// transport start. Physical currentness still belongs to the original Read.
fn NativeClientMockModelWork::model_output_dependency_scope_current(
  self : Self,
) -> Bool {
  guard self.requires_model_output_dependencies() else { return true }
  self.output_dependencies is Some(staged) &&
  staged.scope is Some((scope, bound)) &&
  self.active is Some(active) &&
  @infer.call_scope(active) is Some(actual) &&
  physical_equal(actual, scope) &&
  self.scope is Some(current) &&
  physical_equal(bound, current) &&
  native_retained_model_dependency_call_scope_matches(active, staged, scope)
}

///|
pub fn NativeClientMockModelWork::check_model_output_dependency_ports(
  self : Self,
  works : Array[NativeClientMockModelWork],
  completions : Array[@infer.OutputUse?],
  inputs : NativeWholeModelResultInputs,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.requires_model_output_dependencies() else { return Ok(()) }
  guard !self.closing &&
    !self.closed &&
    !self.open_attempted &&
    !self.advancing &&
    self.output_dependencies is Some(staged) &&
    staged.egress is Some(_) &&
    native_retained_model_dependency_readers_current(staged) &&
    native_retained_model_dependencies_match(
      staged,
      works,
      completions,
      staged.inputs,
    ) &&
    staged.ports.all(port => {
      match port.input {
        WholeModelInput(original) =>
          original.index == port.declaration.input &&
          inputs.any(value => physical_equal(original, value))
        _ => true
      }
    }) else {
    return Err(Egress(ForeignOwner))
  }
  Ok(())
}

///|
fn NativeClientMockModelWork::select_model_output_dependency_original(
  self : Self,
  pending : NativeModelPendingEgress,
  declaration : NativeModelOutputDeclaration,
  works : Array[NativeClientMockModelWork],
  completions : Array[@infer.OutputUse?],
  effect_store : @publication_store.Store?,
) -> (Int32, NativeClientMockModelWork, @infer.OutputUse)? {
  let mut selected = None
  for index, producer in works {
    let (_, stage, step) = @host.client_infer_occurrence_coordinates(
      producer.graph.occurrence,
    )
    if stage != declaration.stage || step != declaration.step {
      continue
    }
    guard selected is None &&
      !physical_equal(producer, self) &&
      !producer.closing &&
      !producer.closed &&
      !producer.advancing &&
      physical_equal(producer.capture, self.capture) &&
      physical_equal(producer.request, self.request) &&
      physical_equal(producer.compiled, self.compiled) &&
      physical_equal(producer.definition, self.definition) &&
      self.model_dependency_producer_matches(
        producer, declaration, effect_store,
      ) &&
      @host.client_infer_pending_egress_dependency_matches(
        pending.selection,
        self.graph,
        declaration.input,
        producer.graph,
      ) &&
      producer.active is Some(active) &&
      completions.get(index) is Some(Some(held)) &&
      physical_equal(held.owner, active) else {
      return None
    }
    selected = Some((index, producer, held))
  }
  selected
}

///|
fn NativeClientMockModelWork::model_dependency_producer_matches(
  self : Self,
  producer : NativeClientMockModelWork,
  declaration : NativeModelOutputDeclaration,
  effect_store : @publication_store.Store?,
) -> Bool {
  match (self.provider_role, producer.provider_role) {
    (PortableHttp(receiver), PortableHttp(upstream)) =>
      physical_equal(upstream.installation.capture, self.capture) &&
      physical_equal(upstream.store, receiver.store) &&
      upstream.output_used &&
      native_model_http_output_declaration_matches(
        declaration,
        upstream.installation,
      )
    (Mock(_), Mock(_)) =>
      effect_store is Some(_) &&
      producer.mock_output_declaration_matches(declaration)
    _ => false
  }
}

///|
/// The earlier Work retains Raw metadata only for an already selected
/// downstream use. This flag does not admit the downstream call.
fn native_model_http_output_is_used(
  installation : NativeModelHttpInstallation,
  plan : @host.ClientInferPlanGraph,
  receivers : Array[NativeModelHttpInstallation],
) -> Bool {
  let (_, stage, step) = @host.client_infer_occurrence_coordinates(
    plan.occurrence,
  )
  let task = @environment.model_execution_task(installation.execution)
  let (_, _, task_cid) = @environment.model_task_identity(task)
  let (_, schema) = @environment.model_task_schema_cids(task)
  let binding = @publication.run_evidence_value_identity(installation.binding)
  let profile = @environment.model_response_profile_identity(
    installation.response,
  )
  receivers.any(receiver => {
    physical_equal(receiver.capture, installation.capture) &&
    receiver.run_policy.egress is NativeEgressPending(pending) &&
    pending.policy.declarations.any(declaration => {
      declaration.stage == stage &&
      declaration.step == step &&
      declaration.task == task_cid &&
      declaration.schema == schema &&
      declaration.binding == binding &&
      declaration.profile == profile
    })
  })
}

///|
fn model_dependency_funding_issue(
  issue : @resources.PreparationCapacityIssue,
) -> NativeClientMockModelIssue {
  match issue {
    InvalidExtent => Original(ConfigurationLimit)
    _ => Start(InstalledRun(@local.Preparation(issue)))
  }
}

///|
fn[P] cover_model_dependency_scan(
  funding : @resources.PreparationDependencyFunding[P],
  coexisting_execution : Int64,
  capacity : @execution.ExecutionCapacity?,
) -> Result[@execution.ExecutionCapacity, NativeClientMockModelIssue] {
  guard capacity is Some(capacity) &&
    @execution.checked_preparation_add_product(
      coexisting_execution,
      @execution.execution_capacity_execution_bytes(capacity),
      1L,
    )
    is Some(execution) else {
    return Err(Original(ConfigurationLimit))
  }
  funding
  .reserve(0L, execution)
  .map(_ => capacity)
  .map_err(model_dependency_funding_issue)
}

///|
// Scan the actual immutable completion with its original Model identity
// limits. Temporary construction is covered before each scanner operation.
fn[P] scan_model_dependency_output(
  output : @execution.CompletedOutput,
  rows : Int32,
  values : @execution.ValueLimits,
  identity : @infer.IdentityLimits,
  funding : @resources.PreparationDependencyFunding[P],
  coexisting_execution : Int64,
) -> Result[
  @execution.CompletedRelationExportReceipt,
  NativeClientMockModelIssue,
] {
  if cover_model_dependency_scan(
      funding,
      coexisting_execution,
      @execution.completed_relation_identity_scan_start_construction_capacity(
        output,
        retain_body=false,
      ),
    )
    is Err(issue) {
    return Err(issue)
  }
  let scan = match
    @execution.start_completed_relation_identity_scan(
      output,
      rows,
      values,
      identity.wire,
      identity.logical_wire,
      identity.schema,
      identity.work,
      identity.workspace,
      incremental_metadata=true,
      retain_body=false,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Model(@infer.IdentityExport(issue)))
  }
  defer @execution.cancel_completed_relation_identity_scan(scan) |> ignore
  while true {
    let frame = match
      cover_model_dependency_scan(
        funding,
        coexisting_execution,
        @execution.completed_relation_identity_scan_next_construction_capacity(
          scan,
        ),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match
      @execution.advance_completed_relation_identity_scan(
        scan,
        @local.whole_file_current_work(),
        construction_capacity=Some(frame),
      ) {
      Ok((false, _)) => ()
      Ok((true, _)) => break
      Err(issue) => return Err(Model(@infer.IdentityExport(issue)))
    }
  }
  if cover_model_dependency_scan(
      funding,
      coexisting_execution,
      @execution.completed_relation_identity_scan_next_construction_capacity(
        scan,
      ),
    )
    is Err(issue) {
    return Err(issue)
  }
  @execution.finish_completed_relation_identity_scan(scan).map_err(issue => {
    Model(@infer.IdentityExport(issue))
  })
}
