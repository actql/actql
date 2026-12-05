///|
#derive(Eq, Debug)
pub(all) enum CommentEffectDeclarationIssue {
  WriteSpec(@row_source.RowMappingIssue)
  Installation(@connector.EffectDeclarationIssue)
}

///|
/// Project the selected comment create spec from the original writes.json and
/// the nominal registration of its existing addComment implementation.
pub fn[T] project_comment_effect_declaration(
  installed : @connector.CapabilityImplementations[T],
  registration : @connector.CapabilityRegistration,
  revision : String,
  writes_json : String,
  resource : String,
) -> Result[@connector.EffectDeclaration[T], CommentEffectDeclarationIssue] {
  let spec = match
    @row_source.row_write_spec_from_writes(writes_json, resource) {
    Ok(spec) => spec
    Err(issue) => return Err(WriteSpec(issue))
  }
  @connector.prepare_effect_declaration(
    installed,
    registration,
    revision~,
    resource=spec.resource,
    operation=Create,
    route=SingleSerial,
    atomicity=PerItem,
    credential_operation=spec.permission,
  ).map_err(issue => Installation(issue))
}
