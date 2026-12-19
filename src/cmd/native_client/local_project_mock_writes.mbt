///|
fn local_project_mock_write_installations(
  source : LocalProjectMockSourceDeclaration,
  runtime_cid : String,
  scope : String,
) -> Result[
  Array[LocalProjectMockWriteInstallation],
  LocalProjectMockModelIssue,
] {
  @local_host.local_project_mock_write_installations(source, runtime_cid, scope).map_err(issue => {
      match issue {
        Source(cause) => Source(cause)
        WriteInstallation(cause) => WriteInstallation(cause)
        ForeignOriginal => ForeignOriginal
      }
    },
  )
}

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
  let runtime_cid = "sha256:" +
    @sha.hex(
      @utf8.encode(@run_host.client_native_local_runtime_original(manifest)),
    )
  for source in self.sources {
    // A cold approved write has no Model/Source execution originals. Do not
    // issue new ResourceRef identities or rebuild unused file listing hooks.
    let source_files = self._retained_registry is Some(_) &&
      !source._retained_files.is_empty()
    if source._retained_writes.is_empty() && !source_files {
      continue
    }
    let scope = match
      capture.authority_scope_cid_in_original_read(
        principal,
        source._retained_connection,
      ) {
      Ok(value) => value
      Err(issue) => return refuse(WriteHost(issue))
    }
    // The original Host operation may observe retirement. Do not attach new
    // Source or write holders after that boundary; no second I/O check is needed.
    if self.closing || self.retired || self.file_sources is None {
      return refuse(ForeignOriginal)
    }
    if source_files {
      let files = match
        @local_host.local_project_mock_file_source(source, scope) {
        Ok(value) => value
        Err(issue) => return refuse(Source(issue))
      }
      self.file_sources.unwrap().push(files)
    }
    let installations = match
      local_project_mock_write_installations(source, runtime_cid, scope) {
      Ok(value) => value
      Err(issue) => return refuse(issue)
    }
    for installation in installations {
      self.write_installations.unwrap().push(installation)
    }
  }
  Ok(())
}

///|
fn LocalProjectMockDeclarations::update_aliases(
  self : Self,
  visible~ : ((LocalProjectMockSourceDeclaration, String) -> Bool)? = None,
) -> Array[Json] {
  let result : Array[Json] = []
  if self.closing || self.retired || self.model_failure is Some(_) {
    return result
  }
  if self.write_installations is Some(installations) {
    for installation in installations {
      if visible is Some(disclose) &&
        !disclose(
          installation._retained_source,
          installation.write.mapping.resource,
        ) {
        continue
      }
      for name in installation.write.aliases {
        result.push({
          "name": Json::string(name),
          "targetRef": Json::string(installation.target),
          "installationBindingCid": Json::string(installation.binding),
          "installationOwnerCid": Json::string(installation.owner.0),
        })
      }
    }
  }
  result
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
