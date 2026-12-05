///|
/// The authored write operation is independent of the physical apply route.
#derive(Eq, Debug)
pub(all) enum EffectOperation {
  Create
  Update
  Upsert
}

///|
/// A provider's write and the exact implementation in this Host's registration.
/// The installation supplies its revision separately from the Host profile version.
pub struct EffectDeclaration[T] {
  registration : CapabilityRegistration
  revision : String
  resource : String
  operation : EffectOperation
  route : @effect.EffectApplyRoute
  atomicity : @effect.EffectMutationAtomicity
  credential_operation : String
  implementation : T
}

///|
#derive(Eq, Debug)
pub(all) enum EffectDeclarationIssue {
  NotAnEffectRegistration
  ImplementationUnavailable
}

///|
/// Project an installed write without invoking its implementation or granting
/// authority to send. The provider supplies its already-checked write facts.
pub fn[T] prepare_effect_declaration(
  installed : CapabilityImplementations[T],
  registration : CapabilityRegistration,
  revision~ : String,
  resource~ : String,
  operation~ : EffectOperation,
  route~ : @effect.EffectApplyRoute,
  atomicity~ : @effect.EffectMutationAtomicity,
  credential_operation~ : String,
) -> Result[EffectDeclaration[T], EffectDeclarationIssue] {
  if !capability_description(registration).effect {
    return Err(NotAnEffectRegistration)
  }
  guard capability_implementation(installed, registration)
    is Some(implementation) else {
    return Err(ImplementationUnavailable)
  }
  Ok({
    registration,
    revision,
    resource,
    operation,
    route,
    atomicity,
    credential_operation,
    implementation,
  })
}
