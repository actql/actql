///|
pub(all) enum ClientEffectNormalizationIssue {
  Inventory(@checked.CompletionFreeInventoryIssue)
  ForeignPreparation
  ForeignMaterials
  MissingOriginalJournal
  UnverifiedOriginalMaterials
  ForeignCatalog
  SubstitutedJournal
  Evidence(@publication.RunEvidenceValueIssue)
}

///|
/// Original preparation owns the completion inventory and its issued bytes.
/// The normative journal preimage has no additional Program binding fields;
/// this opaque projection and the original materials chain own those links.
priv enum ClientEffectNormalizationKind {
  MappedCreate(@checked.CompletionFreeInventory)
  CommonMappedCreate(
    @checked.EffectProgramStaticCandidate,
    @checked.LocalCommonNormalizationInventory,
  )
  RegisteredCommand(
    @checked.EffectProgramStaticCandidate,
    @checked.LocalCommonNormalizationInventory,
  )
  LocalUpdate(@checked.LocalUpdateCompletionFreeInventory)
  CommonUpdate(@checked.LocalCommonUpdateCompletionFreeInventory)
  ScalarUpsert(@checked.LocalCommonUpdateCompletionFreeInventory)
  SourceCompletedUpdate(@checked.LocalCommonUpdateSourceNormalizationInventory)
  FileMutation(@checked.LocalCommonFileMutationNormalizationInventory)
}

///|
struct ClientEffectNormalizationInventory {
  kind : ClientEffectNormalizationKind
  profile : String
  journal : ClientNormalizationJournalOriginal
  construction : ClientLocalNormalizationConstruction
}

///|
struct ClientEffectNormalization {
  owner : PreparedClientEffectComputation
  inventory : ClientEffectNormalizationInventory
  journal : @publication.RunEvidenceValue
}

///|
pub fn client_effect_completion_free_catalog_cid() -> String {
  "sha256:ea21a2a2ab522cbf960c5e97120648e351db7c127768101502210ed7d8fcfb38"
}

///|
pub fn client_effect_local_update_completion_free_catalog_cid() -> String {
  "sha256:9ba6d5dff43cd54b0d61d6923fd4cb3143e1a5e238bad20b297133393d783468"
}

///|
fn client_effect_common_update_completion_free_catalog_cid() -> String {
  "sha256:1263116a02d125a0c66f2445a175075d4ec333e56f3d003d35e9d51065fecf8f"
}

///|
fn client_effect_source_update_normalization_catalog_cid() -> String {
  "sha256:2ec2fd95b3aa1bfcddaf87bcf2a383321fb0d17b39917b65da6f3cde10a6dae8"
}

///|
// Only the audited original supplies the cardinality. A saved journal or
// caller cannot elect the single-member catalog for an ordered Effect Set.
fn client_effect_common_mapped_create_profile(
  candidate : @checked.EffectProgramStaticCandidate,
) -> (String, String) {
  if @syntax.effect_header_count(
      @checked.effect_program_static_headers(candidate),
    ) >
    1 {
    (
      "actql-local-common-ordered-mapped-create-normalization/0.1", "sha256:d91ad4e72decb8d8be495d80f4e8df949f7e6a9bb353bae5f1cb215e666b3ed3",
    )
  } else {
    (
      "actql-local-common-mapped-create-normalization/0.1", "sha256:2075ece6d128a994a837014da3c1db57c183e0d8908eb17deff99bfab2c84837",
    )
  }
}

///|
fn client_effect_registered_command_normalization_catalog_cid() -> String {
  "sha256:7baef0d1e8bdf7ee8e9cfe0840b9688bcbd547fca94f0394591841b2830becef"
}

///|
fn client_effect_file_mutation_normalization_catalog_cid() -> String {
  "sha256:285121175723e4625c80ad55a9603140a83035d4ee2d4a38ff3ea581f61f8523"
}

///|
fn client_effect_file_mutation_profile(
  inventory : @checked.LocalCommonFileMutationNormalizationInventory,
) -> (String, String) {
  if @checked.local_common_file_mutation_normalization_ordered(inventory) {
    (
      "actql-local-common-ordered-file-mutation-normalization/0.1", "sha256:c223b3b669fb28ecb9d3e4f38d88642c93293d37623f775cc41aac79f4ba194b",
    )
  } else {
    (
      "actql-local-common-file-mutation-normalization/0.1",
      client_effect_file_mutation_normalization_catalog_cid(),
    )
  }
}

///|
/// Catalog selection follows the nominal inventory owned by the original
/// preparation. A transported catalog field is not a profile selection.
pub fn client_effect_normalization_catalog_cid(
  value : ClientEffectNormalization,
) -> String {
  value.inventory.journal.catalog
}

///|
fn client_effect_normalization_inventory_profile(
  inventory : ClientEffectNormalizationInventory,
) -> (String, String) {
  (inventory.profile, inventory.journal.catalog)
}

///|
fn audited_client_effect_normalization(
  kind : ClientEffectNormalizationKind,
  limits : @checked.CompileArtifactLimits,
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
  let (profile, base_catalog) = match kind {
    MappedCreate(_) =>
      (
        "actql-resident-effect-completion-free/0.1",
        client_effect_completion_free_catalog_cid(),
      )
    CommonMappedCreate(candidate, _) =>
      client_effect_common_mapped_create_profile(candidate)
    RegisteredCommand(_, _) =>
      (
        "actql-local-common-registered-command-normalization/0.1",
        client_effect_registered_command_normalization_catalog_cid(),
      )
    LocalUpdate(_) =>
      (
        "actql-local-update-completion-free/0.1",
        client_effect_local_update_completion_free_catalog_cid(),
      )
    CommonUpdate(_) =>
      (
        "actql-local-common-update-completion-free/0.1",
        client_effect_common_update_completion_free_catalog_cid(),
      )
    ScalarUpsert(_) =>
      (
        "actql-local-common-scalar-upsert-completion-free/0.1", "sha256:42c3c3cc795a5d9cb1ef016c559fb9d020bcea0e7a026577cba8db7a16dd9bc8",
      )
    SourceCompletedUpdate(_) =>
      (
        "actql-local-common-update-source-normalization/0.1",
        client_effect_source_update_normalization_catalog_cid(),
      )
    FileMutation(value) => client_effect_file_mutation_profile(value)
  }
  let computation = client_effect_normalization_computation(kind)
  let catalog = match computation {
    Some(original) if @checked.local_common_normalization_uses_case_completion(
        original,
      ) => local_case_else_normalization_catalog_cid()
    Some(original) if @checked.local_common_normalization_uses_relation_completion(
        original,
      ) => common_normalization_catalog_cid(original)
    _ => base_catalog
  }
  let journal = { computation, catalog, }
  measure_common_normalization_construction(journal, limits)
  .map_err(effect_common_normalization_issue)
  .map(construction => { kind, profile, journal, construction, })
}

///|
fn same_client_effect_normalization_profile(
  left : ClientEffectNormalizationInventory?,
  right : ClientEffectNormalizationInventory?,
) -> Bool {
  // Profile equality is not inventory custody. Physical Owner checks are
  // required separately before compilation, issuance and material readback.
  match (left, right) {
    (None, None) => true
    (Some(left), Some(right)) =>
      client_effect_normalization_inventory_profile(left) ==
      client_effect_normalization_inventory_profile(right)
    _ => false
  }
}

///|
fn checked_client_effect_normalization_inventory(
  owner : PreparedClientEffectComputation,
  allow_file_mutation~ : Bool = false,
  allow_registered_command~ : Bool = false,
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
  if owner.normalization is Some(original) &&
    physical_equal(original.owner, owner) &&
    client_effect_normalization_inventory_matches(original.inventory, owner) {
    if (original.inventory.kind is FileMutation(_) && !allow_file_mutation) ||
      (
        original.inventory.kind is RegisteredCommand(_, _) &&
        !allow_registered_command
      ) {
      return Err(Inventory(ProfileNotInstalled))
    }
    return Ok(original.inventory)
  }
  select_client_effect_normalization_inventory(
    owner.candidate,
    published_store=prepared_client_effect_published_store_selected(owner),
    allow_file_mutation~,
    allow_registered_command~,
  ).bind(kind => {
    audited_client_effect_normalization(kind, owner.compiler.artifacts)
  })
}

///|
fn client_effect_file_mutation_headers(
  headers : @syntax.EffectHeaders,
) -> (Bool, Bool) {
  let mut deleting = false
  let mut ordered = false
  for index in 0..<@syntax.effect_header_count(headers) {
    let checked_header = @syntax.effect_header_at(headers, index).unwrap()
    deleting = deleting ||
      @syntax.effect_header_kind(checked_header) == "delete"
    let body = @decode.open_object(@syntax.effect_header_body(checked_header)).unwrap()
    ordered = ordered ||
      @decode.lookup(body, "match_tuple") is Some(_) ||
      @decode.lookup(body, "key_tuple") is Some(_)
  }
  (deleting, ordered)
}

///|
/// Select from the original static Effect closure before issuing any journal.
fn select_client_effect_normalization_inventory(
  candidate : @checked.EffectProgramStaticCandidate,
  published_store~ : Bool,
  allow_file_mutation~ : Bool,
  allow_registered_command~ : Bool,
) -> Result[ClientEffectNormalizationKind, ClientEffectNormalizationIssue] {
  let headers = @checked.effect_program_static_headers(candidate)
  guard @syntax.effect_header_at(headers, 0) is Some(header) else {
    return Err(Inventory(ProfileNotInstalled))
  }
  if allow_file_mutation {
    let (deleting, ordered) = client_effect_file_mutation_headers(headers)
    if deleting || ordered {
      return @checked.effect_program_common_file_mutation_normalization_inventory(
          candidate,
          ordered~,
        )
        .map(fn(value) { FileMutation(value) })
        .map_err(fn(issue) { Inventory(issue) })
    }
  }
  match @syntax.effect_header_kind(header) {
    "command" if allow_registered_command =>
      @checked.effect_program_registered_command_normalization_inventory(
        candidate,
        published_store~,
      )
      .map(value => RegisteredCommand(candidate, value))
      .map_err(issue => Inventory(issue))
    "create" =>
      match @checked.effect_program_completion_free_inventory(candidate) {
        Ok(value) => Ok(MappedCreate(value))
        Err(ForeignPreparation) => Err(Inventory(ForeignPreparation))
        Err(_) =>
          @checked.effect_program_common_mapped_create_normalization_inventory(
            candidate,
          )
          .map(value => CommonMappedCreate(candidate, value))
          .map_err(issue => Inventory(issue))
      }
    "upsert" =>
      @checked.effect_program_common_scalar_upsert_completion_free_inventory(
        candidate,
      )
      .map(value => ScalarUpsert(value))
      .map_err(issue => Inventory(issue))
    "update" =>
      match
        @checked.effect_program_local_update_completion_free_inventory(
          candidate,
        ) {
        Ok(value) => Ok(LocalUpdate(value))
        Err(issue) =>
          checked_client_effect_common_update_inventory(candidate, issue)
      }
    _ => Err(Inventory(ProfileNotInstalled))
  }
}

///|
fn checked_client_effect_common_update_inventory(
  candidate : @checked.EffectProgramStaticCandidate,
  narrow_issue : @checked.CompletionFreeInventoryIssue,
) -> Result[ClientEffectNormalizationKind, ClientEffectNormalizationIssue] {
  match
    @checked.effect_program_common_update_normalization_inventory(candidate) {
    Ok(CompletionFree(value)) =>
      if narrow_issue is CompletionObserved &&
        !@checked.local_common_normalization_uses_case_completion(
          @checked.local_common_update_normalization_computation(value),
        ) {
        Err(Inventory(CompletionObserved))
      } else {
        Ok(CommonUpdate(value))
      }
    Ok(SourceCompleted(value)) => Ok(SourceCompletedUpdate(value))
    Err(ProfileNotInstalled) if narrow_issue is CompletionObserved =>
      Err(Inventory(CompletionObserved))
    Err(issue) => Err(Inventory(issue))
  }
}

///|
/// Observe a definite absence of a normalization profile for the checked
/// Effect. If the File route has yet to be selected, do not draw conclusions
/// from an audit that applies to only one possible route.
pub fn client_effect_normalization_profile_unavailable(
  candidate : @checked.EffectProgramStaticCandidate,
  published_store~ : Bool,
  allow_file_mutation~ : Bool?,
  allow_registered_command~ : Bool,
) -> Bool {
  let allow_file_mutation = match allow_file_mutation {
    Some(available) => available
    None => {
      let (deleting, ordered) = client_effect_file_mutation_headers(
        @checked.effect_program_static_headers(candidate),
      )
      if deleting || ordered {
        return false
      }
      false
    }
  }
  select_client_effect_normalization_inventory(
    candidate,
    published_store~,
    allow_file_mutation~,
    allow_registered_command~,
  )
  is Err(Inventory(ProfileNotInstalled | CompletionObserved))
}

///|
fn client_effect_normalization_inventory_matches(
  inventory : ClientEffectNormalizationInventory,
  owner : PreparedClientEffectComputation,
) -> Bool {
  match inventory.kind {
    MappedCreate(inventory) =>
      @checked.completion_free_inventory_matches(inventory, owner.candidate)
    CommonMappedCreate(candidate, inventory)
    | RegisteredCommand(candidate, inventory) =>
      physical_equal(candidate, owner.candidate) &&
      @checked.local_common_normalization_inventory_matches(
        inventory,
        @checked.effect_program_static_checked_computation(candidate),
      )
    LocalUpdate(inventory) =>
      @checked.local_update_completion_free_inventory_matches(
        inventory,
        owner.candidate,
      )
    CommonUpdate(inventory) | ScalarUpsert(inventory) =>
      @checked.local_common_update_completion_free_inventory_matches(
        inventory,
        owner.candidate,
      )
    SourceCompletedUpdate(inventory) =>
      @checked.local_common_update_source_normalization_inventory_matches(
        inventory,
        owner.candidate,
      )
    FileMutation(inventory) =>
      @checked.local_common_file_mutation_normalization_inventory_matches(
        inventory,
        owner.candidate,
      )
  }
}

///|
/// Issue only from the inventory retained by the original checked preparation.
/// No parse, compile, Source acquisition or physical Effect operation occurs.
pub fn issue_prepared_client_effect_normalization(
  owner : PreparedClientEffectComputation,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  if owner.normalization is Some(original) {
    return if original.inventory.kind is MappedCreate(_) {
      Ok(original)
    } else {
      Err(Inventory(ProfileNotInstalled))
    }
  }
  @checked.effect_program_completion_free_inventory(owner.candidate)
  .map_err(issue => ClientEffectNormalizationIssue::Inventory(issue))
  .bind(value => {
    audited_client_effect_normalization(
      MappedCreate(value),
      owner.compiler.artifacts,
    ).bind(selected => issue_effect_common_normalization(owner, selected))
  })
}

///|
/// Extend the same preparation-owned normalization issuer for the installed
/// Local update slice. Checking, audit and current write authority are distinct
/// obligations. This projection never starts an observation or physical write.
pub fn issue_prepared_client_effect_local_update_normalization(
  owner : PreparedClientEffectComputation,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  if owner.normalization is Some(original) {
    return if original.inventory.kind is LocalUpdate(_) {
      Ok(original)
    } else {
      Err(Inventory(ProfileNotInstalled))
    }
  }
  @checked.effect_program_local_update_completion_free_inventory(
    owner.candidate,
  )
  .map_err(issue => ClientEffectNormalizationIssue::Inventory(issue))
  .bind(value => {
    audited_client_effect_normalization(
      LocalUpdate(value),
      owner.compiler.artifacts,
    ).bind(selected => issue_effect_common_normalization(owner, selected))
  })
}

///|
/// Select only the inventory retained by the original checked Effect kind.
/// Both paths reuse their existing issuer and exact preparation-owned proof;
/// neither a caller profile nor a failed alternate issuer selects this kind.
pub fn issue_prepared_client_effect_selected_normalization(
  owner : PreparedClientEffectComputation,
  allow_source_completion~ : Bool = false,
  allow_file_mutation~ : Bool = false,
  allow_registered_command~ : Bool = false,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  issue_prepared_client_effect_normalization_in_material_frame(
    owner,
    (_, _, _, _) => true,
    allow_source_completion~,
    allow_file_mutation~,
    allow_registered_command~,
  )
}

///|
/// The installed original already owns the material reservation. Charge
/// the measured writer before constructing the journal on that reservation.
pub fn issue_prepared_client_effect_normalization_in_material_frame(
  owner : PreparedClientEffectComputation,
  before_body : (String, Int32, Int32, Int32) -> Bool,
  allow_source_completion~ : Bool,
  allow_file_mutation~ : Bool,
  allow_registered_command~ : Bool,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  let selected = match
    checked_client_effect_normalization_inventory(
      owner,
      allow_file_mutation~,
      allow_registered_command~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !allow_source_completion &&
    selected.journal.computation is Some(computation) &&
    @checked.local_common_normalization_uses_source_completion(computation) {
    return Err(Inventory(CompletionObserved))
  }
  if owner.normalization is None {
    let shape = selected.construction.complete
    if !before_body("normalization", shape.bytes, shape.nodes, shape.depth) {
      return Err(Evidence(@publication.RunEvidenceInvalidLimits))
    }
  }
  let original = issue_effect_common_normalization(owner, selected)
  match original {
    Err(issue) => Err(issue)
    Ok(proof) =>
      prepared_client_effect_normalization_evidence(owner, proof).map(fn(_) {
        proof
      })
  }
}

///|
/// A copied or foreign preparation cannot take another original journal.
/// Definition, semantics and check-environment identity are inherited from
/// this exact preparation owner, rather than inferred from equal source bytes.
pub fn prepared_client_effect_normalization_evidence(
  owner : PreparedClientEffectComputation,
  value : ClientEffectNormalization,
) -> Result[@publication.RunEvidenceValue, ClientEffectNormalizationIssue] {
  let matches = client_effect_normalization_inventory_matches(
    value.inventory,
    owner,
  )
  if !physical_equal(owner, value.owner) ||
    !(owner.normalization is Some(original) && physical_equal(original, value)) ||
    !matches {
    return Err(ForeignPreparation)
  }
  Ok(value.journal)
}

///|
/// Re-admit saved bytes against the original projection without issuing a new
/// journal or repeating preparation. Cross-process materials restoration is a
/// separate connection; an arbitrary journal alone is not an inventory proof.
pub fn restore_prepared_client_effect_normalization(
  owner : PreparedClientEffectComputation,
  original : ClientEffectNormalization,
  wire : String,
  catalog_cid : String,
) -> Result[@publication.RunEvidenceValue, ClientEffectNormalizationIssue] {
  let expected = match
    prepared_client_effect_normalization_evidence(owner, original) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if catalog_cid != client_effect_normalization_catalog_cid(original) {
    return Err(ForeignCatalog)
  }
  if wire != @publication.run_evidence_value_json(expected) {
    return Err(SubstitutedJournal)
  }
  Ok(expected)
}

///|
fn client_effect_normalization_computation(
  kind : ClientEffectNormalizationKind,
) -> @checked.LocalCommonNormalizationInventory? {
  match kind {
    RegisteredCommand(_, inventory) | CommonMappedCreate(_, inventory) =>
      Some(inventory)
    CommonUpdate(inventory) | ScalarUpsert(inventory) =>
      Some(@checked.local_common_update_normalization_computation(inventory))
    SourceCompletedUpdate(inventory) =>
      Some(
        @checked.local_common_update_source_normalization_computation(inventory),
      )
    FileMutation(inventory) =>
      Some(
        @checked.local_common_file_mutation_normalization_computation(inventory),
      )
    MappedCreate(_) | LocalUpdate(_) => None
  }
}

///|
fn issue_effect_common_normalization(
  owner : PreparedClientEffectComputation,
  selected : ClientEffectNormalizationInventory,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  if owner.normalization is Some(original) {
    guard same_client_effect_normalization_profile(
      Some(original.inventory),
      Some(selected),
    ) else {
      return Err(Inventory(ProfileNotInstalled))
    }
    return Ok(original)
  }
  guard client_effect_normalization_inventory_matches(selected, owner) else {
    return Err(ForeignPreparation)
  }
  let journal = match
    seal_measured_common_normalization_journal(
      selected.journal,
      selected.construction,
    ) {
    Err(issue) => return Err(effect_common_normalization_issue(issue))
    Ok(value) => value
  }
  let original = { owner, inventory: selected, journal, }
  owner.normalization = Some(original)
  Ok(original)
}

///|
fn effect_common_normalization_issue(
  issue : ClientLocalNormalizationIssue,
) -> ClientEffectNormalizationIssue {
  match issue {
    ForeignPreparation => ForeignPreparation
    ForeignCatalog => ForeignCatalog
    SubstitutedJournal => SubstitutedJournal
    Evidence(value) => Evidence(value)
    CommonInventory(_) | Inventory(_) =>
      Evidence(@publication.RunEvidenceEncoding)
  }
}
