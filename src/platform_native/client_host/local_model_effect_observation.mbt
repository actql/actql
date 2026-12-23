///|
// Continue from the SAME completed physical Model. The original output use
// outlives all captured Effect consumers; neither Saved restoration nor the
// fresh-provider entrance can substitute for this already completed Work.
fn[ScopeIssue] NativeLocalFileEffectWork::retain_completed_model_effect_host(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  ports.with_request(journal, () => {
    let active = work
      .borrow_opened_original_model()
      .unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectContinuationUnavailable")
      })
    let held = @infer.acquire_output(active).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalEffectContinuationUnavailable")
    })
    // Retain BEFORE any input currentness/configuration callback can fail.
    self.model_use = Some(held)
    let compiled = self.first.model_compiled.unwrap()
    let (output, completed) = @infer.borrow_original_live_host_output(
      held,
      compiled,
      self.first.definition,
      self.model_graph(),
    ).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalEffectContinuationUnavailable")
    })
    let sources = self.acquisition.captured_inputs.map(input => {
      @rows.row_captured_input_source(input).unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectContinuationUnavailable")
      })
    })
    let (host, captured, _) = @local.open_installed_effect_retained_model_host(
        run,
        self.first.bound,
        sources,
        compiled,
        self.first.definition,
        self.model_graph(),
        output,
        completed,
        source_results=self.model_read
          .map(held => {
            held.roots.map(root => {
              (root.task, root.sequence, root.bindings, root.completed.unwrap())
            })
          })
          .unwrap_or([]),
      )
      .unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectContinuationUnavailable")
      })
      .unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectContinuationUnavailable")
      })
    // The installed parent also retains partially constructed captured tasks.
    // These are borrowed aliases, not another execution/cleanup Owner.
    self.effect_capture = Some(captured)
    self.effect_host = Some(host)
    let graph_run = @strategy.captured_effect_run_dag(captured)
    if @strategy.next_captured_task(graph_run) is None {
      // The Model may already have completed the Effect's receiving task.
      // Its held output remains the producer, with the same current check.
      let current = () => {
        @infer.output(held) is Some(_) &&
        @local.check_installed_effect_managed_run(
          run,
          self._retained_prepared,
          self.first.request,
        )
        is Ok(_)
      }
      guard current() &&
        @strategy.bind_captured_effect_input_current(graph_run, current) else {
        raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
      }
      return
    }
    // Opening the configured Host retains the completed Model boundary; it
    // does not execute the remaining checked WHERE/Result tasks. Drive only
    // this original Host's existing ready-task dispatcher before Result pins.
    // An absent next task is not a success/availability acknowledgement:
    // pin_captured_effect_sources still checks its actual original outputs.
    match
      self.first.drive_file_effect_tasks(run, host, captured, () => {
        @infer.output(held) is Some(_)
      }) {
      Ok(value) => self.suffix = Some(value)
      Err(failure) => {
        // Keep pending task/transfer cleanup BEFORE throwing the original
        // typed failure. Cleanup may not discard the retained Model borrow.
        self.suffix_failure = Some(failure)
        raise NativeLocalDirectFileEffectIssue::Execution(
          @local.local_values_execution_failure_issue(failure),
        )
      }
    }
  })
}

///|
fn[ScopeIssue] prepare_effect_model_observation(
  journal : NativeLocalJournalCapture,
  work : NativeClientMockModelWork,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
) -> Unit raise Error {
  ports.with_request(journal, () => {
    match work.prepare_observation() {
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
