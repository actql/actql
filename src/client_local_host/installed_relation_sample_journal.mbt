///|
fn installed_sample_receipt_bound(namespace_id : String) -> Int64 {
  1024L + 6L * namespace_id.length().to_int64()
}

///|
/// Reopen each stored proof with its issuance budget. Public Sample limits
/// apply to the response document, which does not contain the receipt body.
pub fn installed_sample_proof_limits(
  name : String,
  namespace_id : String,
) -> (Int64, Int32, Int32)? {
  let extra = 6L * namespace_id.length().to_int64()
  match name {
    "sample_adoption_receipt" =>
      Some((installed_sample_receipt_bound(namespace_id), 32, 4))
    "sample_source_generation" =>
      Some(
        (
          installed_sample_generation_bytes.to_int64() + extra,
          installed_sample_generation_nodes,
          4,
        ),
      )
    "sample_original_capture" =>
      Some(
        (
          installed_sample_capture_bytes.to_int64(),
          installed_sample_capture_nodes,
          4,
        ),
      )
    "sample_emission_provenance" =>
      Some(
        (
          installed_sample_emission_bytes.to_int64(),
          installed_sample_emission_nodes,
          4,
        ),
      )
    "sample_reference" =>
      Some(
        (
          installed_sample_reference_bytes.to_int64() + extra,
          installed_sample_reference_nodes,
          4,
        ),
      )
    _ => None
  }
}

///|
/// Only the relation is copied verbatim into the public Sample. The stored
/// receipt and four proof documents have their own issuance bounds.
pub fn installed_sample_journal_read_bytes(
  namespace_id : String,
  response_bytes : Int32,
) -> Int64 {
  response_bytes.to_int64() +
  @publication_host.CLIENT_RELATION_SAMPLE_ADOPTION_PREFIX_BYTES.to_int64() +
  installed_sample_receipt_bound(namespace_id) +
  (installed_sample_generation_bytes +
  installed_sample_capture_bytes +
  installed_sample_emission_bytes +
  installed_sample_reference_bytes).to_int64() +
  2L * 6L * namespace_id.length().to_int64()
}

///|
/// Supplement the live prefix reservation with the synchronous Journal
/// constructor. Durable pages, SQLite's native operation bounds and any
/// uncertain COMMIT remain in the Journal's own physical custody.
fn fund_installed_relation_sample_journal(
  profile : ClientCheckedRelationSampleProfile,
  prefix : InstalledRelationSamplePrefix,
  input : InstalledRelationSampleAdoptionInput,
) -> Result[Int32, InstalledRelationSampleAdoptionIssue] {
  guard prefix.adoption_reservation is Some(reservation) &&
    @publication.run_definition_namespace(profile.definition)
    is Some(namespace_id) else {
    return Err(SampleAdoptionOriginalUnavailable)
  }
  let namespace_bound = 6L * namespace_id.length().to_int64()
  let bound = installed_sample_receipt_bound(namespace_id)
  let (relation_bytes, prefix_nodes, prefix_depth) = @encode.document_usage(
    input.relation,
  )
  let originals = [
    input.source_generation,
    input.capture,
    input.emission,
    input.reference,
  ]
  let mut wire_bytes = relation_bytes.to_int64() + bound
  let mut readmission = 0L
  for original in originals {
    guard @publication.run_evidence_value_wire_usage(original)
      is Some((bytes, nodes, _)) &&
      installed_sample_seal_construction(bytes, nodes) is Some(cost) &&
      @execution.checked_preparation_add_product(readmission, cost, 1L)
      is Some(total) else {
      return Err(SampleAdoptionLimits)
    }
    wire_bytes += bytes.to_int64()
    readmission = total
  }
  guard bound <= 131072L &&
    wire_bytes <= 2147483647L &&
    installed_sample_adoption_construction(
      (installed_sample_generation_bytes.to_int64() + namespace_bound).to_int(),
      (installed_sample_reference_bytes.to_int64() + namespace_bound).to_int(),
      prefix_nodes,
      prefix_depth,
    )
    is Some(prefix_charge) &&
    installed_sample_seal_construction(bound.to_int(), 32)
    is Some(receipt_charge) &&
    @execution.preparation_representation_cost({
      // Four closed JS record trees, receipt body and projections, the
      // callback/transaction frames, positional operands and bounded rows.
      // Each metadata document has at most 32 nodes. The Relation remains
      // a wire, never a recursively decoded JS tree in this write operation.
      record_headers: 768L,
      reference_slots: 2048L,
      scalar_words: 2048L,
      // Borrowed original wires are already funded. The second set covers
      // JS key/text materialization and the receipt's UTF-16 builder.
      owned_utf16_units: 8L * bound,
      // UTF-8 digest input, SQLite binds and their synchronous native copy
      // may coexist until the call returns. Persistent DB/WAL pages are
      // charged independently on the original bounded Journal.
      owned_wire_bytes: 3L * wire_bytes,
    })
    is Some(bridge_charge) &&
    @execution.checked_preparation_add_product(bridge_charge, prefix_charge, 1L)
    is Some(with_prefix) &&
    @execution.checked_preparation_add_product(with_prefix, readmission, 1L)
    is Some(with_readmission) &&
    @execution.checked_preparation_add_product(
      with_readmission, receipt_charge, 2L,
    )
    is Some(total) else {
    return Err(SampleAdoptionLimits)
  }
  // All original seals, four readmissions, receipt seal/readmission and the
  // JS/SQLite frame stay funded during the synchronous Journal call.
  let ledger = @strategy.captured_dag_ledger(profile.captured)
  @resources.grow_capacity_reservation(ledger, reservation, total, total)
  .map_err(issue => SampleAdoptionCapacity(issue))
  .map(_ => wire_bytes.to_int())
}

///|
/// The Journal receives only a synchronous scoped visit of the actual
/// committed output. An equivalent checked profile cannot relabel a prefix.
pub fn with_installed_relation_sample_journal(
  owner : ClientInstalledManagedRun,
  profile : ClientCheckedRelationSampleProfile,
  prefix : InstalledRelationSamplePrefix,
  require_current : () -> Bool,
  consume : (InstalledRelationSampleAdoptionInput, () -> Bool, Int32) -> Bool,
) -> Result[Unit, InstalledRelationSampleAdoptionIssue] {
  guard prefix.original is Some(original) &&
    physical_equal(profile, original.profile) else {
    return Err(SampleAdoptionOriginalUnavailable)
  }
  with_installed_relation_sample_adoption(owner, prefix, require_current, (
    input,
    current,
  ) => {
    let bytes = match
      fund_installed_relation_sample_journal(profile, prefix, input) {
      Err(issue) => return Err(issue)
      Ok(bytes) => bytes
    }
    if !current() {
      return Err(SampleAdoptionAuthorityLost)
    }
    if consume(input, current, bytes) {
      Ok(())
    } else {
      Err(SampleAdoptionVisitorRefused)
    }
  })
}
