///|
/// File write implementation from the adopted Project. Authorization and
/// claims are checked when the selected target is opened.
pub(all) struct LocalProjectMockWriteInstallation {
  _retained_source : LocalProjectMockSourceDeclaration
  write : LocalProjectMockWriteDeclaration
  binding : String
  owner : (String, String)
  target : String
}

///|
pub fn LocalProjectMockWriteInstallation::matches_file_operation(
  self : Self,
  operation : String,
) -> Bool {
  match operation {
    "create" | "update" | "delete" | "upsert" =>
      self.write.operation == operation
    _ => false
  }
}

///|
pub fn LocalProjectMockWriteInstallation::file_target_initial_read_capacity(
  self : Self,
  provider : @row_file.NativeRelationFilePreparedProvider,
) -> @execution.ExecutionCapacity? {
  if provider.has_ordered_key() {
    @row_file.native_ordered_target_capture_initial_capacity(
      provider,
      self.write.writable_fields.length(),
    )
  } else {
    self.file_target_read_capacity(provider, response_bytes=Some(0))
  }
}

///|
pub fn LocalProjectMockWriteInstallation::file_target_read_capacity(
  self : Self,
  provider : @row_file.NativeRelationFilePreparedProvider,
  response_bytes~ : Int32? = None,
  ordered_wire_utf16~ : Int32? = None,
) -> @execution.ExecutionCapacity? {
  if self.write.writable_fields.is_empty() {
    @row_file.native_relation_file_delete_target_read_io_capacity(
      provider,
      response_bytes~,
      ordered_wire_utf16~,
    )
  } else {
    @row_file.native_relation_file_target_read_io_capacity(
      provider,
      self.write.writable_fields.length(),
      response_bytes~,
      ordered_wire_utf16~,
    )
  }
}

///|
pub fn select_native_local_file_effect_installation(
  installations : Array[LocalProjectMockWriteInstallation],
  operation : String,
  target : String,
  mapping_ref : String,
  mapping_cid : String,
  binding_cid~ : String? = None,
) -> LocalProjectMockWriteInstallation? {
  installations
  .iter()
  .find_first(value => {
    value.matches_file_operation(operation) &&
    value.target == target &&
    value.write.mapping.mapping_ref == mapping_ref &&
    value.write.mapping.mapping_cid == mapping_cid &&
    binding_cid.map(cid => value.binding == cid).unwrap_or(true)
  })
}

///|
pub fn LocalProjectMockWriteInstallation::target_row(
  self : Self,
) -> LocalProjectMockRowBinding? {
  self._retained_source._retained_rows
  .iter()
  .find_first(row => row.view.resource == self.write.mapping.resource)
}

///|
pub(all) enum NativeLocalFileWriteInstallationIssue {
  Source(@rows.RowHostIssue)
  WriteInstallation(@host.ClientEffectUpdateTargetIssue)
  ForeignOriginal
}

///|
pub fn native_local_file_effect_runtime_cid(
  manifest : @host.ClientNativeLocalRuntime,
) -> String {
  "sha256:" +
  @sha.hex(@utf8.encode(@host.client_native_local_runtime_original(manifest)))
}

///|
/// Borrow only installed write definitions for the current File Project.
/// This is authoring metadata; the Effect must still acquire its own target
/// read, review, and dispatch authority on the original Run.
fn NativeLocalDeclaredFileSources::prepare_effect_authoring(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  principal : String,
) -> Result[
  Array[LocalProjectMockWriteInstallation],
  NativeLocalFilePreparationIssue,
] {
  let installations : Array[LocalProjectMockWriteInstallation] = []
  if !self.declarations.any(source => !source._retained_writes.is_empty()) {
    return Ok(installations)
  }
  guard runtime.manifest() is Ok(manifest) else {
    return Err(OriginalUnavailable)
  }
  let runtime_cid = native_local_file_effect_runtime_cid(manifest)
  for source in self.declarations {
    if source._retained_writes.is_empty() {
      continue
    }
    let scope = match
      journal.authority_scope_cid_in_original_read(
        principal,
        source._retained_connection,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Authority(issue))
    }
    match local_project_mock_write_installations(source, runtime_cid, scope) {
      Ok(writes) => installations.append(writes)
      Err(_) => return Err(Installation)
    }
  }
  Ok(installations)
}

///|
/// Project the write installation from the adopted declaration, runtime
/// manifest and authority scope. This is metadata for the checked plan.
pub fn local_project_mock_write_installations(
  source : LocalProjectMockSourceDeclaration,
  runtime_cid : String,
  scope : String,
) -> Result[
  Array[LocalProjectMockWriteInstallation],
  NativeLocalFileWriteInstallationIssue,
] {
  let result : Array[LocalProjectMockWriteInstallation] = []
  let binding = match
    local_project_mock_file_cid({
      "source_scope_cid": Json::string(source._retained_scope_cid),
      "authority_scope_cid": Json::string(scope),
      "mapping_cids": Json::array(
        source._retained_writes.map(write => {
          Json::string(write.mapping.mapping_cid)
        }),
      ),
    }) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let facts : Json = {
    "connector_registration": Json::string(
      source._retained_declaration.connector_registration,
    ),
    "connector_revision": Json::string(
      source._retained_declaration.connector_version,
    ),
    "runtime_bundle_cid": Json::string(runtime_cid),
    "binding_cid": Json::string(binding),
    "connection": Json::string(source._retained_connection),
    "continuation_binding": Json::string(binding),
    "profile": {
      "continuation": "actql-installed-row-effect-continuation/0.1",
      "continuationBinding": "binding_cid",
      "dispatch": "actql-installed-row-effect-dispatch/0.1",
      "recovery": "actql-installed-row-effect-recovery/0.1",
      "source": "actql-installed-row-effect-source/0.1",
      "targetCheck": "actql-installed-row-effect-check/0.1",
      "unit": "actql-installed-row-effect-unit/0.1",
    },
  }
  let wire = match local_project_mock_relation_wire(facts) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let owner = match @host.issue_client_effect_target_installation(wire) {
    Ok(value) => value
    Err(issue) => return Err(WriteInstallation(issue))
  }
  for write in source._retained_writes {
    // Target identity comes from Common's SAME full Mapping, never its alias.
    let body = @json.parse(write.mapping.body) catch { _ => Json::null() }
    let target = match body {
      Object(fields) => fields.get("target_ref")
      _ => None
    }
    guard target is Some(String(target)) else { return Err(ForeignOriginal) }
    result.push({ _retained_source: source, write, binding, owner, target, })
  }
  Ok(result)
}
