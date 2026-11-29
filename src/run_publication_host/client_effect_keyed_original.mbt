///|
priv enum ClientEffectKeyedStart {
  KeyedReady
  KeyedEncoding
  KeyedStarted
}

///|
/// Exact Source-only Effect/Request/compiler binding on its original Resource
/// inventory. This is retained DATA; it grants neither Source access nor IO.
struct ClientEffectKeyedOriginal {
  prepared : PreparedClientEffectComputation
  compilation : ClientEffectCompilation
  compiled : ClientCompiledRun
  definition : @publication.PublicationContract
  request : ClientRequestIdentity
  plan : ClientEffectKeyedPlanGraph
  keyed : ClientKeyedAcquisition
  ledger : @resources.Ledger
  identity : @resources.OriginalLedgerIdentity
  mut start : ClientEffectKeyedStart
  mut generic : ClientEffectKeyedGenericState?
}

///|
pub fn client_effect_keyed_original_construction_inventory() -> @execution.PreparationRepresentationUnits {
  // Retained binding H1/R10/W1 (consumed start and generic state), owner Some H1/R1/W1
  // and transient Result H1/R1/W1.
  {
    record_headers: 3L,
    reference_slots: 12L,
    scalar_words: 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
pub fn bind_client_effect_keyed_original(
  prepared : PreparedClientEffectComputation,
  compilation : ClientEffectCompilation,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  plan : ClientEffectKeyedPlanGraph,
  keyed : ClientKeyedAcquisition,
  ledger : @resources.Ledger,
  identity : @resources.OriginalLedgerIdentity,
) -> Result[ClientEffectKeyedOriginal, ClientKeyedRequestIssue] {
  guard client_compiled_run_matches_effect(compiled, prepared, compilation) &&
    client_effect_keyed_plan_graph_matches(plan, prepared, keyed) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    @resources.original_ledger_preparation_available(identity) else {
    return Err(ForeignLeft)
  }
  // Claim the existing Run association exactly once, including the nominal
  // same-Ledger check. No second inventory or capacity is created.
  match @resources.claim_original_ledger_run_binding(identity, ledger) {
    Err(_) => return Err(ForeignLeft)
    Ok(_) => ()
  }
  Ok({
    prepared,
    compilation,
    compiled,
    definition,
    request,
    plan,
    keyed,
    ledger,
    identity,
    start: KeyedReady,
    generic: None,
  })
}

///|
fn client_effect_keyed_original_available(
  value : ClientEffectKeyedOriginal,
) -> Bool {
  client_compiled_run_matches_effect(
    value.compiled,
    value.prepared,
    value.compilation,
  ) &&
  client_effect_keyed_plan_graph_matches(
    value.plan,
    value.prepared,
    value.keyed,
  ) &&
  @resources.original_ledger_inventory_available(value.identity)
}

///|
/// Caller-retained wire issued from the checked keyed Run. The wire alone
/// cannot establish this binding or supply Source access or current authority.
struct ClientEffectIssuedKeyedMaterials {
  original : ClientEffectKeyedOriginal
  allowed : ClientEffectAllowedRun
  intent_cid : String
  submission_reference : String
  journal_wire : String
  materials : ClientEffectRunMaterials?
}

///|
fn client_effect_keyed_original_ready(
  original : ClientEffectKeyedOriginal,
) -> Bool {
  match original.start {
    KeyedReady => true
    KeyedEncoding | KeyedStarted => false
  }
}

///|
pub fn client_effect_issued_keyed_materials_match(
  issued : ClientEffectIssuedKeyedMaterials,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  intent_cid~ : String,
  submission_reference~ : String,
) -> Bool {
  let original = issued.original
  client_effect_keyed_original_ready(original) &&
  physical_equal(issued.allowed, allowed) &&
  physical_equal(original.definition, definition) &&
  physical_equal(original.request, request) &&
  issued.intent_cid == intent_cid &&
  issued.submission_reference == submission_reference &&
  client_effect_keyed_original_available(original)
}

///|
pub fn client_effect_issued_keyed_materials_journal_wire(
  issued : ClientEffectIssuedKeyedMaterials,
) -> String {
  issued.journal_wire
}

///|
/// Borrow the live normalized material already bound by this keyed packet.
/// The original Plan and Ledger must remain available through the borrow.
pub fn client_effect_issued_keyed_live_materials(
  issued : ClientEffectIssuedKeyedMaterials,
) -> Result[ClientEffectRunMaterials, ClientEffectRunMaterialsIssue] {
  if !client_effect_keyed_original_available(issued.original) {
    return Err(RunMismatch)
  }
  guard issued.materials is Some(materials) else {
    return Err(Normalization(MissingOriginalJournal))
  }
  restore_client_effect_run_normalization(materials)
  .map(_ => materials)
  .map_err(issue => Normalization(issue))
}

///|
/// Called by the managed owner after its original Ledger confirms retirement
/// of children. A refused earlier close already fences new material reads.
/// Clear only the exact cached custody still owned by this packet.
pub fn clear_client_effect_issued_keyed_custody_after_cleanup(
  issued : ClientEffectIssuedKeyedMaterials,
) -> Unit {
  guard issued.materials is Some(materials) &&
    physical_equal(materials.prepared, issued.original.prepared) &&
    materials.normalization is Some(custody) &&
    materials.prepared.normalization_custody is Some(original) &&
    physical_equal(original, custody) else {
    return
  }
  clear_prepared_client_effect_custody_after_cleanup(materials.prepared)
}

///|
/// Issue the original Source-only Effect materials before starting its
/// acquisition. The caller funds the existing codec on the same Request.
/// The original checked compilation, Request and Definition stay together.
pub fn issue_client_effect_keyed_original_run_materials(
  original : ClientEffectKeyedOriginal,
  allowed : ClientEffectAllowedRun,
  intent_cid~ : String,
  submission_reference~ : String,
  before_body : (String, Int, Int, Int) -> Bool,
) -> Result[ClientEffectIssuedKeyedMaterials, ClientEffectRunMaterialsIssue] {
  guard client_effect_keyed_original_available(original) &&
    client_effect_keyed_original_ready(original) &&
    physical_equal(allowed.compilation, original.compilation) &&
    client_request_input_cid(original.request) == intent_cid &&
    !submission_reference.is_empty() else {
    return Err(RunMismatch)
  }
  let normalization = match allowed.compilation.normalization_profile {
    None => None
    Some(inventory) => {
      guard inventory is KeyedFileStore(_) &&
        original.prepared.normalization is Some(proof) &&
        physical_equal(proof.owner, original.prepared) &&
        physical_equal(inventory, proof.inventory) else {
        return Err(Normalization(ForeignPreparation))
      }
      Some(proof)
    }
  }
  original.start = KeyedEncoding
  defer {
    original.start = KeyedReady
  }
  let fund = (name, bytes, nodes, depth) => {
    original.start is KeyedEncoding &&
    client_effect_keyed_original_available(original) &&
    before_body(name, bytes, nodes, depth) &&
    original.start is KeyedEncoding &&
    client_effect_keyed_original_available(original)
  }
  let request = Some(original.request)
  let wire = match
    issue_prepared_client_effect_run_materials(
      allowed,
      original.definition,
      request~,
      normalization~,
      before_body=Some(fund),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The emitted UTF-8 is the Journal preimage. The raw text hash borrows it;
  // the digest callback funds the returned CID and closed packet controls.
  // The normalized variant also funds its retained material association.
  let digest_purpose = if normalization is Some(_) {
    "run_materials_normalized_digest"
  } else {
    "run_materials_digest"
  }
  if !client_effect_keyed_original_available(original) {
    return Err(RunMismatch)
  }
  let funded = fund(digest_purpose, 71, 1, 1)
  if !client_effect_keyed_original_available(original) {
    return Err(RunMismatch)
  }
  if !funded {
    return Err(Input(MaterialsConstructionRefused(digest_purpose)))
  }
  guard @sha.text_hex(wire) is Ok(digest) else {
    return Err(Input(MaterialsMalformed))
  }
  let materials_cid = "sha256:" + digest
  let journal_wire = match
    client_effect_material_journal_packet_wire(
      {
        intent_cid,
        materials_cid,
        materials_wire: wire,
        request_scope_cid: client_request_scope_cid(original.request),
        run_definition_cid: @publication.publication_contract_identity(
          original.definition,
        ),
        submission_reference,
      },
      before_construction=Some((bytes, nodes, depth) => {
        fund("run_materials_journal", bytes, nodes, depth)
      }),
    ) {
    Ok(value) => value
    Err(CapacityExceeded) =>
      return Err(Input(MaterialsConstructionRefused("run_materials_journal")))
    Err(Encoding) => return Err(Input(MaterialsMalformed))
  }
  if !client_effect_keyed_original_available(original) {
    return Err(RunMismatch)
  }
  let materials = match normalization {
    None => None
    Some(proof) => {
      let issued = client_effect_issued_normalization_from_owned_wire(
        allowed,
        original.definition,
        proof,
        request,
        wire,
        Some(materials_cid),
      )
      match
        bind_prepared_client_effect_original_materials(
          allowed,
          original.definition,
          issued,
          request~,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
  }
  Ok({
    original,
    allowed,
    intent_cid,
    submission_reference,
    journal_wire,
    materials,
  })
}

///|
pub fn start_client_effect_keyed_capture_lookup_input(
  original : ClientEffectKeyedOriginal,
  rows : Array[@row_host.RowCapturedInput],
  max_entries : Int,
  max_name_bytes : Int,
  max_bytes : Int,
  max_work : Int,
  source_sequence? : @execution.GeneratedSequence? = None,
  max_nodes? : Int = max_work,
) -> Result[ClientKeyedLookupInput, ClientKeyedRequestIssue] {
  guard client_effect_keyed_original_available(original) &&
    client_effect_keyed_original_ready(original) else {
    return Err(ForeignLeft)
  }
  // Consume this original before the first callback. Refusal retains the fact;
  // recursive or second start cannot create another lookup/attempt history.
  original.start = KeyedStarted
  guard rows is [row] &&
    @row_host.row_captured_input_source(row) is Some(source) &&
    @row_host.borrow_row_captured_input_originals(
      rows,
      original.ledger,
      max_entries,
    )
    is Some(captures) else {
    return Err(ForeignLeft)
  }
  let left = match
    prepare_client_keyed_capture_left_read(
      original.keyed,
      source,
      max_entries,
      max_name_bytes,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard @execution.producer_read_original_output(left.read) is Some(output) &&
    @query.captured_source_matches_segment_input(source, left.read) &&
    client_effect_keyed_original_available(original) else {
    return Err(ForeignLeft)
  }
  let join = @acquisition.keyed_join_step(original.keyed.binding.join)
  let sequence = match source_sequence {
    Some(sequence) => {
      guard physical_equal(
        @execution.generated_sequence_owner(sequence),
        original.keyed.owner,
      ) else {
        return Err(ForeignLeft)
      }
      sequence
    }
    None => {
      guard @row_host.row_captured_input_requirement_at(captures, 0)
        is Some(requirement) else {
        return Err(ForeignLeft)
      }
      @query.query_generated_sequence(
        @planning.query_material_owner(
          @planning.query_requirement_material(requirement),
        ),
      )
    }
  }
  let composed : ClientComposedKeyedOriginal = {
    origin: SourceEffectOrigin(original),
    compiled: original.compiled,
    definition: original.definition,
    keyed: original.keyed,
    sources: [source],
    captures,
    // This sequence is compiler DATA only, never a completed prefix. The
    // actual captured operation's read/output above supplies its completion.
    sequence,
    inputs: [(join, 0, left.read)],
    completed: None,
    direct_output: Some(output),
    prefix: None,
    prefix_work: 0L,
    producers: NoProducers,
    host: None,
    host_sources: [],
  }
  let bound : ClientKeyedLeftRead = { ..left, composed: Some(composed), }
  start_client_keyed_lookup_input_owned(
    bound,
    original.ledger,
    max_bytes,
    max_work,
    None,
    max_nodes~,
  )
}

///|
/// Nominal correspondence of the Source-only preparation retained on its SAME
/// installed Plan. This does not admit IO or replace a current observation.
pub fn client_effect_keyed_original_matches(
  value : ClientEffectKeyedOriginal,
  prepared : PreparedClientEffectComputation,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
  plan : ClientEffectKeyedPlanGraph,
  keyed : ClientKeyedAcquisition,
  ledger : @resources.Ledger,
) -> Bool {
  physical_equal(value.prepared, prepared) &&
  client_request_identity_relation(value.request, request) is SameRequest &&
  physical_equal(value.plan, plan) &&
  client_effect_keyed_original_matches_run(
    value, compiled, definition, keyed, ledger,
  )
}

///|
/// Compare the exact issued Run and keyed acquisition from the same live
/// Source-only inventory. Source authorization and transport currentness
/// remain with the existing read owner.
pub fn client_effect_keyed_original_matches_run(
  value : ClientEffectKeyedOriginal,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed : ClientKeyedAcquisition,
  ledger : @resources.Ledger,
) -> Bool {
  physical_equal(value.compiled, compiled) &&
  physical_equal(value.definition, definition) &&
  physical_equal(value.keyed, keyed) &&
  physical_equal(value.ledger, ledger) &&
  client_effect_keyed_original_available(value)
}

///|
/// Callback-free live original inventory. External current/permission checks
/// remain with the actual installed Source and Journal operation.
pub fn client_effect_keyed_original_current(
  value : ClientEffectKeyedOriginal,
) -> Bool {
  client_effect_keyed_original_available(value)
}

///|
pub fn client_effect_keyed_lookup_matches_parent(
  lookup : ClientKeyedLookupInput,
  parent : ClientEffectKeyedOriginal,
  ledger : @resources.Ledger,
) -> Bool {
  lookup.left.composed is Some(original) &&
  original.origin is SourceEffectOrigin(bound) &&
  physical_equal(bound, parent) &&
  physical_equal(lookup.ledger, ledger) &&
  physical_equal(parent.ledger, ledger) &&
  physical_equal(original.keyed, lookup.left.acquisition) &&
  lookup.left.source is Some(source) &&
  original.sources is [same] &&
  physical_equal(source, same) &&
  !lookup.closed &&
  client_composed_keyed_original_current(original)
}

///|
pub fn client_effect_keyed_request_matches_parent(
  request : ClientKeyedRequest,
  parent : ClientEffectKeyedOriginal,
  ledger : @resources.Ledger,
) -> Bool {
  client_keyed_request_matches_acquisition(request, parent.keyed) &&
  request.assembly_accounting is Some(lookup) &&
  physical_equal(request.left, lookup.left) &&
  lookup.selected_request is Some(selected) &&
  physical_equal(selected, request) &&
  lookup.selected_index == Some(-1) &&
  request.row == keyed_lookup_next_original_row(lookup) &&
  request.attempts == 0L &&
  !request.io_complete &&
  lookup.completed is None &&
  lookup.copying is None &&
  lookup.preparation is None &&
  client_effect_keyed_lookup_matches_parent(lookup, parent, ledger) &&
  @resources.original_borrowed_reservation_available(
    parent.identity,
    ledger,
    lookup.reservation,
  )
}

///|
/// The existing child may retain its SAME request after the selected slot or
/// physical attempt advances. This cannot authorize a second attempt.
pub fn client_effect_keyed_request_retained_parent(
  request : ClientKeyedRequest,
  parent : ClientEffectKeyedOriginal,
  ledger : @resources.Ledger,
) -> Bool {
  client_keyed_request_matches_acquisition(request, parent.keyed) &&
  request.assembly_accounting is Some(lookup) &&
  physical_equal(request.left, lookup.left) &&
  client_effect_keyed_lookup_matches_parent(lookup, parent, ledger)
}

///|
pub fn client_effect_keyed_request_rows(
  request : ClientKeyedRequest,
  parent : ClientEffectKeyedOriginal,
  ledger : @resources.Ledger,
) -> Int? {
  guard client_effect_keyed_request_retained_parent(request, parent, ledger) else {
    return None
  }
  let rows = @execution.producer_read_row_count(request.left.read)
  guard request.row >= 0 &&
    request.row < rows &&
    client_effect_keyed_request_retained_parent(request, parent, ledger) else {
    return None
  }
  Some(rows)
}

///|
pub fn client_effect_keyed_lookup_sources_match(
  lookup : ClientKeyedLookupInput,
  parent : ClientEffectKeyedOriginal,
  sources : Array[@query.CapturedInputSource],
) -> Bool {
  guard client_effect_keyed_lookup_matches_parent(lookup, parent, parent.ledger) &&
    lookup.left.composed is Some(original) &&
    sources.length() == original.sources.length() else {
    return false
  }
  for index, source in sources {
    if !physical_equal(source, original.sources[index]) {
      return false
    }
  }
  true
}

///|
/// Exact extra Source-original controls before start. Rows remain in their
/// original capture and the existing lookup grows its own empty assembly on
/// use; no row-count or codec ceiling is converted into preallocated bytes.
/// The columns are the actual checked receiver schema at this selected JOIN.
pub fn client_effect_keyed_capture_start_construction_inventory(
  original : ClientEffectKeyedOriginal,
) -> @execution.PreparationRepresentationUnits? {
  guard client_effect_keyed_original_available(original) &&
    client_effect_keyed_original_ready(original) &&
    @lower.preparation_schema_at(
      @lower.bound_preparation(original.keyed.owner),
      @acquisition.keyed_join_left(original.keyed.binding.join),
    )
    is Some(schema) &&
    @row_host.row_captured_inputs_construction_inventory(1) is Some(captures) &&
    @shape.collection_construction_extent({
      // Restricted completion/output/closure/Some, bound producer+identity,
      // producer preparation/read/Result/Some and original left+copy/Options,
      // composed original+closed origin, input tuple and return carriers.
      // Same Host raw-confirmation reader duty/flight and its narrow Store
      // callbacks add H4/R12/W3 before the Node publication port exists.
      records: 24L,
      record_references: 74L,
      record_words: 45L,
      reference_arrays: 3L,
      reference_items: 2L,
      scalar_arrays: 1L,
      scalar_items: @schema.field_count(schema).to_int64(),
      maps: 0L,
      map_entries: 0L,
    })
    is Some(controls) else {
    return None
  }
  @execution.compose_preparation_representation([
    captures,
    {
      record_headers: controls.record_headers,
      reference_slots: controls.reference_slots,
      scalar_words: controls.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  ])
}

///|
/// Borrow the same immutable left object already owned by this lookup. This
/// neither starts a second assembly nor confers a current Source permission.
pub fn client_keyed_lookup_left(
  lookup : ClientKeyedLookupInput,
) -> ClientKeyedLeftRead {
  lookup.left
}
