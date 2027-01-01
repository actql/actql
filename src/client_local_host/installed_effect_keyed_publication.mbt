///|
// The existing publication phase owns both Source-only codec entrances. Its
// actual emitter geometry is measured before allocation and grows this SAME
// body; an emission refusal cannot acquire another Source/Run or change Allow.
fn reserve_installed_effect_keyed_encoding(
  owner : ClientInstalledManagedRun,
  plan : ClientInstalledEffectManagedPlan,
  request : @publication_host.ClientRequestIdentity,
  identity : String,
  name : String,
  geometry : @encode.EncodingConstructionGeometry,
  complete_body~ : Bool = false,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  guard effect_unit_publication_capacity(
      [(name, geometry)],
      identity,
      complete_body~,
    )
    is Some(capacity) else {
    return Err(InsufficientCapacity)
  }
  reserve_effect_unit_publication_capacity(owner, plan, request, capacity)
}

///|
/// The same installed issuer consumes both completed Source observations.
/// It never labels a Model contribution or a partial Source as a Unit result.
pub fn issue_installed_effect_keyed_invocation(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : ClientInstalledEffectManagedPlan,
  bound : @publication_host.PreparedClientEffectRun,
  captured : @strategy.CapturedEffectRunDAG,
  compilation : @publication_host.ClientEffectCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  lookup : @publication_host.ClientKeyedLookupInput,
  started : String,
  completed : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (@publication.RunEvidenceValue, @publication.PublicationContract),
  ClientClosedValuesPreparationIssue,
] {
  let control = match
    begin_installed_effect_publication_invocation(
      owner,
      prepared,
      request,
      plan,
      bound,
      captured,
      compilation,
      admission,
      definition,
      plan.captures.length(),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  defer {
    owner.effect_operation_opening = false
  }
  guard plan.model is None &&
    plan.keyed_original is Some(original) &&
    owner.ledger is Some(ledger) &&
    @publication_host.client_effect_keyed_lookup_matches_parent(
      lookup, original, ledger,
    ) else {
    return Err(ForeignOriginal)
  }
  guard @execution.preparation_representation_cost({
      record_headers: 4L,
      reference_slots: 10L,
      scalar_words: 2L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(callback_bytes) &&
    @execution.execution_capacity(callback_bytes, callback_bytes)
    is Some(callback_capacity) else {
    return Err(Installed(InsufficientCapacity))
  }
  match
    reserve_effect_unit_publication_capacity(
      owner, plan, request, callback_capacity,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Installed(issue))
  }
  let failed : Ref[ClientInstalledManagedRunIssue?] = Ref(None)
  let before = (name, geometry) => {
    match
      reserve_installed_effect_keyed_encoding(
        owner,
        plan,
        request,
        @publication.publication_contract_identity(definition),
        name,
        geometry,
        // Only these two invocation emitters measured their self-CID field.
        // Source Unit scope/local-invocation callbacks remain preimages.
        complete_body=true,
      ) {
      Ok(_) => true
      Err(issue) => {
        failed.val = Some(issue)
        false
      }
    }
  }
  let issued = @publication_host.issue_client_effect_keyed_captured_invocation(
    original,
    lookup,
    admission,
    definition,
    started,
    completed,
    max_bytes,
    max_nodes,
    max_depth,
    before_body=Some(before),
  )
  if failed.val is Some(issue) {
    return Err(Installed(issue))
  }
  match issued {
    Err(issue) => Err(PublicationInvocation(issue))
    Ok(value) =>
      finish_installed_effect_publication_invocation(
        owner, plan, bound, captured, control, definition, value,
      )
  }
}
