///|
fn NativeClientRelationFileWork::capture_model_waiting_sources(
  self : Self,
  model : NativeClientMockModelWork,
) -> Result[
  Array[@publication_store.NativeModelWaitingSourceCapture],
  NativeClientMockModelIssue,
] {
  guard self.access.source is ManagedWholeRelationFiles(managed, sources) &&
    self.whole_evidence is Some(evidence) &&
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
      @strategy.captured_dag_ledger(self.run),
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
  let domain = @publication.publication_contract_identity(self.definition)
  let captures = []
  let mut retained = 0L
  for index, source in sources {
    let input = @rows.row_capture_source(evidence.captures[index]).map_err(issue => {
      NativeClientMockModelIssue::Start(CaptureIdentity(issue))
    })
    let body = match
      input.bind(input => {
        @local.capture_client_whole_source_snapshot(
          input,
          source.capacity,
          domain + "/" + index.to_string(),
          evidence.evidences[index],
          evidence.logicals[index],
          evidence.started,
          evidence.completed,
          bytes => fund(retained, retained + bytes),
        ).map_err(issue => NativeClientMockModelIssue::SourceCapture(issue))
      }) {
      Ok(body) => body
      Err(issue) => return Err(issue)
    }
    retained += body.length().to_int64()
    if !fund(retained, retained) {
      return Err(Start(FileWorkControlQuote))
    }
    match @publication_store.prepare_native_model_waiting_source_capture(body) {
      Ok(capture) => captures.push(capture)
      Err(issue) => return Err(Store(issue))
    }
  }
  Ok(captures)
}
