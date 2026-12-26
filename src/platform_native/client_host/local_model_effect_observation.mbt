///|
fn[ScopeIssue] prepare_effect_model_observation(
  journal : NativeLocalJournalCapture,
  work : NativeClientMockModelWork,
  works : Array[NativeClientMockModelWork],
  plans : Array[@host.ClientInferPlanGraph],
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  ports.with_request(journal, () => {
    match work.prepare_model_run_observation(works, plans, effect_group=true) {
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
fn[ScopeIssue] NativeLocalFileEffectWork::retain_local_effect_model_observation(
  self : Self,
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
        Ok(done) => {
          if done {
            self._retained_local_model_observation = Some(
              work
              .local_observation_original()
              .unwrap_or_else(() => {
                refuse_model_effect_input(
                  "LocalOriginalModelLocalObservationUnavailable",
                )
              }),
            )
            self._retained_local_model_dependencies = Some(
              work
              .local_observation_dependency_originals()
              .unwrap_or_else(() => {
                refuse_model_effect_input(
                  "LocalOriginalModelLocalObservationUnavailable",
                )
              }),
            )
          }
          done
        }
      }
    })
  }
}
