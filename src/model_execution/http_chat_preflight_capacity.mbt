///|
/// Inventory one portable preflight while its original Plan is retained.
/// Provider/contract/input values are borrowed from their existing owners.
pub fn model_http_chat_preflight_capacity(
  profile : @environment.ModelResponseProfile,
  max_frames : Int32,
) -> @relation.ExecutionCapacity? {
  let bounds = @environment.model_response_profile_limits(profile)
  guard @encode.text_writer_construction_inventory(
      bounds.request_bytes,
      bounds.parse_nodes,
      bounds.parse_depth,
    )
    is Some(writer) &&
    @admitted.wire_emit_bounded_construction_inventory(max_frames)
    is Some(input) else {
    return None
  }
  let bytes = bounds.request_bytes.to_int64()
  guard portable_model_http_profile_mode(profile) is Some(mode) &&
    mode.completion_basis() ==
    @environment.model_response_profile_completion_basis(profile) else {
    return None
  }
  let decision = mode.decision() is Some(_)
  let (records, references, words, text) = if mode.generation()
    is Some(generation) {
    guard @contract.json_schema_emission_bounded_construction_extent(max_frames)
      is Some(schema) else {
      return None
    }
    let fragments = generation.request_fragments()
    (
      Int64::max(schema.record_headers, input.record_headers) + fragments,
      Int64::max(schema.reference_slots, input.reference_slots) + 2L * fragments,
      Int64::max(schema.scalar_words, input.scalar_words) + fragments,
      3L * bytes,
    )
  } else {
    // State validation, emission and positional question emission run in
    // sequence. Both stack backings can survive their high-water marks.
    // The active stack has at most one frame per slot, plus a key/text
    // cursor, positional key scratch and the enclosing HTTP projection.
    let slots = 2L * (max_frames.to_int64() + 1L)
    (
      input.record_headers + slots + 12L,
      input.reference_slots + 3L * slots + 20L,
      input.scalar_words + slots + 12L,
      2L * bytes + 32L,
    )
  }
  @relation.preparation_execution_capacity({
    // The preflight pair and closures, retired projection shells, Plan and
    // invocation variant/closure, empty attachment vector, prepared body and
    // returned carriers. The body has a single no-BOM UTF8 backing.
    retained: {
      // Decision retains the original question view and payload variant.
      // Its HTTP body aliases the same single backing as the prepared Plan.
      record_headers: if decision {
        17L
      } else {
        14L
      },
      reference_slots: if decision {
        49L
      } else {
        41L
      },
      scalar_words: 20L,
      owned_utf16_units: 0L,
      owned_wire_bytes: bytes,
    },
    workspace: {
      // One writer and one active emitter. The intermediate input and schema
      // strings overlap the final writer. UTF8 encoding can also retain a JS
      // input slice. The pinned non-JS encoder fills one exact byte array.
      // The fixed remainder covers projection phases/results, generation,
      // the two-message array and pair records, and the UTF8 view.
      // The bound original-startup guard and result can overlap this call.
      record_headers: writer.record_headers + records + 23L,
      reference_slots: writer.reference_slots + references + 42L,
      scalar_words: writer.scalar_words + words + 28L,
      owned_utf16_units: writer.owned_utf16_units +
      text +
      input.owned_utf16_units,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Recheck a Portable codec against the same consumed Model startup loan.
/// No aggregate headroom, other component's token or new reservation qualifies.
pub fn check_original_model_http_chat_preflight_capacity(
  startup : OriginalModelStartup,
  provider : AdmittedStructuredModelProvider,
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> Result[Unit, ModelExecutionIssue] {
  guard startup.used &&
    startup.shared_mock is Some(purpose) &&
    physical_equal(purpose.provider, provider.capability.provider) &&
    @resources.capacity_reservation_matches(
      startup.ledger,
      startup.capacity,
      startup.retained_bytes,
      startup.execution_bytes,
    ) &&
    retained_bytes >= 0L &&
    execution_bytes >= retained_bytes else {
    return Err(RequestIdentity)
  }
  match @resources.check_original_resources_mutable(startup.ledger) {
    Err(issue) => return Err(Ledger(issue))
    Ok(_) => ()
  }
  if retained_bytes > startup.retained_bytes {
    return Err(Ledger(@resources.RetentionLimit))
  }
  if execution_bytes > startup.execution_bytes {
    return Err(Ledger(@resources.ExecutionLimit))
  }
  Ok(())
}
