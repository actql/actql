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
enum ClientEffectNormalizationInventory {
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
  client_effect_normalization_inventory_profile(value.inventory).1
}

///|
fn client_effect_normalization_inventory_profile(
  inventory : ClientEffectNormalizationInventory,
) -> (String, String) {
  let profile = match inventory {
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
  if client_effect_normalization_computation(inventory) is Some(computation) &&
    @checked.local_common_normalization_uses_case_completion(computation) {
    (profile.0, local_case_else_normalization_catalog_cid())
  } else {
    profile
  }
}

///|
fn client_effect_normalization_inventory_journal_cid(
  inventory : ClientEffectNormalizationInventory,
) -> String? {
  match inventory {
    MappedCreate(_) =>
      Some(
        "sha256:849788c9eede8ad674223eb06775c2dba2cf0ed1d02ceb0a5de6ccfeec2cb087",
      )
    LocalUpdate(_) =>
      Some(
        "sha256:e9f69915b6368e0c8e1669b010e57e65f633bd5a8d589d3b3575c2b043f4b44d",
      )
    CommonUpdate(_) if client_effect_normalization_computation(inventory)
      is None =>
      Some(
        "sha256:8b5172ca35db5cd4f35b8e6bbde52243d92b9e9027c2fc4568b8d66a5334ffb1",
      )
    ScalarUpsert(_) if client_effect_normalization_computation(inventory)
      is None =>
      Some(
        "sha256:ad46a56b18341ec26887633817704ff6f95506f6b7c8f7eedb888fb7915699f3",
      )
    CommonUpdate(_) | ScalarUpsert(_) => None
    CommonMappedCreate(_, _)
    | RegisteredCommand(_, _)
    | SourceCompletedUpdate(_)
    | FileMutation(_) => None
  }
}

///|
fn same_client_effect_normalization_profile(
  left : ClientEffectNormalizationInventory?,
  right : ClientEffectNormalizationInventory?,
) -> Bool {
  // Profile equality is not inventory custody. Physical Owner checks are
  // required separately before compilation, issuance and material readback.
  match (left, right) {
    (None, None)
    | (Some(MappedCreate(_)), Some(MappedCreate(_)))
    | (Some(RegisteredCommand(_, _)), Some(RegisteredCommand(_, _)))
    | (Some(LocalUpdate(_)), Some(LocalUpdate(_)))
    | (Some(CommonUpdate(_)), Some(CommonUpdate(_)))
    | (Some(ScalarUpsert(_)), Some(ScalarUpsert(_)))
    | (Some(SourceCompletedUpdate(_)), Some(SourceCompletedUpdate(_))) => true
    (Some(CommonMappedCreate(a, _)), Some(CommonMappedCreate(b, _))) =>
      client_effect_common_mapped_create_profile(a).1 ==
      client_effect_common_mapped_create_profile(b).1
    (Some(FileMutation(left)), Some(FileMutation(right))) =>
      @checked.local_common_file_mutation_normalization_ordered(left) ==
      @checked.local_common_file_mutation_normalization_ordered(right)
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
    if (original.inventory is FileMutation(_) && !allow_file_mutation) ||
      (
        original.inventory is RegisteredCommand(_, _) &&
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
  )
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
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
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
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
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
  match inventory {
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
    return match original.inventory {
      MappedCreate(_) => Ok(original)
      CommonMappedCreate(_, _)
      | LocalUpdate(_)
      | CommonUpdate(_)
      | ScalarUpsert(_)
      | SourceCompletedUpdate(_)
      | RegisteredCommand(_, _)
      | FileMutation(_) => Err(Inventory(ProfileNotInstalled))
    }
  }
  let inventory = match
    @checked.effect_program_completion_free_inventory(owner.candidate) {
    Ok(value) => value
    Err(issue) => return Err(Inventory(issue))
  }
  let wire = "{\"entries\":[],\"rule_catalog_cid\":\"" +
    client_effect_completion_free_catalog_cid() +
    "\",\"version\":\"actql-normalization-journal/0.1\"}"
  let journal = match
    @publication.seal_run_evidence_value(
      "normalization_journal", wire, 1024, 32, 8,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let issued = { owner, inventory: MappedCreate(inventory), journal, }
  owner.normalization = Some(issued)
  Ok(issued)
}

///|
/// Extend the same preparation-owned normalization issuer for the installed
/// Local update slice. Checking, audit and current write authority are distinct
/// obligations. This projection never starts an observation or physical write.
pub fn issue_prepared_client_effect_local_update_normalization(
  owner : PreparedClientEffectComputation,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  if owner.normalization is Some(original) {
    return match original.inventory {
      LocalUpdate(_) => Ok(original)
      MappedCreate(_)
      | CommonMappedCreate(_, _)
      | CommonUpdate(_)
      | ScalarUpsert(_)
      | SourceCompletedUpdate(_)
      | RegisteredCommand(_, _)
      | FileMutation(_) => Err(Inventory(ProfileNotInstalled))
    }
  }
  let inventory = match
    @checked.effect_program_local_update_completion_free_inventory(
      owner.candidate,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Inventory(issue))
  }
  let wire = "{\"entries\":[],\"rule_catalog_cid\":\"" +
    client_effect_local_update_completion_free_catalog_cid() +
    "\",\"version\":\"actql-normalization-journal/0.1\"}"
  let journal = match
    @publication.seal_run_evidence_value(
      "normalization_journal", wire, 1024, 32, 8,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let issued = { owner, inventory: LocalUpdate(inventory), journal, }
  owner.normalization = Some(issued)
  Ok(issued)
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
  let selected = match
    checked_client_effect_normalization_inventory(
      owner,
      allow_file_mutation~,
      allow_registered_command~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = match selected {
    MappedCreate(_) => issue_prepared_client_effect_normalization(owner)
    LocalUpdate(_) =>
      issue_prepared_client_effect_local_update_normalization(owner)
    CommonUpdate(_) | ScalarUpsert(_) =>
      if client_effect_normalization_computation(selected) is Some(_) {
        issue_effect_common_normalization(owner, selected)
      } else {
        issue_common_completion_free_normalization(owner, selected)
      }
    CommonMappedCreate(_, inventory) | RegisteredCommand(_, inventory) =>
      if allow_source_completion ||
        !@checked.local_common_normalization_has_other_completion(inventory) {
        issue_effect_common_normalization(owner, selected)
      } else {
        Err(Inventory(CompletionObserved))
      }
    SourceCompletedUpdate(_) if allow_source_completion =>
      issue_effect_common_normalization(owner, selected)
    SourceCompletedUpdate(_) => Err(Inventory(CompletionObserved))
    FileMutation(inventory) => {
      let computation = @checked.local_common_file_mutation_normalization_computation(
        inventory,
      )
      if !allow_source_completion &&
        @checked.local_common_normalization_has_other_completion(computation) {
        Err(Inventory(CompletionObserved))
      } else {
        issue_effect_common_normalization(owner, selected)
      }
    }
  }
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
  match
    @publication.admit_run_evidence_value(
      "normalization_journal", wire, 1024, 32, 8,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Evidence(issue))
  }
}

///|
fn issue_common_completion_free_normalization(
  owner : PreparedClientEffectComputation,
  inventory : ClientEffectNormalizationInventory,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  guard client_effect_normalization_inventory_matches(inventory, owner) else {
    return Err(ForeignPreparation)
  }
  if owner.normalization is Some(original) {
    guard same_client_effect_normalization_profile(
      Some(original.inventory),
      Some(inventory),
    ) else {
      return Err(Inventory(ProfileNotInstalled))
    }
    return Ok(original)
  }
  let wire = "{\"entries\":[],\"rule_catalog_cid\":\"" +
    client_effect_normalization_inventory_profile(inventory).1 +
    "\",\"version\":\"actql-normalization-journal/0.1\"}"
  let journal = match
    @publication.seal_run_evidence_value(
      "normalization_journal", wire, 1024, 32, 8,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let original = { owner, inventory, journal, }
  owner.normalization = Some(original)
  Ok(original)
}

///|
fn client_effect_normalization_computation(
  selected : ClientEffectNormalizationInventory,
) -> @checked.LocalCommonNormalizationInventory? {
  match selected {
    RegisteredCommand(_, inventory) | CommonMappedCreate(_, inventory) =>
      Some(inventory)
    CommonUpdate(inventory) | ScalarUpsert(inventory) => {
      let computation = @checked.local_common_update_normalization_computation(
        inventory,
      )
      if @checked.local_common_normalization_uses_case_completion(computation) {
        Some(computation)
      } else {
        None
      }
    }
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
fn client_effect_normalization_journal_inventory(
  selected : ClientEffectNormalizationInventory,
) -> (@checked.LocalCommonNormalizationInventory, String)? {
  client_effect_normalization_computation(selected).map(computation => {
    (computation, client_effect_normalization_inventory_profile(selected).1)
  })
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
  guard client_effect_normalization_journal_inventory(selected)
    is Some((computation, catalog)) else {
    return Err(Inventory(ProfileNotInstalled))
  }
  let wire = match
    local_common_normalization_journal_body(
      computation,
      1024,
      rule_catalog_cid=Some(catalog),
    ) {
    Ok(value) => value
    Err(_) => return Err(Evidence(@publication.RunEvidenceEncoding))
  }
  let journal = match
    @publication.seal_run_evidence_value(
      "normalization_journal", wire, 1024, 32, 8,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let original = { owner, inventory: selected, journal, }
  owner.normalization = Some(original)
  Ok(original)
}
