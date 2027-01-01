///|
priv enum NativeModelSettlementSources {
  NoSourceReceipt
  FirstSourceReceipt(Array[@publication_store.NativeModelWaitingSourceCapture])
  SettledSourceReceipt
}

///|
priv struct NativeEffectModelSettlementInput {
  work : NativeLocalFileEffectWork
  run : @local.ClientInstalledManagedRun
  start : NativeClientWorkFirstStart
  policy : NativeLocalRunPolicyBinding
  occurrences : @host.ClientDirectAcquisitionOccurrences?
  started_at : String
  completed_at : String
  source_settlement : Ref[NativeModelSourceSettlement[@publication_store.Store]]
}

///|
priv enum NativeInitialModelSettlementAuthority {
  ModelPublisher(NativeLocalPublisherBinding)
  EffectFirstStart(NativeEffectModelSettlementInput)
}

///|
priv struct NativeInitialModelSettlementInput {
  submitted : NativeClientSubmittedIntentRecord
  authority : NativeInitialModelSettlementAuthority
}

///|
fn NativeEffectModelSettlementInput::settlement_sources(
  self : Self,
  model : NativeClientMockModelWork,
  store : @publication_store.Store,
) -> Result[NativeModelSettlementSources, NativeClientMockModelIssue] {
  guard model.resumption is None &&
    self.start.request == model.request &&
    self.work.source_start is Some(start) &&
    physical_equal(start, self.start) &&
    physical_equal(self.work.first.definition, model.definition) &&
    self.work.read_lifetime.is_live() else {
    return Err(ForeignOriginal)
  }
  match self.occurrences {
    None => Ok(NoSourceReceipt)
    Some(direct) =>
      select_model_source_settlement(self.source_settlement, store, () => {
        self.work.capture_waiting_effect_query_sources(
          model,
          self.run,
          direct,
          self.started_at,
          self.completed_at,
        )
      })
  }
}

///|
priv enum NativeModelSourceSettlement[Store] {
  UnselectedModelSource
  PendingModelSource(Store)
  AcknowledgedModelSource(Store)
}

///|
fn[Store] select_model_source_settlement(
  owner : Ref[NativeModelSourceSettlement[Store]],
  store : Store,
  capture : () -> Result[
    Array[@publication_store.NativeModelWaitingSourceCapture],
    NativeClientMockModelIssue,
  ],
) -> Result[NativeModelSettlementSources, NativeClientMockModelIssue] {
  match owner.val {
    UnselectedModelSource =>
      capture().bind(sources => {
        if sources.is_empty() {
          Err(ForeignOriginal)
        } else {
          // Capture itself has not entered the Write. Only a selected
          // receipt can become unconfirmed when the Write or ACK fails.
          owner.val = PendingModelSource(store)
          Ok(FirstSourceReceipt(sources))
        }
      })
    AcknowledgedModelSource(original) if physical_equal(original, store) =>
      Ok(SettledSourceReceipt)
    _ => Err(ForeignOriginal)
  }
}

///|
fn[Store] acknowledge_model_source_settlement(
  owner : Ref[NativeModelSourceSettlement[Store]],
  store : Store,
) -> Bool {
  guard owner.val is PendingModelSource(original) &&
    physical_equal(original, store) else {
    return false
  }
  owner.val = AcknowledgedModelSource(store)
  true
}

///|
fn NativeLocalModelReadOwnership::settlement_sources(
  self : Self,
  work : NativeClientMockModelWork,
  store : @publication_store.Store,
  previous : NativeClaimedModelResume?,
) -> Result[NativeModelSettlementSources, NativeClientMockModelIssue] {
  let task = @host.client_infer_plan_graph_coordinates(work.graph).0
  guard !self.returned &&
    self.whole_inputs is Some(inputs) &&
    physical_equal(self.compiled, work.compiled) &&
    physical_equal(self.definition, work.definition) &&
    physical_equal(inputs.file_work.compiled, work.compiled) &&
    physical_equal(inputs.file_work.definition, work.definition) &&
    self.model_index_for_task(task) is Ok(Some(index)) &&
    @host.client_infer_plan_graph_barrier_cid(self.graphs[index]) ==
    @host.client_infer_plan_graph_barrier_cid(work.graph) else {
    return Err(ForeignOriginal)
  }
  select_model_source_settlement(inputs.source_settlement, store, () => {
    inputs.file_work.capture_model_waiting_sources(work, previous)
  })
}

///|
fn NativeClientRelationFileWork::capture_model_waiting_sources(
  self : Self,
  model : NativeClientMockModelWork,
  previous : NativeClaimedModelResume?,
) -> Result[
  Array[@publication_store.NativeModelWaitingSourceCapture],
  NativeClientMockModelIssue,
] {
  guard self.access.source.managed_file_owner() is Some(managed) &&
    self.run is Some(run) &&
    @local.installed_managed_capture_plan(
      managed,
      self.prepared,
      self.start.request(),
    )
    is Ok(plan) &&
    physical_equal(self.compiled, model.compiled) &&
    physical_equal(self.definition, model.definition) else {
    return Err(ForeignOriginal)
  }
  let ledger = @strategy.captured_dag_ledger(run)
  let count = @local.installed_plan_source_count(plan)
  let total = count + (if self.keyed_lookup is Some(_) { 1 } else { 0 })
  guard count > 0 &&
    @local.installed_managed_preparation_admission_original(
      managed,
      self.prepared,
      self.start.request(),
    )
    is Some(admission) &&
    @resources.prepared_run_native_capacity(admission, self.prepared, ledger)
    is Ok(basis) &&
    @execution.preparation_array_representation(1L, total.to_int64(), true)
    is Some(array) &&
    @execution.preparation_representation_cost(array) is Some(controls) else {
    return Err(ForeignOriginal)
  }
  let fund = (retained, working) => {
    guard @execution.execution_capacity(retained, working) is Some(capacity) else {
      return false
    }
    self.grow_publication_identity(controls, capacity, basis=Some(basis))
    is Ok(_)
  }
  if !fund(0L, 0L) {
    return Err(Start(FileWorkControlQuote))
  }
  // A following Model slot in a restored Run keeps its authenticated File
  // snapshots. The claiming Read already owns those bytes.
  if self.source is RestoredWhole(_) {
    guard previous is Some(claim) else { return Err(ForeignOriginal) }
    return prepare_restored_model_waiting_source_captures(
      claim.source_captures(),
      total,
    )
  }
  let captures = Array(capacity=total)
  guard self.whole_evidence is Some(evidence) &&
    self.source is Managed(_, capture_at, _) &&
    evidence.originals.length() == count else {
    return Err(ForeignOriginal)
  }
  let domain = @publication.publication_contract_identity(self.definition)
  let mut retained = 0L
  let keep = (additional, working) => {
    guard @execution.checked_preparation_add_product(retained, additional, 1L)
      is Some(total) &&
      @execution.checked_preparation_add_product(retained, working, 1L)
      is Some(peak) &&
      fund(total, peak) else {
      return false
    }
    retained = total
    true
  }
  for index, original in evidence.originals {
    guard evidence.evidences.get(index) is Some(observation) &&
      evidence.logicals.get(index) is Some(logical) else {
      return Err(ForeignOriginal)
    }
    let input = match
      capture_at(index).bind(value => value.original_input(ledger)) {
      Ok(input) => input
      Err(issue) => return Err(Start(issue))
    }
    let binding = domain + "/" + index.to_string()
    let saved = match original {
      @host.Whole(expected) => {
        guard @local.prepared_installed_managed_whole_source_capacity(
            plan, index,
          )
          is Some(capacity) &&
          physical_equal(
            @local.installed_whole_source_original(capacity),
            expected,
          ) else {
          return Err(ForeignOriginal)
        }
        prepare_whole_model_waiting_source_capture(
          input,
          capacity,
          binding,
          observation,
          logical,
          evidence.started,
          evidence.completed,
          bytes => keep(0L, bytes),
          bytes => keep(bytes, bytes),
        )
      }
      @host.Query(requirement) =>
        prepare_query_model_waiting_source_capture(
          input,
          requirement,
          binding,
          observation,
          logical,
          evidence.started,
          evidence.completed,
          fund_export=keep,
          fund_wire=keep,
        )
    }
    match saved {
      Ok(value) => captures.push(value)
      Err(issue) => return Err(issue)
    }
  }
  if self.keyed_lookup is Some(lookup) {
    guard @host.client_infer_plan_native_keyed_acquisition(model.graph)
      is Some(_) &&
      @host.client_keyed_lookup_native_completion(lookup) is Some(done) &&
      @publication.model_lookup_receipt_interval(done.receipt)
      is Some((_, completed)) else {
      return Err(ForeignOriginal)
    }
    let end = model.lookup_entries.map(entries => entries.length()).unwrap_or(0)
    match
      model.prepare_waiting_lookup_capture(
        lookup,
        0,
        end,
        domain + "/" + count.to_string(),
        evidence.completed,
        completed,
        keep,
      ) {
      Err(issue) => return Err(issue)
      Ok(capture) => captures.push(capture)
    }
  }
  Ok(captures)
}

///|
fn prepare_whole_model_waiting_source_capture(
  source : @execution_query.CapturedInputSource,
  capacity : @local.ClientInstalledWholeSourceCapacity,
  binding : String,
  observation : @publication.RunEvidenceValue,
  logical : @publication.RunEvidenceValue,
  started : String,
  completed : String,
  fund_construction : (Int64) -> Bool,
  fund_retention : (Int64) -> Bool,
) -> Result[
  @publication_store.NativeModelWaitingSourceCapture,
  NativeClientMockModelIssue,
] {
  match
    @local.capture_client_whole_source_snapshot(
      source, capacity, binding, observation, logical, started, completed, fund_construction,
    ) {
    Err(issue) => Err(SourceCapture(issue))
    Ok(body) => {
      guard fund_retention(body.length().to_int64()) else {
        return Err(Start(FileWorkControlQuote))
      }
      @publication_store.prepare_native_model_waiting_source_capture(body).map_err(issue => {
          NativeClientMockModelIssue::Store(issue)
        },
      )
    }
  }
}

///|
/// The caller funds the capture array on the original Read. Never replace
/// an absent holding with a second acquisition on a later checkpoint.
fn prepare_restored_model_waiting_source_captures(
  bodies : ArrayView[Bytes],
  count : Int32,
) -> Result[
  Array[@publication_store.NativeModelWaitingSourceCapture],
  NativeClientMockModelIssue,
] {
  guard bodies.length() == count else { return Err(ForeignOriginal) }
  let captures = Array(capacity=count)
  for body in bodies {
    match @publication_store.prepare_native_model_waiting_source_capture(body) {
      Ok(capture) => captures.push(capture)
      Err(issue) => return Err(Store(issue))
    }
  }
  Ok(captures)
}
