///|
fn[ScopeIssue] prepare_effect_model_observation(
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  work : NativeClientMockModelWork,
  works : Array[NativeClientMockModelWork],
  plans : Array[@host.ClientInferPlanGraph],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  generations~ : Array[@host.ClientSerializationGeneration],
) -> Unit raise Error {
  guard physical_equal(operation.receiver.capture, journal) &&
    physical_equal(work.capture, journal) &&
    operation.sqlite_original() is Ok(original) &&
    store.matches_original_operation(original) else {
    raise NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelObservationUnavailable",
      ForeignOriginal,
    )
  }
  ports.with_request(journal, () => {
    match
      work.prepare_owned_model_run_observation(
        works,
        plans,
        effect_group=true,
        effect_store=Some(store),
        generations~,
      ) {
      Err(issue) =>
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelObservationUnavailable", issue,
        )
      Ok(_) => ()
    }
  })
  let mut complete = false
  while !complete {
    complete = ports.with_request(journal, () => {
      match work.advance_observation() {
        Err(issue) =>
          raise NativeLocalFileEffectModelIssue::Step(
            "LocalOriginalModelObservationUnavailable", issue,
          )
        Ok(value) => {
          if value && work.observation_original() is None {
            refuse_model_effect_input(
              "LocalOriginalModelObservationUnavailable",
            )
          }
          value
        }
      }
    })
  }
}

///|
/// The same Native Work converts its complete raw outcomes after durable
/// Model settlement and retains the original issuer. The final Result/suffix
/// cannot stand in for this observation; no Model or Source is redispatched.
fn[ScopeIssue] finish_local_effect_model_observation(
  journal : NativeLocalJournalCapture,
  work : NativeClientMockModelWork,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  ports.with_request(journal, () => {
    match work.prepare_local_observation() {
      Err(issue) =>
        raise NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelLocalObservationUnavailable", issue,
        )
      Ok(_) => ()
    }
  })
  let mut complete = false
  while !complete {
    complete = ports.with_request(journal, () => {
      match work.advance_local_observation() {
        Err(issue) =>
          raise NativeLocalFileEffectModelIssue::Step(
            "LocalOriginalModelLocalObservationUnavailable", issue,
          )
        Ok(done) => done
      }
    })
  }
}

///|
/// Fill the observations from the same Run issuer. Reuse any retained
/// preconsumer receipt, with its own Work and output use.
fn[ScopeIssue] NativeLocalFileEffectWork::collect_local_effect_model_unit_observations(
  self : Self,
  journal : NativeLocalJournalCapture,
  work : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Array[@infer.LocalModelObservation] raise Error {
  guard work.observation is Some(issuer) &&
    self._retained_local_model_observations.is_empty() else {
    refuse_model_effect_input("LocalOriginalModelLocalObservationUnavailable")
  }
  let (_, unit, _) = @host.client_infer_plan_graph_coordinates(work.graph)
  let wire = work._retained_limits.identity.wire
  let preconsumer = self
    .retained_model_source_unit(unit)
    .bind(held => {
      match held.original {
        Some(CompletedModel(original, _)) => Some(original)
        _ => None
      }
    })
  let values = []
  let report = ports.report_proposal
  for original in models {
    let (_, actual_unit, _) = @host.client_infer_plan_graph_coordinates(
      original.graph,
    )
    if actual_unit != unit {
      continue
    }
    if original.local_observation is None {
      let is_owner = physical_equal(original, work)
      let original_output = if is_owner {
        self.model_use
      } else {
        original.effect_model_output
      }
      let output = original_output.require_original_effect_model_source_input()
      if preconsumer is Some(before) {
        ports.with_request(journal, () => {
          guard @infer.original_local_model_observation_from_unit(
              before, output, issuer,
            )
            is Some(observation) else {
            refuse_model_effect_input(
              "LocalOriginalModelLocalObservationUnavailable",
            )
          }
          original.local_observation = Some(observation)
        })
      } else if is_owner {
        finish_local_effect_model_observation(journal, work, ports)
      } else {
        if original.local_receipt is None {
          ports.with_request(journal, () => {
            original.start_effect_model_unit_receipt(output, report)
          })
          while !ports.with_request(journal, () => {
                  original.advance_effect_model_unit_receipt(
                    output,
                    wire.max_bytes,
                    report,
                  )
                }) {
            ()
          }
        }
        ports.with_request(journal, () => {
          let receipt = original.local_receipt.require_original_effect_model_source_input()
          guard @infer.issue_original_local_model_observation_from_scope(
              output,
              issuer,
              receipt,
              wire.max_bytes,
              wire.max_nodes,
              wire.max_depth,
            )
            is Some(observation) else {
            refuse_model_effect_input(
              "LocalOriginalModelLocalObservationUnavailable",
            )
          }
          original.local_observation = Some(observation)
        })
      }
    }
    guard original.local_observation is Some(value) &&
      original.local_observation_original() is Some(body) &&
      original.local_observation_dependency_originals() is Some(dependencies) else {
      refuse_model_effect_input("LocalOriginalModelLocalObservationUnavailable")
    }
    self._retained_local_model_observations.push((body, dependencies))
    values.push(value)
  }
  values
}
