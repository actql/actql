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
  LocalUpdate(@checked.LocalUpdateCompletionFreeInventory)
  CommonUpdate(@checked.LocalCommonUpdateCompletionFreeInventory)
  SourceCompletedUpdate(@checked.LocalCommonUpdateSourceNormalizationInventory)
  FileMutation(@checked.LocalCommonFileMutationNormalizationInventory)
  KeyedFileStore(@checked.LocalPublishedFileStoreNormalizationInventory)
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
fn client_effect_keyed_file_store_normalization_catalog_cid() -> String {
  "sha256:399bd6064e5b31308ed91e0a33e627cfae9b299937644a2848cdae5788406e96"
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
  match inventory {
    MappedCreate(_) =>
      (
        "actql-resident-effect-completion-free/0.1",
        client_effect_completion_free_catalog_cid(),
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
    SourceCompletedUpdate(_) =>
      (
        "actql-local-common-update-source-normalization/0.1",
        client_effect_source_update_normalization_catalog_cid(),
      )
    FileMutation(value) => client_effect_file_mutation_profile(value)
    KeyedFileStore(_) =>
      (
        "actql-local-keyed-file-store-normalization/0.1",
        client_effect_keyed_file_store_normalization_catalog_cid(),
      )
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
    CommonUpdate(_) =>
      Some(
        "sha256:8b5172ca35db5cd4f35b8e6bbde52243d92b9e9027c2fc4568b8d66a5334ffb1",
      )
    SourceCompletedUpdate(_) | FileMutation(_) | KeyedFileStore(_) => None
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
    | (Some(LocalUpdate(_)), Some(LocalUpdate(_)))
    | (Some(CommonUpdate(_)), Some(CommonUpdate(_)))
    | (Some(SourceCompletedUpdate(_)), Some(SourceCompletedUpdate(_)))
    | (Some(KeyedFileStore(_)), Some(KeyedFileStore(_))) => true
    (Some(FileMutation(left)), Some(FileMutation(right))) =>
      @checked.local_common_file_mutation_normalization_ordered(left) ==
      @checked.local_common_file_mutation_normalization_ordered(right)
    _ => false
  }
}

///|
fn checked_client_effect_normalization_inventory(
  owner : PreparedClientEffectComputation,
  allow_file_mutation? : Bool = false,
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
  if owner.normalization is Some(original) &&
    physical_equal(original.owner, owner) &&
    client_effect_normalization_inventory_matches(original.inventory, owner) {
    if (
        original.inventory is FileMutation(_) ||
        original.inventory is KeyedFileStore(_)
      ) &&
      !allow_file_mutation {
      return Err(Inventory(ProfileNotInstalled))
    }
    return Ok(original.inventory)
  }
  let headers = @checked.effect_program_static_headers(owner.candidate)
  guard @syntax.effect_header_at(headers, 0) is Some(header) else {
    return Err(Inventory(ProfileNotInstalled))
  }
  if allow_file_mutation &&
    @syntax.effect_header_published_store_target(header) is Some(_) {
    return checked_client_effect_keyed_file_store_inventory(owner)
  }
  if allow_file_mutation {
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
    if deleting || ordered {
      return @checked.effect_program_common_file_mutation_normalization_inventory(
          owner.candidate,
          ordered~,
        )
        .map(fn(value) { FileMutation(value) })
        .map_err(fn(issue) { Inventory(issue) })
    }
  }
  match @syntax.effect_header_kind(header) {
    "create" if @syntax.effect_header_count(headers) == 1 =>
      @checked.effect_program_completion_free_inventory(owner.candidate)
      .map(fn(value) { MappedCreate(value) })
      .map_err(fn(issue) { Inventory(issue) })
    "update" =>
      match
        @checked.effect_program_local_update_completion_free_inventory(
          owner.candidate,
        ) {
        Ok(value) => Ok(LocalUpdate(value))
        Err(issue) =>
          checked_client_effect_common_update_inventory(owner, issue)
      }
    _ => Err(Inventory(ProfileNotInstalled))
  }
}

///|
fn checked_client_effect_common_update_inventory(
  owner : PreparedClientEffectComputation,
  narrow_issue : @checked.CompletionFreeInventoryIssue,
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
  match
    @checked.effect_program_common_update_normalization_inventory(
      owner.candidate,
    ) {
    Ok(CompletionFree(value)) =>
      if narrow_issue is CompletionObserved {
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
fn client_effect_normalization_inventory_matches(
  inventory : ClientEffectNormalizationInventory,
  owner : PreparedClientEffectComputation,
) -> Bool {
  match inventory {
    MappedCreate(inventory) =>
      @checked.completion_free_inventory_matches(inventory, owner.candidate)
    LocalUpdate(inventory) =>
      @checked.local_update_completion_free_inventory_matches(
        inventory,
        owner.candidate,
      )
    CommonUpdate(inventory) =>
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
    KeyedFileStore(inventory) =>
      @checked.local_published_file_store_normalization_inventory_matches(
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
      LocalUpdate(_)
      | CommonUpdate(_)
      | SourceCompletedUpdate(_)
      | FileMutation(_)
      | KeyedFileStore(_) => Err(Inventory(ProfileNotInstalled))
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
      | CommonUpdate(_)
      | SourceCompletedUpdate(_)
      | FileMutation(_)
      | KeyedFileStore(_) => Err(Inventory(ProfileNotInstalled))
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
  allow_source_completion? : Bool = false,
  allow_file_mutation? : Bool = false,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  let selected = match
    checked_client_effect_normalization_inventory(owner, allow_file_mutation~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = match selected {
    MappedCreate(_) => issue_prepared_client_effect_normalization(owner)
    LocalUpdate(_) =>
      issue_prepared_client_effect_local_update_normalization(owner)
    CommonUpdate(_) => issue_common_update_normalization(owner, selected)
    SourceCompletedUpdate(_) if allow_source_completion =>
      issue_effect_source_normalization(owner, selected)
    SourceCompletedUpdate(_) => Err(Inventory(CompletionObserved))
    FileMutation(inventory) => {
      let computation = @checked.local_common_file_mutation_normalization_computation(
        inventory,
      )
      if !allow_source_completion &&
        @checked.local_common_normalization_entry_count(computation) != 0 {
        Err(Inventory(CompletionObserved))
      } else {
        issue_effect_source_normalization(owner, selected)
      }
    }
    KeyedFileStore(_) => Err(Inventory(ProfileNotInstalled))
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
fn issue_common_update_normalization(
  owner : PreparedClientEffectComputation,
  inventory : ClientEffectNormalizationInventory,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  guard inventory is CommonUpdate(_) &&
    client_effect_normalization_inventory_matches(inventory, owner) else {
    return Err(ForeignPreparation)
  }
  if owner.normalization is Some(original) {
    guard original.inventory is CommonUpdate(_) else {
      return Err(Inventory(ProfileNotInstalled))
    }
    return Ok(original)
  }
  let wire = "{\"entries\":[],\"rule_catalog_cid\":\"" +
    client_effect_common_update_completion_free_catalog_cid() +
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
fn client_effect_normalization_source_inventory(
  selected : ClientEffectNormalizationInventory,
) -> (@checked.LocalCommonNormalizationInventory, String)? {
  match selected {
    SourceCompletedUpdate(inventory) =>
      Some(
        (
          @checked.local_common_update_source_normalization_computation(
            inventory,
          ),
          client_effect_source_update_normalization_catalog_cid(),
        ),
      )
    FileMutation(inventory) =>
      Some(
        (
          @checked.local_common_file_mutation_normalization_computation(
            inventory,
          ),
          client_effect_file_mutation_profile(inventory).1,
        ),
      )
    KeyedFileStore(inventory) =>
      Some(
        (
          @checked.local_published_file_store_normalization_computation(
            inventory,
          ),
          client_effect_keyed_file_store_normalization_catalog_cid(),
        ),
      )
    _ => None
  }
}

///|
fn issue_effect_source_normalization(
  owner : PreparedClientEffectComputation,
  selected : ClientEffectNormalizationInventory,
  construction? : ClientLocalNormalizationConstruction? = None,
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
  guard client_effect_normalization_source_inventory(selected)
    is Some((computation, catalog)) else {
    return Err(Inventory(ProfileNotInstalled))
  }
  let (body_bytes, body_nodes, body_depth, seal_bytes, seal_nodes, seal_depth) = match
    construction {
    None => (1024, 32, 8, 1024, 32, 8)
    Some(original) =>
      (
        Int::min(1024, original.body.bytes),
        Int::min(32, original.body.nodes),
        Int::min(8, original.body.depth),
        Int::min(1024, original.complete.bytes),
        Int::min(32, original.complete.nodes),
        Int::min(8, original.complete.depth),
      )
  }
  let wire = match
    local_common_normalization_journal_body(
      computation,
      body_bytes,
      max_nodes=body_nodes,
      max_depth=body_depth,
      rule_catalog_cid=Some(catalog),
    ) {
    Ok(value) => value
    Err(_) => return Err(Evidence(@publication.RunEvidenceEncoding))
  }
  let journal = match
    @publication.seal_run_evidence_value(
      "normalization_journal", wire, seal_bytes, seal_nodes, seal_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let original = { owner, inventory: selected, journal, }
  owner.normalization = Some(original)
  Ok(original)
}

///|
// Check the original nominal keyed Source before selecting this inventory.
// A Source-free or generic Command cannot supply a File STORE journal.
fn checked_client_effect_keyed_file_store_inventory(
  owner : PreparedClientEffectComputation,
) -> Result[ClientEffectNormalizationInventory, ClientEffectNormalizationIssue] {
  guard prepared_client_effect_infer_occurrences(owner) is Some([]) &&
    client_composed_keyed_source_coordinates(client_effect_program_view(owner))
    is Ok(Some(_)) else {
    return Err(Inventory(ProfileNotInstalled))
  }
  @checked.effect_program_local_published_file_store_normalization_inventory(
    owner.candidate,
  )
  .map(fn(original) { KeyedFileStore(original) })
  .map_err(issue => Inventory(issue))
}
