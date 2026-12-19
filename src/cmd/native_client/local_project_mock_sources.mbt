///|
fn LocalProjectMockDeclarations::prepare_source_declarations(
  self : Self,
  fund_ordered~ : ((@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[Unit, LocalProjectMockModelIssue] {
  if self.closing || self.retired {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.sources_started {
    return Err(AlreadyPreparing)
  }
  self.sources_started = true
  if self._retained_catalog.count() != self._retained_connections.count() {
    self.model_failure = Some(
      Source(@row_host.RowHostIssue::InvalidSpecification),
    )
    return Err(self.model_failure.unwrap())
  }
  for index in 0..<self._retained_catalog.count() {
    let (connection, wire) = self._retained_catalog.at(index).unwrap()
    let mut selected = None
    for connection_index in 0..<self._retained_connections.count() {
      if self._retained_connections.at(connection_index).unwrap().0 ==
        connection {
        selected = Some(
          self._retained_connections.at(connection_index).unwrap().1,
        )
      }
    }
    guard selected is Some(provider) else {
      self.model_failure = Some(ForeignOriginal)
      return Err(ForeignOriginal)
    }
    let source = match
      @local_host.prepare_local_project_file_declaration(
        connection,
        provider,
        self._retained_catalog.original_wire(),
        wire,
        self._retained_data_file,
        previous_writable_sources=Some(self.sources),
        fund_ordered~,
      ) {
      Ok(value) => value
      Err(cause) => {
        let issue : LocalProjectMockModelIssue = match cause {
          Source(issue) => Source(issue)
          Mapping(issue) => Mapping(issue)
          OverlappingWritableCollections => OverlappingWritableCollections
        }
        self.model_failure = Some(issue)
        return Err(issue)
      }
    }
    self.sources.push(source)
  }
  Ok(())
}
