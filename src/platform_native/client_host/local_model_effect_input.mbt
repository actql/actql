///|
fn[T] refuse_model_effect_input(
  code : String,
) -> T raise NativeLocalFileEffectModelIssue {
  raise NativeLocalFileEffectModelIssue::Input(code)
}

///|
fn[T] require_model_effect_step(
  result : Result[T, NativeClientMockModelIssue],
) -> T raise NativeLocalFileEffectModelIssue {
  match result {
    Ok(value) => value
    Err(issue) =>
      raise NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelExecutionUnavailable", issue,
      )
  }
}

///|
priv struct NativePreparedEffectModelInput {
  sequence : @execution.GeneratedSequence
  sources : @host.ClientInferComposedSources?
  consumer : @host.ClientModelReadConsumer
  held : NativeLocalEffectModelRead
}

///|
// The scheduled turn may start after the Source capture has closed. Its
// clock bounds that capture, but only a later keyed lookup extends it.
fn effect_model_capture_completion(
  captured : String,
  entered : String,
  keyed~ : Bool,
) -> String? {
  guard entered >= captured else { return None }
  Some(if keyed { entered } else { captured })
}

///|
fn NativeLocalFileEffectWork::prepare_effect_model_input_in_request(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  scope : @host.ClientModelReadScope,
  work : NativeClientMockModelWork,
  started_at : String,
  entered_at : String,
) -> NativePreparedEffectModelInput raise Error {
  let first = self.first
  let limits = work._retained_limits
  let graph = work.graph
  let occurrence = graph.occurrence
  guard first.model_compiled is Some(compiled) &&
    physical_equal(compiled, work.compiled) &&
    physical_equal(first.definition, work.definition) &&
    @host.client_infer_required_direct_source_slots(occurrence) is Ok(slots) &&
    !self.model_reads.any(held => physical_equal(held.work, work)) else {
    refuse_model_effect_input("LocalOriginalModelInvocationUnavailable")
  }
  let mut latest = started_at
  for slot in slots {
    guard self.acquisition.direct_receipts.get(slot) is Some(receipt) else {
      refuse_model_effect_input("LocalOriginalModelSourceUnavailable")
    }
    let completed = receipt.completed()
    if completed > latest {
      latest = completed
    }
    if receipt is RestoredEffectSource(saved) && saved.started != started_at {
      refuse_model_effect_input("LocalOriginalModelCaptureClockUnavailable")
    }
  }
  let own_lookup = self.model_lookup(graph).bind(item => item.holding.val)
  let replayed_at = own_lookup
    .bind(@host.client_model_lookup_replayed_at)
    .unwrap_or(entered_at)
  guard latest <= entered_at &&
    replayed_at <= entered_at &&
    effect_model_capture_completion(
      latest,
      if replayed_at >= latest {
        replayed_at
      } else {
        latest
      },
      keyed=own_lookup is Some(_),
    )
    is Some(completed_at) else {
    refuse_model_effect_input("LocalOriginalModelCaptureClockUnavailable")
  }
  let (base_retained, base_execution) = model_effect_initial_read_extent(
    limits,
    slots[:],
  ).require_original_effect_model_source_input()
  let (read, consumer) = @host.prepare_claimed_client_model_read(
      scope,
      compiled,
      work.definition,
      graph,
      base_retained,
      base_execution,
      read => {
        self.model_reads.push({
          read,
          scope,
          work,
          sources: None,
          consumer: None,
          scan: None,
          receipts: Map([]),
          retained: base_retained,
          execution: base_execution,
          retained_source_metadata: 0L,
        })
      },
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
    .require_model_effect_source_identity()
  guard self.model_reads.last() is Some(held) && physical_equal(held.read, read) else {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  }
  held.consumer = Some(consumer)
  let plan = @local.installed_effect_managed_operation_plan(
    run,
    self._retained_prepared,
    first.request,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
  })
  let authority = @host.client_request_authority_scope_cid(first.request)
  let sources = self.prepare_model_effect_sources(
    held, run, plan, authority, occurrence, slots, own_lookup, started_at, completed_at,
  )
  held.sources = sources
  let sequence = @local.prepared_installed_effect_model_sequence(plan, graph).unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSequenceUnavailable")
    },
  )
  // Enter this SAME late Read once. Both source metadata and the actual
  // producer-read vector stay on its grown original extent through input.
  { sequence, sources, consumer, held, }
}

///|
fn NativeLocalFileEffectWork::prepare_model_effect_sources(
  self : Self,
  held : NativeLocalEffectModelRead,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  authority : String,
  occurrence : @host.ClientInferOccurrence,
  slots : Array[Int32],
  own_lookup : @host.ClientKeyedLookupInput?,
  started_at : String,
  completed_at : String,
) -> @host.ClientInferComposedSources? raise NativeLocalFileEffectModelIssue {
  guard @host.client_infer_occurrence_source_receipts(occurrence)
    is Ok(required) else {
    refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
  }
  if required.is_empty() {
    return None
  }
  self.retain_original_effect_model_source_receipts(
    held,
    run,
    plan,
    authority,
    slots[:],
    own_lookup,
  )
  let keyed = own_lookup.map(lookup => {
    @host.issue_client_keyed_lookup_observation(lookup, authority, completed_at).unwrap_or_else(() => {
        refuse_model_effect_input(
          "LocalOriginalModelKeyedObservationUnavailable",
        )
      },
    )
  })
  guard @local.prepared_installed_effect_source_decisions(
      plan,
      self._retained_prepared,
      self.first.request,
    )
    is Ok(Some(decisions)) else {
    refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
  }
  if keyed is None {
    for previous in self.model_reads {
      guard previous.sources is Some(original) &&
        @host.borrow_client_infer_inherited_source_scope(
          original,
          occurrence,
          decisions,
          held.receipts,
        )
        is Some(inherited) else {
        continue
      }
      return Some(inherited)
    }
  }
  let admitted = @host.admit_client_infer_source_receipts(
    occurrence,
    decisions,
    held.receipts,
    authority,
    started_at,
    completed_at,
    keyed~,
  )
  Some(
    admitted.unwrap_or_else(() => {
      refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
    }),
  )
}

///|
/// Retain evidence on the still-preparing Read from the Run's acknowledged
/// physical receipts. The caller selects its exact checked receiving slots.
fn NativeLocalFileEffectWork::retain_original_effect_model_source_receipts(
  self : Self,
  held : NativeLocalEffectModelRead,
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  authority : String,
  slots : ArrayView[Int32],
  own_lookup : @host.ClientKeyedLookupInput?,
) -> Unit raise NativeLocalFileEffectModelIssue {
  let receipts = self.acquisition.direct_receipts
  let prepared = self._retained_prepared
  let request = self.first.request
  guard @local.prepared_installed_effect_source_occurrences(
      plan, prepared, request,
    )
    is Ok(Some(direct)) else {
    refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
  }
  let ledger = @local.installed_effect_source_acquisition_ledger(
      run, prepared, request,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Installed(issue))
    .require_model_effect_source_identity()
  let graph = @strategy.checked_effect_computation_graph(
    @host.prepared_client_effect_computation_graph(prepared),
  )
  let limits = held.work._retained_limits.identity.wire
  let new_metadata : Array[@publication.RunEvidenceValue] = []
  for index in slots {
    if held.receipts.contains(index) {
      continue
    }
    guard receipts.get(index) is Some(receipt) &&
      @host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((_, _, task)) else {
      refuse_model_effect_input("LocalOriginalModelSourceUnavailable")
    }
    let (source, original) = match receipt {
      RestoredEffectSource(saved) => {
        guard saved.task == task &&
          physical_equal(saved.ledger, ledger) &&
          saved.matches_plan(plan, index) &&
          @local.accounted_client_source_capture_source(saved.capture)
          is Some(source) else {
          refuse_model_effect_input(
            "LocalOriginalModelSourceIdentityUnavailable",
          )
        }
        (source, saved.original)
      }
      LiveEffectSource(input, opened, _) => {
        guard @rows.row_captured_input_source(input) is Some(source) else {
          refuse_model_effect_input("LocalOriginalModelSourceUnavailable")
        }
        let original : @host.ClientInferSourceOriginal = match opened {
          WholeEffectInput(acquisition, _) => Whole(acquisition)
          BorrowedQueryEffectInput(_, requirement) => {
            guard @rows.row_captured_query_matches(
              input, ledger, task, requirement,
            ) else {
              refuse_model_effect_input(
                "LocalOriginalModelSourceIdentityUnavailable",
              )
            }
            Query(requirement)
          }
          QueryEffectInput(acquisition, _) =>
            Query(@rows.row_acquisition_requirement(acquisition))
        }
        if original is Query(requirement) {
          guard @local.prepared_installed_effect_managed_query_requirement(
              plan, index,
            )
            is Ok(selected) &&
            physical_equal(selected, requirement) &&
            @planning.query_requirement_source_evidence_facts(requirement)
            is Some(_) else {
            refuse_model_effect_input(
              "LocalOriginalModelSourceEvidenceUnavailable",
            )
          }
        }
        (source, original)
      }
    }
    let cached = match own_lookup {
      None => None
      Some(lookup) =>
        match
          @host.client_keyed_native_source_evidence_at_occurrence(lookup, index) {
          Ok(value) => value
          Err(_) =>
            refuse_model_effect_input(
              "LocalOriginalModelSourceEvidenceUnavailable",
            )
        }
    }
    let earlier = self.model_reads
      .iter()
      .find_first(previous => {
        !physical_equal(previous, held) && previous.receipts.contains(index)
      })
      .bind(previous => previous.receipts.get(index))
    if cached is None && earlier is Some(original_receipt) {
      guard physical_equal(original_receipt.source, source) else {
        refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
      }
      held.receipts[index] = original_receipt
      continue
    }
    let (identity, logical, evidence) = match (cached, receipt) {
      (Some(evidence), _) => {
        if receipt is RestoredEffectSource(saved) {
          guard saved.logical ==
            @publication.run_evidence_value_json(evidence.logical) &&
            saved.evidence ==
            @publication.run_evidence_value_json(evidence.observation) else {
            refuse_model_effect_input(
              "LocalOriginalModelSourceEvidenceUnavailable",
            )
          }
        }
        (evidence.identity, evidence.logical, evidence.observation)
      }
      (None, RestoredEffectSource(saved)) => {
        let identity = self.identify_model_effect_capture(
          held,
          source,
          held.receipts.length(),
        )
        let (logical, observation) = saved
          .restore_evidence(
            graph,
            source,
            identity,
            task,
            limits.max_bytes,
            limits.max_nodes,
            limits.max_depth,
            fn(extra) raise NativeLocalFileEffectModelIssue {
              held.reserve_source_metadata(self, extra)
              true
            },
          )
          .require_model_effect_source_identity()
        (identity, logical, observation)
      }
      (None, LiveEffectSource(input, opened, received_at)) => {
        let issued = self.prepare_model_effect_row_source(
          held,
          graph,
          source,
          input,
          opened,
          held.receipts.length(),
          task,
          authority,
          received_at,
        )
        new_metadata.push(issued.2)
        issued
      }
    }
    held.receipts[index] = { source, identity, original, logical, evidence, }
  }
  guard @host.client_invocation_source_metadata_growth(
      new_metadata,
      limits.max_bytes,
      limits.max_nodes,
    )
    is Some(additional) &&
    @host.client_invocation_source_metadata_growth(
      held.receipts.iter().map(entry => entry.1.evidence).collect(),
      limits.max_bytes,
      limits.max_nodes,
    )
    is Some(covered) else {
    refuse_model_effect_input("LocalOriginalModelSourceIdentityUnavailable")
  }
  held.reserve_source_metadata(self, additional)
  held.retained_source_metadata = covered
}

///|
fn[ScopeIssue] NativeClientMockModelWork::settle_file_effect_model_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  store : @publication_store.Store,
  settlement_limits : @model.ModelCaptureExportLimits,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  initial_input : NativeInitialModelSettlementInput?,
) -> Unit raise Error {
  let execution_issue : (NativeClientMockModelIssue) -> Error = issue => {
    NativeLocalFileEffectModelIssue::Step(
      "LocalOriginalModelExecutionUnavailable", issue,
    )
  }
  let settled = self.settle_original_model_step_with_input(
    store,
    settlement_limits,
    fn(step) -> Result[Bool, Error] {
      Ok(
        ports.with_request(journal, () => {
          match step() {
            Ok(value) => value
            Err(issue) => raise issue
          }
        }),
      ) catch {
        issue => Err(issue)
      }
    },
    execution_issue,
    issue => {
      NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelSettlementExportUnavailable", issue,
      )
    },
    initial_input,
  )
  match settled {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}

///|
/// Wait for the already issued HTTP call, lending it the existing Business
/// scope. Return to the original Read before the shared Effect driver advances.
pub async fn NativeClientMockModelWork::await_cooperative_file_effect_http(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> @local.LocalModelDispatchRefusal? raise NativeLocalFileEffectModelIssue {
  let mut failure = None
  let wait = self.wait_cooperative_model_http(
    operation,
    issue => {
      failure = Some(
        NativeLocalFileEffectModelIssue::Step(
          "LocalOriginalModelTransportUnavailable", issue,
        ),
      )
      @local.Fenced
    },
    issue => {
      failure = Some(NativeLocalFileEffectModelIssue::Store(issue))
      @local.Fenced
    },
  )
  guard wait is Ok(@local.ModelAwaitIo(drive)) else {
    raise failure.unwrap_or(NativeLocalFileEffectModelIssue::WorkUnavailable)
  }
  if operation.enter_business_from_original_read() is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Store(issue)
  }
  let observed = drive()
  let returned = operation.return_business_to_original_read()
  if observed is Err(@local.ModelDispatchRefused(reason)) && returned is Ok(_) {
    return Some(reason)
  }
  if observed is Err(_) {
    raise failure.unwrap_or(NativeLocalFileEffectModelIssue::WorkUnavailable)
  }
  if returned is Err(issue) {
    raise NativeLocalFileEffectModelIssue::Store(issue)
  }
  None
}
