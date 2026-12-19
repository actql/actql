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
