///|
/// Private nominal issuer identity. It retains no material, Run or preparation.
/// Proofs refer to this constant; the issuer never refers back to a proof.
let original_effect_materials_issuer : Ref[Unit] = Ref(())

///|
/// Exact bytes issued under the original preparation's normalization Owner.
/// This process-local projection is not a serializable transport credential.
struct ClientEffectIssuedNormalizationMaterials {
  issuer : Ref[Unit]
  original : ClientEffectNormalization
  compilation : ClientEffectCompilation
  run_cid : String
  prepared_cid : String
  authorization_cid : String
  request : ClientRequestIdentity?
  wire : String
  mut materials_cid : String?
  normalization_profile : ClientEffectNormalizationInventory?
}

///|
/// Issue caller-owned original bytes before dispatch. Caller-supplied wire
/// cannot create this projection. Approval and current authority stay separate.
pub fn issue_prepared_client_effect_normalization_materials(
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  original : ClientEffectNormalization,
  request~ : ClientRequestIdentity? = None,
  before_body~ : (String, Int32, Int32, Int32) -> Bool,
) -> Result[
  ClientEffectIssuedNormalizationMaterials,
  ClientEffectRunMaterialsIssue,
] {
  let wire = match
    issue_prepared_client_effect_run_materials(
      allowed,
      definition,
      request~,
      normalization=Some(original),
      before_body~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    retain_issued_effect_normalization_materials(
      allowed, definition, original, request, wire,
    ),
  )
}

///|
pub(all) enum ClientEffectRunOriginalsIssue {
  Definition(ClientEffectCompiledRunIssue)
  Materials(ClientEffectRunMaterialsIssue)
}

///|
/// Issue one checked Run binding and project its original normalization
/// materials. Live admission still uses the original Request and wire.
pub fn issue_bound_client_effect_run_originals(
  allowed : ClientEffectAllowedRun,
  scope_id : String,
  run_id : String,
  created_at : String,
  valid_until : String,
  original : ClientEffectNormalization,
  request : ClientRequestIdentity,
  before_body~ : (String, Int32, Int32, Int32) -> Bool,
) -> Result[
  (
    @publication.PublicationContract,
    PreparedClientEffectRun,
    ClientEffectIssuedNormalizationMaterials,
  ),
  ClientEffectRunOriginalsIssue,
] {
  let (definition, bound) = match
    issue_bound_client_effect_run_definition(
      allowed, scope_id, run_id, created_at, valid_until,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Definition(issue))
  }
  project_bound_client_effect_run_materials(
    allowed,
    definition,
    Some(request),
    Some(original),
    before_body,
  )
  .map_err(issue => ClientEffectRunOriginalsIssue::Materials(issue))
  .bind(wire => {
    // The adopted Journal uses the existing Run Materials frame for its
    // complete set of chunks. Refuse before accepting any Run or Source work.
    guard @scalar.admit_utf8_length(
        wire,
        @remote.REMOTE_RUN_MATERIALS_MAX_BYTES,
      )
      is Ok(_) else {
      return Err(
        Materials(Input(MaterialsConstructionRefused("run_materials"))),
      )
    }
    Ok(
      (
        definition,
        bound,
        retain_issued_effect_normalization_materials(
          allowed,
          definition,
          original,
          Some(request),
          wire,
        ),
      ),
    )
  })
}

///|
fn retain_issued_effect_normalization_materials(
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  original : ClientEffectNormalization,
  request : ClientRequestIdentity?,
  wire : String,
) -> ClientEffectIssuedNormalizationMaterials {
  // No reverse index on the preparation: each Run's bytes are retained only
  // by its caller/admitted custody. The opaque type has no public constructor.
  {
    issuer: original_effect_materials_issuer,
    original,
    compilation: allowed.compilation,
    run_cid: @publication.publication_contract_identity(definition),
    prepared_cid: @publication.run_evidence_value_identity(allowed.prepared),
    authorization_cid: @publication.run_evidence_value_identity(
      allowed.authorization,
    ),
    request,
    wire,
    materials_cid: None,
    normalization_profile: allowed.compilation.normalization_profile,
  }
}

///|
pub fn client_effect_issued_normalization_materials_wire(
  issued : ClientEffectIssuedNormalizationMaterials,
) -> String {
  issued.wire
}

///|
/// The immutable wire has one derived digest in its original nominal Owner.
/// Wire-only consumers do not request or compute it.
fn original_effect_materials_cid(
  issued : ClientEffectIssuedNormalizationMaterials,
) -> String {
  match issued.materials_cid {
    Some(value) => value
    None => {
      let value = "sha256:" + @sha.hex(@utf8.encode(issued.wire))
      issued.materials_cid = Some(value)
      value
    }
  }
}

///|
fn original_effect_materials_match(
  issued : ClientEffectIssuedNormalizationMaterials,
  wire : String,
  run_cid : String,
) -> Bool {
  issued.wire == wire &&
  issued.run_cid == run_cid &&
  physical_equal(issued.compilation.owner, issued.original.owner) &&
  same_client_effect_normalization_profile(
    issued.normalization_profile,
    issued.compilation.normalization_profile,
  ) &&
  physical_equal(issued.issuer, original_effect_materials_issuer) &&
  prepared_client_effect_normalization_evidence(
    issued.original.owner,
    issued.original,
  )
  is Ok(_)
}

///|
/// Exact journal custody retained by the existing original Run material
/// admission. It grants neither execution, approval nor current authority.
struct ClientEffectNormalizationMaterialCustody {
  issued : ClientEffectIssuedNormalizationMaterials?
  compilation : ClientEffectCompilation
  run_cid : String
  prepared_cid : String
  authorization_cid : String
  request : ClientRequestIdentity?
  journal_wire : String
  journal : @publication.RunEvidenceValue
  inventory : ClientEffectNormalizationInventory
  materials_cid : String
}

///|
/// Project the journal retained by the original admitted material Owner.
/// Saved bytes were checked at admission. This operation does not prepare,
/// compile, issue a journal, refresh lifetime/authority, acquire Source input
/// or perform Provider I/O.
pub fn restore_client_effect_run_normalization(
  materials : ClientEffectRunMaterials,
) -> Result[@publication.RunEvidenceValue, ClientEffectNormalizationIssue] {
  let prepared = materials.prepared
  if !physical_equal(materials.compilation.owner, prepared) ||
    !physical_equal(materials.compilation, materials.allowed.compilation) {
    return Err(ForeignMaterials)
  }
  guard materials.normalization is Some(custody) else {
    return Err(MissingOriginalJournal)
  }
  // Issuance or saved-material admission already bound this immutable tuple.
  // These local identity checks do not rebuild its checked Effect DAG.
  guard prepared.normalization_custody is Some(original) &&
    physical_equal(custody, original) &&
    physical_equal(custody.compilation, materials.compilation) &&
    custody.run_cid ==
    @publication.publication_contract_identity(materials.run_definition) &&
    custody.prepared_cid ==
    @publication.run_evidence_value_identity(materials.allowed.prepared) &&
    custody.authorization_cid ==
    @publication.run_evidence_value_identity(materials.allowed.authorization) &&
    custody.request == materials.request else {
    return Err(ForeignMaterials)
  }
  match custody.issued {
    Some(issued) =>
      if !original_effect_materials_match(issued, issued.wire, custody.run_cid) ||
        custody.materials_cid != original_effect_materials_cid(issued) ||
        custody.journal_wire !=
        @publication.run_evidence_value_json(issued.original.journal) {
        return Err(UnverifiedOriginalMaterials)
      }
    None =>
      // Generic wire cannot select the legacy path. The private compilation
      // profile was admitted through the saved invocation and exact Run CID.
      if materials.compilation.normalization_profile is None {
        return Err(UnverifiedOriginalMaterials)
      }
  }
  // The retained original checker inventory, not wire shape or execution
  // success, supplies the applicability proof. Missing/unsupported proof
  // remains a refusal even if the supplied journal has the fixed empty CID.
  let inventory = match materials.compilation.normalization_profile {
    Some(inventory) => {
      if !client_effect_normalization_inventory_matches(inventory, prepared) {
        return Err(ForeignPreparation)
      }
      inventory
    }
    None => {
      guard custody.issued is Some(issued) &&
        issued.normalization_profile is None &&
        issued.original.inventory is MappedCreate(_) else {
        return Err(UnverifiedOriginalMaterials)
      }
      // Existing nominal create material custody on the legacy Template is
      // retained. It does not authorize update or unverified wire restoration.
      if !(custody.inventory is MappedCreate(_)) {
        return Err(ForeignCatalog)
      }
      if !client_effect_normalization_inventory_matches(
          custody.inventory,
          prepared,
        ) {
        return Err(ForeignPreparation)
      }
      custody.inventory
    }
  }
  let journal = custody.journal
  if custody.journal_wire != @publication.run_evidence_value_json(journal) {
    return Err(SubstitutedJournal)
  }
  // Saved Source journal correspondence was checked at original material
  // admission. Empty profiles also retain their independently frozen digest.
  if client_effect_normalization_inventory_journal_cid(inventory)
    is Some(expected) &&
    @publication.run_evidence_value_identity(journal) != expected {
    return Err(SubstitutedJournal)
  }
  Ok(journal)
}

///|
/// Retained material digest for custody correlation; no transport signature
/// or current authorization is inferred from this content identity.
pub fn client_effect_normalization_materials_cid(
  materials : ClientEffectRunMaterials,
) -> String? {
  guard restore_client_effect_run_normalization(materials) is Ok(_) &&
    materials.normalization is Some(custody) else {
    return None
  }
  Some(custody.materials_cid)
}

///|
/// Decode the published finite journal without invoking its original issuer.
/// Applicability and provenance are separate: inventory plus the original
/// Run's bound compiler profile are required before returning review custody.
fn admit_effect_normalization_material_journal(
  wire : String,
  inventory : ClientEffectNormalizationInventory,
) -> Result[@publication.RunEvidenceValue, ClientEffectNormalizationIssue] {
  let journal = match
    @publication.admit_run_evidence_value(
      "normalization_journal", wire, 1024, 32, 8,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  if wire != @publication.run_evidence_value_json(journal) {
    return Err(SubstitutedJournal)
  }
  if client_effect_normalization_inventory_journal_cid(inventory)
    is Some(expected) &&
    @publication.run_evidence_value_identity(journal) != expected {
    return Err(SubstitutedJournal)
  }
  if client_effect_normalization_journal_inventory(inventory)
    is Some((computation, catalog)) {
    // The admitted journal owns its verified digest. Compare the complete
    // canonical wire to the actual checked completion occurrences without making
    // a second journal or reissuing a digest from the saved input.
    let matches = try {
      let comparison = @encode.comparing_writer(wire, 1024, 32, 8)
      match
        emit_local_common_normalization_journal(
          computation,
          comparison,
          identity=Some(@publication.run_evidence_value_identity(journal)),
          rule_catalog_cid=Some(catalog),
        ) {
        Err(_) => return Err(ForeignPreparation)
        Ok(_) => ()
      }
      let (matches, _, _, _) = @encode.finish_comparison_usage(comparison)
      matches
    } catch {
      _ => false
    }
    if !matches {
      return Err(SubstitutedJournal)
    }
  }
  Ok(journal)
}
