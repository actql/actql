///|
/// File write implementation from the adopted Project. Authorization and
/// claims are checked when the selected target is opened.
pub(all) struct LocalProjectMockWriteInstallation {
  _retained_source : LocalProjectMockSourceDeclaration
  write : LocalProjectMockWriteDeclaration
  codec : @installed_effect.InstalledFileEffectCodec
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
  Listing(@rows.RowHostIssue)
  Authority(NativeLocalAdoptionIssue)
  WriteInstallation(@host.ClientEffectUpdateTargetIssue)
  ForeignOriginal
}

///|
/// Select the listing and writable declarations from the same original Read.
/// Their physical acquisition and Effect authority are checked at dispatch.
pub fn NativeLocalJournalCapture::prepare_file_installation_ports(
  self : Self,
  source : LocalProjectMockSourceDeclaration,
  principal : String,
  include_listings~ : Bool,
  effect_runtime_cid~ : String? = None,
  current~ : () -> Bool = () => true,
) -> Result[
  (LocalProjectMockFileSource?, Array[LocalProjectMockWriteInstallation]),
  NativeLocalFileWriteInstallationIssue,
] {
  let listings = include_listings && !source._retained_files.is_empty()
  let runtime_cid = if source._retained_writes.is_empty() {
    None
  } else {
    effect_runtime_cid
  }
  if !listings && runtime_cid is None {
    return Ok((None, []))
  }
  let scope = match
    self.authority_scope_cid_in_original_read(
      principal,
      source._retained_connection,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Authority(issue))
  }
  if !current() {
    return Err(ForeignOriginal)
  }
  let writes = match runtime_cid {
    Some(cid) =>
      match local_project_mock_write_installations(source, cid, scope) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    None => []
  }
  if listings {
    match local_project_mock_file_source(source, scope) {
      Ok(listing) => Ok((Some(listing), writes))
      Err(issue) => Err(Listing(issue))
    }
  } else {
    Ok((None, writes))
  }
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
  let declaration = source._retained_declaration
  guard @native_engine.registered_file_effect_codec(
      declaration.connector_registration,
      declaration.connector_version,
    )
    is Some(codec) else {
    return Err(ForeignOriginal)
  }
  let result : Array[LocalProjectMockWriteInstallation] = []
  let (binding, owner) = match
    native_local_row_effect_installation(
      declaration,
      source._retained_scope_cid,
      scope,
      runtime_cid,
      source._retained_connection,
      source._retained_writes.map(write => {
        Json::string(write.mapping.mapping_cid)
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for write in source._retained_writes {
    // Target identity comes from Common's SAME full Mapping, never its alias.
    let body = @json.parse(write.mapping.body) catch { _ => Json::null() }
    let target = match body {
      Object(fields) => fields.get("target_ref")
      _ => None
    }
    guard target is Some(String(target)) else { return Err(ForeignOriginal) }
    result.push({
      _retained_source: source,
      write,
      codec,
      binding,
      owner,
      target,
    })
  }
  Ok(result)
}

///|
/// The original Source scope, authority, runtime and ordered Mapping inventory
/// identify a row installation. Neither a query alias nor a grant is an owner.
fn native_local_row_effect_installation(
  declaration : @rows.RowDeclaration,
  source_scope_cid : String,
  scope : String,
  runtime_cid : String,
  connection : String,
  mappings : Array[Json],
) -> Result[(String, (String, String)), NativeLocalFileWriteInstallationIssue] {
  let binding = match
    local_project_mock_file_cid({
      "source_scope_cid": Json::string(source_scope_cid),
      "authority_scope_cid": Json::string(scope),
      "mapping_cids": Json::array(mappings),
    }) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let facts : Json = {
    "connector_registration": Json::string(declaration.connector_registration),
    "connector_revision": Json::string(declaration.connector_version),
    "runtime_bundle_cid": Json::string(runtime_cid),
    "binding_cid": Json::string(binding),
    "connection": Json::string(connection),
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
  Ok((binding, owner))
}

///|
/// The caller retains both arrays even when a later declaration fails.
pub fn NativeLocalJournalCapture::bind_declaration_ports(
  self : Self,
  declarations : NativeLocalDeclaredFileSources,
  principal : String,
  include_listings~ : Bool,
  effect_runtime_cid~ : String?,
  current~ : () -> Bool,
) -> Result[Unit, NativeLocalFileWriteInstallationIssue] {
  guard declarations.listings is Some(listings) else {
    return Err(ForeignOriginal)
  }
  for source in declarations.declarations {
    match
      self.prepare_file_installation_ports(
        source,
        principal,
        include_listings~,
        effect_runtime_cid~,
        current~,
      ) {
      Ok((listing, writes)) => {
        if listing is Some(value) {
          listings.push(value)
        }
        declarations.effect_writes.append(writes)
      }
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}
