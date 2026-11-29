///|
/// The checked Native keyed Plan and its already audited original STORE
/// inventory. The caller owns its work receipt and funds the retained DATA.
struct ClientKeyedFileStoreNormalizationAudit {
  plan : ClientEffectKeyedPlanGraph
  inventory : @checked.LocalPublishedFileStoreNormalizationInventory
}

///|
/// Geometry for the already audited journal, before its writer is entered.
pub struct ClientKeyedFileStoreNormalizationMeasurement {
  priv audit : ClientKeyedFileStoreNormalizationAudit
  geometry : ClientLocalNormalizationConstruction
}

///|
/// The first checked member selects the installed File STORE family. The
/// subsequent audit accepts only a complete ordered set of original pairs.
pub fn client_keyed_file_store_normalization_required(
  plan : ClientEffectKeyedPlanGraph,
) -> Bool {
  plan.component is NativeKeyedPlan(_) &&
  checked_effect_has_first_published_file_store(plan.owner.candidate)
}

///|
fn checked_effect_has_first_published_file_store(
  candidate : @checked.EffectProgramStaticCandidate,
) -> Bool {
  let headers = @checked.effect_program_static_headers(candidate)
  guard @syntax.effect_header_at(headers, 0) is Some(header) &&
    @syntax.effect_header_published_store_target(header) is Some(_) else {
    return false
  }
  let effects = @checked.effect_program_static_effects(candidate)
  let commands = @stage_results.effect_static_candidate_command_targets(effects)
  guard @stage_results.effect_command_target_at(commands, 0) is Some(command) else {
    return false
  }
  @environment.command_target_resource_kind(
    @stage_results.effect_command_target_contract(command),
  ) ==
  "file_collection"
}

///|
/// Audit the already selected Native Source Plan. Do not rediscover the
/// acquisition or recheck the Program. On failure report its known prefix.
pub fn observe_client_keyed_file_store_normalization(
  plan : ClientEffectKeyedPlanGraph,
  max_work : Int,
) -> (
  Result[ClientKeyedFileStoreNormalizationAudit, ClientEffectNormalizationIssue],
  Int,
) {
  guard plan.component is NativeKeyedPlan(_) && plan.owner.normalization is None else {
    return (Err(Inventory(ProfileNotInstalled)), 0)
  }
  let work = Ref(0)
  let result = @checked.effect_program_local_published_file_store_normalization_inventory(
    plan.owner.candidate,
    max_work~,
    work_out=Some(work),
  )
  let result = result
    .map(inventory => { plan, inventory, })
    .map_err(issue => ClientEffectNormalizationIssue::Inventory(issue))
  (result, work.val)
}

///|
/// Retained audit data from the original Common inventory. The surrounding
/// keyed audit holder remains the Request's own fixed control.
pub fn client_keyed_file_store_normalization_retained_extent(
  audit : ClientKeyedFileStoreNormalizationAudit,
) -> (@shape.CollectionConstructionExtent, Int64, Int64)? {
  @checked.local_common_normalization_retained_extent(
    @checked.local_published_file_store_normalization_computation(
      audit.inventory,
    ),
  )
}

///|
/// Measure both exact writer forms under the unchanged File journal limits.
pub fn measure_client_keyed_file_store_normalization(
  plan : ClientEffectKeyedPlanGraph,
  audit : ClientKeyedFileStoreNormalizationAudit,
) -> Result[
  ClientKeyedFileStoreNormalizationMeasurement,
  ClientEffectNormalizationIssue,
] {
  guard physical_equal(plan, audit.plan) &&
    plan.owner.normalization is None &&
    @checked.local_published_file_store_normalization_inventory_matches(
      audit.inventory,
      plan.owner.candidate,
    ) else {
    return Err(ForeignPreparation)
  }
  measure_local_common_normalization_journal(
    @checked.local_published_file_store_normalization_computation(
      audit.inventory,
    ),
    1024,
    32,
    8,
    rule_catalog_cid=Some(
      client_effect_keyed_file_store_normalization_catalog_cid(),
    ),
  )
  .map(geometry => { audit, geometry, })
  .map_err(_ => Evidence(@publication.RunEvidenceEncoding))
}

///|
/// Publish the same bounded journal after the original Request admits its
/// retained and temporary extents. This does not grant Source/Effect use.
pub fn finish_client_keyed_file_store_normalization(
  plan : ClientEffectKeyedPlanGraph,
  measured : ClientKeyedFileStoreNormalizationMeasurement,
) -> Result[ClientEffectNormalization, ClientEffectNormalizationIssue] {
  let audit = measured.audit
  guard physical_equal(plan, audit.plan) &&
    plan.owner.normalization is None &&
    @checked.local_published_file_store_normalization_inventory_matches(
      audit.inventory,
      plan.owner.candidate,
    ) else {
    return Err(ForeignPreparation)
  }
  issue_effect_source_normalization(
    plan.owner,
    KeyedFileStore(audit.inventory),
    construction=Some(measured.geometry),
  )
}
