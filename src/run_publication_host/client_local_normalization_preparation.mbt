///|
/// Immutable codec/work policy selected by the original compiler caller.
/// These bounds grant no Resource, currentness, Run or publication authority.
#derive(Eq, Debug)
pub(all) struct ClientLocalNormalizationLimits {
  max_work : Int32
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
/// One completed original audit, retained before journal construction. Only
/// the original checked program can supply its entries and requirement closure.
struct ClientLocalNormalizationPreparation {
  owner : PreparedClientProgram
  inventory : @checked.LocalCommonNormalizationInventory
  journal : ClientNormalizationJournalOriginal
  limits : ClientLocalNormalizationLimits
}

///|
/// The checked records and its catalogue are selected together once.
priv struct ClientNormalizationJournalOriginal {
  computation : @checked.LocalCommonNormalizationInventory?
  catalog : String
}

///|
pub(all) struct ClientLocalNormalizationConstruction {
  body : @encode.EncodingConstructionGeometry
  complete : @encode.EncodingConstructionGeometry
}

///|
pub fn prepared_client_local_normalization_original(
  owner : PreparedClientProgram,
) -> ClientLocalNormalization? {
  match owner.local_normalization {
    NormalizationReady(original) => Some(original)
    _ => None
  }
}

///|
/// Restore a saved journal against the SAME bounded original occurrence audit.
/// This reader never issues a replacement journal or normalizes the Program.
/// The caller funds the audit, saved evidence admission and comparison Writer
/// before entering; matching DATA does not grant execution or current authority.
pub fn admit_prepared_client_local_normalization(
  original : ClientLocalNormalizationPreparation,
  wire : String,
) -> Result[ClientLocalNormalization, ClientLocalNormalizationIssue] {
  let construction = match
    measure_client_local_normalization_construction(original) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  admit_measured_prepared_client_local_normalization(
    original, wire, construction,
  )
}

///|
/// The fixed funded reader supplies its SAME measured constructor dimensions.
/// These are allocation/refusal bounds, never journal evidence or admission.
/// All semantic correspondence still comes from the original audit below.
pub fn admit_measured_prepared_client_local_normalization(
  original : ClientLocalNormalizationPreparation,
  wire : String,
  construction : ClientLocalNormalizationConstruction,
) -> Result[ClientLocalNormalization, ClientLocalNormalizationIssue] {
  let owner = original.owner
  if !@checked.local_common_normalization_inventory_matches(
      original.inventory,
      @strategy.graph_program(owner.graph),
    ) {
    return Err(ForeignPreparation)
  }
  if owner.local_normalization is NormalizationRetired {
    return Err(ForeignPreparation)
  }
  if owner.local_normalization is NormalizationReady(cached) {
    return restore_prepared_client_local_normalization(
      owner,
      cached,
      wire,
      local_normalization_catalog_cid(cached.audit),
    ).map(_ => cached)
  }
  if !normalization_construction_fits(construction, original.limits) {
    return Err(Evidence(@publication.RunEvidenceInvalidLimits))
  }
  let evidence = match
    admit_measured_common_normalization_journal(
      original.journal,
      wire,
      construction,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let restored : ClientLocalNormalization = {
    preparation: owner,
    audit: Common(original.inventory, original.journal.catalog),
    evidence,
  }
  owner.local_normalization = NormalizationReady(restored)
  Ok(restored)
}

///|
/// The same Common audit, once, with a known charged failure prefix. The
/// caller must fund its original constructor before entering this function.
pub fn observe_prepare_client_local_normalization(
  owner : PreparedClientProgram,
  limits : ClientLocalNormalizationLimits,
) -> (
  Result[ClientLocalNormalizationPreparation, ClientLocalNormalizationIssue],
  Int32,
) {
  if owner.local_normalization is NormalizationRetired {
    return (Err(ForeignPreparation), 0)
  }
  if limits.max_work < 0 ||
    limits.max_wire_bytes < 1 ||
    limits.max_nodes < 2 ||
    limits.max_depth < 1 {
    return (Err(CommonInventory(InvalidLimits)), 0)
  }
  let (result, work) = @checked.observe_local_program_common_normalization_inventory(
    @strategy.graph_program(owner.graph),
    limits.max_work,
  )
  (
    result
    .map(inventory => {
      let catalog = common_normalization_catalog_cid(inventory)
      {
        owner,
        inventory,
        journal: { computation: Some(inventory), catalog, },
        limits,
      }
    })
    .map_err(issue => CommonInventory(issue)),
    work,
  )
}

///|
pub fn client_local_normalization_preparation_work(
  original : ClientLocalNormalizationPreparation,
) -> Int32 {
  @checked.local_common_normalization_inventory_work(original.inventory)
}

///|
/// Size the unchanged journal emitter from its SAME original retained strings.
/// The fixed registered CID's spelling sizes the appended field only; it is
/// never issued, retained as an identity, or supplied to the real sealer.
pub fn measure_client_local_normalization_construction(
  original : ClientLocalNormalizationPreparation,
) -> Result[ClientLocalNormalizationConstruction, ClientLocalNormalizationIssue] {
  if !@checked.local_common_normalization_inventory_matches(
      original.inventory,
      @strategy.graph_program(original.owner.graph),
    ) {
    return Err(ForeignPreparation)
  }
  let limits = original.limits
  measure_common_normalization_construction(original.journal, {
    bytes: limits.max_wire_bytes,
    nodes: limits.max_nodes,
    depth: limits.max_depth,
  })
}

///|
fn normalization_construction_fits(
  construction : ClientLocalNormalizationConstruction,
  limits : ClientLocalNormalizationLimits,
) -> Bool {
  let { body, complete, } = construction
  body.bytes > 0 &&
  body.bytes <= complete.bytes &&
  body.nodes > 0 &&
  body.nodes <= complete.nodes &&
  body.depth > 0 &&
  body.depth <= complete.depth &&
  complete.bytes <= limits.max_wire_bytes &&
  complete.nodes <= limits.max_nodes &&
  complete.depth <= limits.max_depth
}

///|
fn measure_common_normalization_construction(
  original : ClientNormalizationJournalOriginal,
  limits : @checked.CompileArtifactLimits,
) -> Result[ClientLocalNormalizationConstruction, ClientLocalNormalizationIssue] {
  try {
    let body = @encode.construction_measuring_writer(
      limits.bytes,
      limits.nodes,
      limits.depth,
    )
    emit_local_common_normalization_journal(original, body)
    let body = @encode.finish_construction_measurement(body)
    let complete = @encode.construction_measuring_writer(
      limits.bytes,
      limits.nodes,
      limits.depth,
    )
    emit_local_common_normalization_journal(
      original,
      complete,
      identity=Some("sha256:" + "a".repeat(64)),
    )
    let complete = @encode.finish_construction_measurement(complete)
    Ok({ body, complete, })
  } catch {
    _ => Err(Evidence(@publication.RunEvidenceEncoding))
  }
}

///|
fn seal_measured_common_normalization_journal(
  original : ClientNormalizationJournalOriginal,
  construction : ClientLocalNormalizationConstruction,
) -> Result[@publication.RunEvidenceValue, ClientLocalNormalizationIssue] {
  let { body, complete, } = construction
  let wire = try {
    let writer = @encode.writer(body.bytes, body.nodes, body.depth)
    emit_local_common_normalization_journal(original, writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(Evidence(@publication.RunEvidenceEncoding))
  }
  @publication.seal_run_evidence_value(
    "normalization_journal",
    wire,
    complete.bytes,
    complete.nodes,
    complete.depth,
  ).map_err(issue => ClientLocalNormalizationIssue::Evidence(issue))
}

///|
fn admit_measured_common_normalization_journal(
  original : ClientNormalizationJournalOriginal,
  wire : String,
  construction : ClientLocalNormalizationConstruction,
) -> Result[@publication.RunEvidenceValue, ClientLocalNormalizationIssue] {
  let shape = construction.complete
  guard @scalar.utf8_length_within(wire, shape.bytes) is Some(bytes) &&
    bytes == shape.bytes else {
    return Err(SubstitutedJournal)
  }
  let evidence = match
    @publication.admit_run_evidence_value(
      "normalization_journal",
      wire,
      shape.bytes,
      shape.nodes,
      shape.depth,
    ) {
    Err(issue) => return Err(Evidence(issue))
    Ok(value) => value
  }
  // Only compare the original audited fields and the admitted identity. The
  // comparison allocates no second journal and never substitutes a new CID.
  let matches = try {
    let writer = @encode.comparing_writer(
      wire,
      shape.bytes,
      shape.nodes,
      shape.depth,
    )
    emit_local_common_normalization_journal(
      original,
      writer,
      identity=Some(@publication.run_evidence_value_identity(evidence)),
    )
    let (matches, _, _, _) = @encode.finish_comparison_usage(writer)
    matches
  } catch {
    _ => false
  }
  if matches {
    Ok(evidence)
  } else {
    Err(SubstitutedJournal)
  }
}

///|
/// Finish the SAME original audit using the existing body/preimage/sealer.
/// No fresh checker, normalization admission, rewritten tag or alternate CID
/// algorithm occurs. A cached original is returned only with its exact owner.
pub fn finish_prepared_client_local_normalization(
  original : ClientLocalNormalizationPreparation,
) -> Result[ClientLocalNormalization, ClientLocalNormalizationIssue] {
  if original.owner.local_normalization is NormalizationReady(cached) {
    return prepared_client_local_normalization_evidence(original.owner, cached).map(_ =>
        cached,
    )
  }
  measure_client_local_normalization_construction(original).bind(geometry => {
    finish_measured_prepared_client_local_normalization(original, geometry)
  })
}

///|
/// Use the exact construction already reserved by the original Request.
pub fn finish_measured_prepared_client_local_normalization(
  original : ClientLocalNormalizationPreparation,
  construction : ClientLocalNormalizationConstruction,
) -> Result[ClientLocalNormalization, ClientLocalNormalizationIssue] {
  let owner = original.owner
  if owner.local_normalization is NormalizationRetired {
    return Err(ForeignPreparation)
  }
  if owner.local_normalization is NormalizationReady(issued) {
    return match prepared_client_local_normalization_evidence(owner, issued) {
      Err(issue) => Err(issue)
      Ok(_) => Ok(issued)
    }
  }
  if !@checked.local_common_normalization_inventory_matches(
      original.inventory,
      @strategy.graph_program(owner.graph),
    ) {
    return Err(ForeignPreparation)
  }
  let limits = original.limits
  if !normalization_construction_fits(construction, limits) {
    return Err(Evidence(@publication.RunEvidenceInvalidLimits))
  }
  let evidence = match
    seal_measured_common_normalization_journal(original.journal, construction) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let issued : ClientLocalNormalization = {
    preparation: owner,
    audit: Common(original.inventory, original.journal.catalog),
    evidence,
  }
  owner.local_normalization = NormalizationReady(issued)
  Ok(issued)
}

///|
/// Original retained audit quantities, not a capacity grant or physical ACK.
pub fn client_local_normalization_retained_extent(
  original : ClientLocalNormalizationPreparation,
) -> (@shape.CollectionConstructionExtent, Int64, Int64)? {
  @checked.local_common_normalization_retained_extent(original.inventory)
}

///|
/// Cached original Source inventory length; no resolution, allocation or
/// permission is performed while selecting its construction allowance.
pub fn prepared_client_normalization_source_count(
  owner : PreparedClientProgram,
) -> Int64 {
  @checked.source_execution_count(@strategy.graph_program(owner.graph)).to_int64()
}

///|
/// Already retained compiler/source dimensions for the original audit's caller.
/// No checking, lowering, rule selection, wire projection or capacity is here.
pub fn prepared_client_normalization_audit_data(
  owner : PreparedClientProgram,
) -> (@lower.SequencePreparationDemand, Int64, Int32) {
  let source = @decode.admission_preparation_data(
    @syntax.program_body(owner.source),
  )
  let original_nodes = @syntax.program_usage(owner.source).tree.nodes
  let structure = @syntax.program_preparation_data(owner.source)
  let nodes = if !structure.may_contain_expression_syntax &&
    structure.external_inputs == 0 &&
    structure.effect_members == 0 &&
    prepared_client_normalization_source_count(owner) == 0L {
    // The original syntax constructor already classified every step as Values.
    // The Common audit borrows their checked cells and retains no relation,
    // Source or expression entry. Its control/empty-slot frames are bounded by
    // these original structural occurrences, not by the number of literal rows.
    // Keep full source/text/Values retention at their existing Request owners;
    // this bound neither skips the real audit nor issues an empty journal.
    let controls = structure.operations.to_int64() +
      structure.results.to_int64() +
      1L
    Int64::min(controls, original_nodes.to_int64()).to_int()
  } else {
    original_nodes
  }
  (owner.sequence_preparation_demand, source.total_utf16, nodes)
}
