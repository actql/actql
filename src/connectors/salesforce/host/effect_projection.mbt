///|
/// Project the route and operation from the original admitted write capability.
/// The installation supplies its nominal registration, revision, and driver.
pub fn[T] project_write_effect_declaration(
  installed : @connector.CapabilityImplementations[T],
  registration : @connector.CapabilityRegistration,
  revision : String,
  evidence : @catalog.WriteCapabilityEvidence,
) -> Result[@connector.EffectDeclaration[T], @connector.EffectDeclarationIssue] {
  let provider_operation = evidence.projection.operation
  let operation : @connector.EffectOperation = match provider_operation {
    WriteCreate => Create
    WriteUpdateById => Update
    WriteUpsertByExternalId(_) => Upsert
  }
  let route : @effect.EffectApplyRoute = match evidence.route {
    SerialRows => SingleSerial
    ContinueCollection => CollectionContinue
  }
  let atomicity : @effect.EffectMutationAtomicity = match
    @catalog.write_capability_atomicity {
    @catalog.WriteCapabilityAtomicity::WritePerItem => PerItem
  }
  @connector.prepare_effect_declaration(
    installed,
    registration,
    revision~,
    resource=evidence.projection.resource,
    operation~,
    route~,
    atomicity~,
    credential_operation=@catalog.write_grant_operation(provider_operation),
  )
}
