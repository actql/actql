///|
// Caller-owned constructors before the Source metadata reservation exists.
// The existing mapping inventory pays for ONE actual preflight Contract. The
// Source's later mapping, holder, path copy and provider payload are excluded.
//
// The finite quote frontier includes three mapping-inventory evaluations,
// document/projection quote walks over the validated Contract. read_checked
// consumes one contract node per Read; Relation decrements cumulative remaining
// nodes across fields and adds at most one final outer object. Hence V<=n+1,
// F<=n and D<=n; five walks cost H(11n+24)/R(26n+81)/S(11n+26). This is a
// validated schema bound, not an assumption about raw document node counts.
// Those mapping/walk terms apply only without an original prepared provider.
// That provider retains the same admitted contract/schema and quote; its
// branch needs only fixed control/correspondence fields, not reconstruction.
// The frontier also includes
// transport arithmetic, original checks, two input validations, nonce
// validation, and their success/refusal products. H/R/S use the central
// representation tariff, including concrete Ok(Unit) and conservative view
// and zero-capture function records. No allocator reuse or unused allowance
// supplies these constructors. Arena Ledger borrow and metadata reservation
// have separate original Native Work components.
pub fn native_relation_file_caller_preparation_inventory(
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_provider~ : NativeRelationFilePreparedProvider? = None,
) -> @execution.PreparationRepresentationUnits? {
  if !file_capture_selected_input_valid(
      selection,
      limits,
      prepared_query=prepared_provider is Some(_),
    ) {
    return None
  }
  let paths = selection.items_path.length().to_int64() +
    (match selection.key_path {
      None => 0L
      Some(path) => path.length().to_int64()
    })
  let mapping : @execution.PreparationRepresentationUnits = match
    prepared_provider {
    Some(original) => {
      if !file_capture_provider_matches(original, selection, limits) {
        return None
      }
      // Correspondence reads only retained immutable fields and bounded path
      // arrays. Contract/geometry were constructed once by its original owner.
      {
        record_headers: 2L,
        reference_slots: 8L,
        scalar_words: 3L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }
    }
    None =>
      match
        @rows.relation_document_mapping_construction_inventory(limits.page) {
        Some(value) => value
        None => return None
      }
  }
  let nodes = if prepared_provider is Some(_) {
    0L
  } else {
    limits.page.max_nodes.to_int64()
  }
  @execution.compose_preparation_representation([
    mapping,
    {
      // The managed selector also borrows its read, capacity and provider.
      record_headers: 3158L + 11L * nodes + 4L * paths,
      reference_slots: 1226L + 26L * nodes + 4L * paths,
      scalar_words: 7285L + 11L * nodes + 8L * paths,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  ])
}

///|
/// Constructor DATA for evaluating the preceding inventory query on accepted
/// inputs. A coordinator composes this under its actual preparation owner.
/// This query itself constructs one five-scalar record in its caller's realm;
/// it performs no mapping construction, reservation or original acquisition.
/// The supplied selection still requires its selected physical profile guard.
pub fn native_relation_file_caller_preparation_evaluation_inventory(
  selection : NativeRelationFileSelection,
) -> @execution.PreparationRepresentationUnits {
  let paths = selection.items_path.length().to_int64() +
    (match selection.key_path {
      None => 0L
      Some(path) => path.length().to_int64()
    })
  native_relation_file_caller_evaluation_units(paths)
}

///|
// Maximum implemented shape: sixteen items-path and sixteen key-path slots.
// This is constructor DATA only, not a Source capacity/profile admission.
pub fn native_relation_file_caller_evaluation_maximum_inventory() -> @execution.PreparationRepresentationUnits {
  native_relation_file_caller_evaluation_units(32L)
}

///|
fn native_relation_file_caller_evaluation_units(
  paths : Int64,
) -> @execution.PreparationRepresentationUnits {
  // Mapping inventory evaluation: the mutually exclusive None branch is
  // H600/R198/S1402; a prepared provider's caller Some and five-scalar
  // returned mapping units are H2/R1/S6. Its correspondence checks borrow
  // existing fields/paths and allocate no containers or current/IO results.
  // Their componentwise maximum remains H600/R198/S1402 on this SAME Read
  // evaluator frame, before later Work growth; this is not unused payload.
  // Source input validation
  // H(14+2K)/R(12+2K)/S(24+4K); Controls record H1/S5;
  // two-part grow-array H3/R19/S2; composition H17/R1/S36.
  {
    record_headers: 635L + 2L * paths,
    reference_slots: 230L + 2L * paths,
    scalar_words: 1469L + 4L * paths,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}
