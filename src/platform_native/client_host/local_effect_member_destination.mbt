///|
priv enum NativeLocalEffectDestination {
  FileDestination(LocalProjectMockWriteInstallation)
  RegisteredDestination(
    String,
    String,
    String,
    @installed_effect.InstalledEffectCommitPolicy,
  )
}

///|
// Borrow the checked occurrence and the selected target. This record never
// grants current authority or a physical dispatch.
priv struct NativeLocalEffectMemberDestination {
  header : @syntax.EffectHeader
  destination : NativeLocalEffectDestination
}

///|
fn NativeLocalEffectMemberDestination::commit_subject(
  self : Self,
) -> (String, String, @installed_effect.InstalledEffectCommitPolicy) {
  match self.destination {
    FileDestination(original) =>
      (
        original._retained_source._retained_connection,
        original.write.mapping.resource,
        @installed_effect.AccountDecision,
      )
    RegisteredDestination(_, connection, resource, policy) =>
      (connection, resource, policy)
  }
}

///|
fn NativeLocalEffectMemberDestination::binding(self : Self) -> String {
  match self.destination {
    FileDestination(original) => original.binding
    RegisteredDestination(binding, _, _, _) => binding
  }
}

///|
fn NativeLocalEffectMemberDestination::matches_preview(
  self : Self,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
) -> Bool {
  @publication.effect_preview_member_effect_id(preview, member_index) ==
  Some(@syntax.effect_header_id(self.header)) &&
  @publication.effect_preview_member_kind(preview, member_index) ==
  Some(@syntax.effect_header_kind(self.header)) &&
  @publication.effect_preview_member_source_binding_cid(preview, member_index) ==
  Some(self.binding())
}

///|
// Reopen a File handle against the same Effect occurrence, Mapping and binding
// sealed by the original Preview.
fn bind_saved_file_effect_destination(
  prepared : @host.PreparedClientEffectComputation,
  headers : @syntax.EffectHeaders,
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  installations : Array[LocalProjectMockWriteInstallation],
  max_work : Int32,
) -> NativeLocalEffectMemberDestination? {
  guard @syntax.effect_header_at(headers, member_index) is Some(header) &&
    @publication.effect_preview_member_effect_id(preview, member_index) ==
    Some(@syntax.effect_header_id(header)) &&
    @host.client_effect_member_descriptor(
      prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      max_work,
    )
    is Ok(descriptor) &&
    descriptor.0 == member_index &&
    @publication.effect_preview_member_source_binding_cid(preview, member_index)
    is Some(binding) &&
    @publication.effect_preview_member_resolved_contract(preview, member_index)
    is Some(@publication.Mapping(reference, mapping_cid)) &&
    reference == descriptor.4 &&
    mapping_cid == descriptor.5 &&
    select_native_local_file_effect_installation(
      installations,
      descriptor.2,
      descriptor.3,
      reference,
      mapping_cid,
      binding_cid=Some(binding),
    )
    is Some(installation) else {
    return None
  }
  let selected = { header, destination: FileDestination(installation), }
  if selected.matches_preview(preview, member_index) {
    Some(selected)
  } else {
    None
  }
}

///|
fn native_effect_member_destination_construction(
  count : Int32,
) -> @execution.PreparationRepresentationUnits {
  let members = count.to_int64()
  let array = @execution.preparation_array_representation(1L, members, false).unwrap()
  // Each member keeps its checked header and one target alternative. Target
  // text and the File installation are borrowed from their existing owners.
  {
    ..array,
    record_headers: array.record_headers + 2L * members,
    reference_slots: array.reference_slots + 5L * members,
    scalar_words: array.scalar_words + members,
  }
}
