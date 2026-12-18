///|
// Same command-owned original request. The physical child/ACK is retained on
// the consuming operation separately; a request body alone permits no send.
priv struct LocalNativeSavedEffectFileRow {
  _retained_member_index : Int32
  _retained_row_ordinal : Int32
  _retained_installation : LocalProjectMockWriteInstallation
  _retained_row_binding : LocalProjectMockRowBinding
  request_wire : String
  request_cid : String
  target_cid : String
  outcome_template : String
  identity : String
  changes_wire : String
  version : String
}

///|
fn LocalNativeSavedEffectFileRow::file_write_construction(
  self : Self,
  observed_bytes : Int32?,
) -> (@execution.ExecutionCapacity, Int64)? {
  let provider = self._retained_row_binding.provider
  if provider.has_ordered_key() {
    guard self.ordered_file_mutation("") is Some(mutation) else { return None }
    return @row_file.native_relation_file_ordered_target_construction(
      provider,
      self._retained_installation.write.writable_fields.length(),
      self.identity,
      mutation,
      observed_bytes,
    )
  }
  match self._retained_installation.write.operation {
    "create" =>
      @row_file.native_relation_file_target_insert_construction(
        provider,
        observed_bytes,
        Some(self.changes_wire),
      )
    "delete" =>
      @row_file.native_relation_file_target_delete_construction(
        provider,
        observed_bytes.unwrap_or(0),
      )
    "update" =>
      @row_file.native_relation_file_target_update_construction(
        provider,
        self._retained_installation.write.writable_fields.length(),
        observed_bytes.unwrap_or(0),
        self.changes_wire,
      )
    _ => None
  }
}

///|
fn LocalNativeSavedEffectFileRow::ordered_file_mutation(
  self : Self,
  staging : String,
) -> @row_file.NativeRelationFileTargetMutation? {
  match self._retained_installation.write.operation {
    "delete" => Some(@row_file.DeleteTarget(self.version, staging))
    "upsert" if self.version.is_empty() =>
      Some(@row_file.InsertTarget(self.changes_wire, staging))
    "update" | "upsert" =>
      Some(@row_file.UpdateTarget(self.version, self.changes_wire, staging))
    _ => None
  }
}
