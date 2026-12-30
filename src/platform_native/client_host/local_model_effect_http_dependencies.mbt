///|
/// Lend the retained publisher Unit from the same Effect DAG to the receiving
/// Model's existing pending admission. Only the Store Read observes saved
/// response evidence. The original Request resolves the already authenticated port.
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_effect_model_dependencies(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  captured : @strategy.CapturedEffectRunDAG,
  borrowed : @strategy.CapturedManagedRelationRead?,
  models : Array[NativeClientMockModelWork],
  work : NativeClientMockModelWork,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  guard work.pending_model_output_policy() is Some(pending) &&
    physical_equal(operation.receiver.capture, journal) &&
    operation.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) &&
    (match work.provider_role {
      PortableHttp(_) => work.owns_original_model_store(operation)
      Mock(_) => physical_equal(work.capture, journal)
    }) else {
    refuse_model_effect_input("LocalOriginalModelDependencyUnavailable")
  }
  let fund = quote => {
    @local.reserve_effect_unit_publication_capacity(
      run,
      self._retained_plan,
      self.first.request,
      quote,
    )
    is Ok(_)
  }
  let (inputs, completions) = ports.with_request(journal, () => {
    let count = pending.policy.declarations.length().to_int64()
    guard @execution.preparation_array_representation(
        2L,
        count + models.length().to_int64(),
        true,
      )
      is Some(arrays) &&
      @execution.compose_preparation_representation([
        arrays,
        {
          record_headers: count + 2L,
          reference_slots: 4L * count + 3L,
          scalar_words: count,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        },
      ])
      is Some(inventory) &&
      @execution.preparation_representation_cost(inventory) is Some(bytes) &&
      @execution.execution_capacity(bytes, bytes) is Some(quote) &&
      fund(quote) else {
      raise NativeLocalFileEffectModelIssue::Work(Original(ConfigurationLimit))
    }
    let occurrence = work.graph.occurrence
    let declared = ordinal => {
      guard @host.client_infer_occurrence_result_import_at(occurrence, ordinal)
        is Some((unit, name)) &&
        self.retained_model_source_unit(unit) is Some(original) &&
        original.original is Some(CompletedModel(evidence, _, _)) &&
        original.manifest is Some(manifest) &&
        retained_effect_model_unit_result(captured, original, name)
        is Some(result) &&
        result.artifact is Some(artifact) &&
        result.exported is Some(exported) else {
        return None
      }
      Some(EffectModelInput({ artifact, manifest, exported, evidence, }))
    }
    (
      require_model_effect_step(
        work.prepare_model_dependency_inputs(
          models,
          declared,
          @strategy.captured_effect_run_dag(captured),
          borrowed,
          fund,
        ),
      ),
      models.map(model => model.effect_model_output),
    )
  })
  // File Effects already return to the original Read after each Model turn.
  // Read the saved response there before entering the receiving Request turn.
  require_model_effect_step(
    work.read_model_output_dependencies_in_original_read(
      models,
      completions,
      inputs,
      effect_store=Some(store),
    ),
  )
  ports.with_request(journal, () => {
    require_model_effect_step(
      work.finish_model_output_dependencies_after_original_read(
        models,
        completions,
        inputs,
        fund,
        capacity => {
          @execution.execution_capacity(
            0L,
            @execution.execution_capacity_execution_bytes(capacity),
          )
          .map(fund)
          .unwrap_or(false)
        },
      ),
    )
  })
}
