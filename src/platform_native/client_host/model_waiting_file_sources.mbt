///|
priv enum NativeModelSettlementSources {
  NoSourceReceipt
  FirstSourceReceipt(Array[@publication_store.NativeModelWaitingSourceCapture])
  SettledSourceReceipt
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
  guard self.access.source is ManagedWholeRelationFiles(managed, sources) &&
    physical_equal(self.compiled, model.compiled) &&
    physical_equal(self.definition, model.definition) else {
    return Err(ForeignOriginal)
  }
  guard @local.installed_managed_preparation_admission_original(
      managed,
      self.prepared,
      self.start.request(),
    )
    is Some(admission) &&
    @resources.prepared_run_native_capacity(
      admission,
      self.prepared,
      @strategy.captured_dag_ledger(self.run.unwrap()),
    )
    is Ok(basis) &&
    @execution.preparation_array_representation(
      1L,
      sources.length().to_int64(),
      true,
    )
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
  let captures = Array(capacity=sources.length())
  // A following Model slot in a restored Run keeps its authenticated File
  // snapshots. The claiming Read already owns those bytes.
  if self.source is RestoredWhole(_) {
    guard previous is Some(claim) else { return Err(ForeignOriginal) }
    for body in claim.source_captures() {
      match
        @publication_store.prepare_native_model_waiting_source_capture(body) {
        Ok(capture) => captures.push(capture)
        Err(issue) => return Err(Store(issue))
      }
    }
    return Ok(captures)
  }
  guard self.whole_evidence is Some(evidence) else {
    return Err(ForeignOriginal)
  }
  let domain = @publication.publication_contract_identity(self.definition)
  let mut retained = 0L
  for index, source in sources {
    guard evidence.captures.get(index) is Some(capture) &&
      evidence.evidences.get(index) is Some(observation) &&
      evidence.logicals.get(index) is Some(logical) else {
      return Err(ForeignOriginal)
    }
    let input = match @rows.row_capture_source(capture) {
      Ok(input) => input
      Err(issue) => return Err(Start(CaptureIdentity(issue)))
    }
    match
      prepare_whole_model_waiting_source_capture(
        input,
        source.capacity,
        domain + "/" + index.to_string(),
        observation,
        logical,
        evidence.started,
        evidence.completed,
        bytes => fund(retained, retained + bytes),
        bytes => {
          retained += bytes
          fund(retained, retained)
        },
      ) {
      Ok(saved) => captures.push(saved)
      Err(issue) => return Err(issue)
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
