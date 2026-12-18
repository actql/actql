///|
fn NativeClientRelationFileWork::capture_model_waiting_sources(
  self : Self,
  model : NativeClientMockModelWork,
) -> Result[
  Array[@publication_store.NativeModelWaitingSourceCapture],
  NativeClientMockModelIssue,
] {
  guard self.access.source is ManagedWholeRelationFiles(_, sources) &&
    self.whole_evidence is Some(evidence) &&
    physical_equal(self.compiled, model.compiled) &&
    physical_equal(self.definition, model.definition) else {
    return Err(ForeignOriginal)
  }
  let domain = @publication.publication_contract_identity(self.definition)
  let captures = []
  let mut retained = 0L
  for index, source in sources {
    let input = @rows.row_capture_source(evidence.captures[index])
      .map_err(issue => NativeClientMockModelIssue::Start(CaptureIdentity(issue)))
    let body = match input.bind(input => {
      @local.capture_client_whole_source_snapshot(
        input, source.capacity, domain + "/" + index.to_string(),
        evidence.evidences[index], evidence.logicals[index], evidence.started,
        evidence.completed, bytes => model.capture.fund_model_waiting_store(retained + bytes),
      ).map_err(issue => {
        NativeClientMockModelIssue::SourceCapture(issue)
      })
    }) {
      Ok(body) => body
      Err(issue) => return Err(issue)
    }
    match @publication_store.prepare_native_model_waiting_source_capture(body) {
      Ok(capture) => {
        retained += body.length().to_int64()
        captures.push(capture)
      }
      Err(issue) => return Err(Store(issue))
    }
  }
  Ok(captures)
}
