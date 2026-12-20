///|
fn LocalProjectMockDeclarations::bind_runtime(
  self : Self,
  runtime : @local_host.NativeLocalPackagedRuntime,
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
) -> Result[Unit, LocalProjectMockModelIssue] {
  if self.closing || self.retired || !self.sources_started {
    return Err(ForeignOriginal)
  }
  if self.model_failure is Some(issue) {
    return Err(issue)
  }
  if self.writes_started {
    return if self.write_runtime is Some(original_runtime) &&
      self.write_capture is Some(original_capture) &&
      physical_equal(original_runtime, runtime) &&
      physical_equal(original_capture, capture) &&
      self.write_principal == Some(principal) {
      Ok(())
    } else {
      Err(ForeignOriginal)
    }
  }
  if !self.sources.any(source => {
      !source._retained_writes.is_empty() || !source._retained_files.is_empty()
    }) {
    return Ok(())
  }
  if self.source_environment is Some(_) ||
    self.model_environment is Some(_) ||
    self.publication is Some(_) {
    return Err(ForeignOriginal)
  }
  // Retain the SAME attempted selection before any original Read operation.
  self.writes_started = true
  self.write_runtime = Some(runtime)
  self.write_capture = Some(capture)
  self.write_principal = Some(principal)
  self.write_installations = Some([])
  self.file_sources = Some([])
  let refuse = issue => {
    self.model_failure = Some(issue)
    Err(issue)
  }
  // The normal installed Runtime already owns this exact manifest. A full
  // product/upgrade observation is separate, not another Run prerequisite.
  let manifest = match runtime.manifest() {
    Ok(value) => value
    Err(issue) => return refuse(Runtime(issue))
  }
  self._retained_write_manifest = Some(manifest)
  let runtime_cid = @local_host.native_local_file_effect_runtime_cid(manifest)
  for source in self.sources {
    // A cold approved write has no Model/Source execution originals. Do not
    // issue new ResourceRef identities or rebuild unused file listing hooks.
    let (files, installations) = match
      capture.prepare_file_installation_ports(
        source,
        principal,
        include_listings=self._retained_registry is Some(_),
        effect_runtime_cid=Some(runtime_cid),
        current=() => {
          !self.closing && !self.retired && self.file_sources is Some(_)
        },
      ) {
      Ok(value) => value
      Err(Source(cause) | Listing(cause)) => return refuse(Source(cause))
      Err(Authority(cause)) => return refuse(WriteHost(cause))
      Err(WriteInstallation(cause)) => return refuse(WriteInstallation(cause))
      Err(ForeignOriginal) => return refuse(ForeignOriginal)
    }
    if files is Some(files) {
      self.file_sources.unwrap().push(files)
    }
    self.write_installations.unwrap().append(installations)
  }
  Ok(())
}

///|
fn LocalProjectMockDeclarations::live_write_installations(
  self : Self,
) -> Array[LocalProjectMockWriteInstallation] {
  if self.closing || self.retired || self.model_failure is Some(_) {
    return []
  }
  self.write_installations.unwrap_or([])
}

///|
fn LocalCommandPreparationOriginal::bind_project_mock_runtime(
  self : Self,
  runtime : @local_host.NativeLocalPackagedRuntime,
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
) -> Unit raise ClientStop {
  if self.project is Some(project) && project.mock_declarations is Some(mock) {
    guard self.runtime is Some(original_runtime) &&
      physical_equal(original_runtime, runtime) &&
      self.journal is Some(original_capture) &&
      physical_equal(original_capture, capture) &&
      self.journal_read_open &&
      !self.closing &&
      !self.closed else {
      stop("LocalBusinessOriginalUnavailable")
    }
    match mock.bind_runtime(runtime, capture, principal) {
      Ok(_) => ()
      Err(issue) => {
        self.retain_primary(CommandProjectMock(issue))
        stop("InvalidProjectBindings")
      }
    }
  }
}
