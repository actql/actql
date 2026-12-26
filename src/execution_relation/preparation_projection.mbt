///|
/// Normalization scratch retires with the parser. The later projection
/// still shares the complete index, output Strings and fixed material.
/// Validate subtraction in each dimension, not just the overall cost.
pub fn preparation_normalized_projection_capacity(
  parsed : PreparationRepresentationUnits,
  key_units : Int32,
  fixed : PreparationRepresentationUnits,
  later : Array[PreparationRepresentationUnits],
) -> ExecutionCapacity? {
  guard preparation_normalization_units(key_units, scratch_only=true)
    is Some((scratch, _)) &&
    parsed.record_headers >= scratch.record_headers &&
    parsed.reference_slots >= scratch.reference_slots &&
    parsed.scalar_words >= scratch.scalar_words &&
    parsed.owned_utf16_units >= scratch.owned_utf16_units else {
    return None
  }
  let projected : Array[PreparationRepresentationUnits] = [
    {
      record_headers: parsed.record_headers - scratch.record_headers,
      reference_slots: parsed.reference_slots - scratch.reference_slots,
      scalar_words: parsed.scalar_words - scratch.scalar_words,
      owned_utf16_units: parsed.owned_utf16_units - scratch.owned_utf16_units,
      owned_wire_bytes: parsed.owned_wire_bytes,
    },
    fixed,
  ]
  for part in later {
    projected.push(part)
  }
  guard preparation_retained_capacity([parsed, fixed]) is Some(parser_phase) &&
    preparation_retained_capacity(projected) is Some(projection_phase) else {
    return None
  }
  preparation_branch_capacity([parser_phase, projection_phase])
}

///|
/// A projection may count the same borrowed text as both parser and result
/// backing. The caller must establish that alias. Deduct it only from the
/// simultaneous projection, preserving preflight and the escaping result.
pub fn preparation_borrowed_text_capacity(
  result : ExecutionCapacity,
  preflight : ExecutionCapacity,
  projection : ExecutionCapacity,
  borrowed_utf16_units : Int64,
) -> ExecutionCapacity? {
  guard preparation_representation_cost({
      ..empty_preparation_units(),
      owned_utf16_units: borrowed_utf16_units,
    })
    is Some(shared) &&
    projection.execution_bytes >= shared &&
    add_execution_capacity(result, preflight) is Some(prelude) else {
    return None
  }
  execution_capacity(
    result.retained_bytes,
    Int64::max(projection.execution_bytes - shared, prelude.execution_bytes),
  )
}

///|
/// The shapes bound different dimensions of one Value population. A wide
/// record may determine the slot bound while a scalar sets the text bound.
/// Charge each dimension once. Complete sequential phases use a byte peak.
fn preparation_value_dimensions(
  shapes : Array[@admitted.ParameterValuePhaseConstructionInventory],
  returned~ : Bool,
) -> PreparationRepresentationUnits? {
  guard !shapes.is_empty() else { return None }
  let mut headers = 0L
  let mut slots = 0L
  let mut words = 0L
  let mut text = 0L
  for shape in shapes {
    let (body, units) = if returned {
      (shape.returned, shape.returned_utf16_units)
    } else {
      (shape.temporary, shape.temporary_utf16_units)
    }
    guard body.record_headers >= 0L &&
      body.reference_slots >= 0L &&
      body.scalar_words >= 0L &&
      units >= 0L else {
      return None
    }
    headers = Int64::max(headers, body.record_headers)
    slots = Int64::max(slots, body.reference_slots)
    words = Int64::max(words, body.scalar_words)
    text = Int64::max(text, units)
  }
  Some({
    record_headers: headers,
    reference_slots: slots,
    scalar_words: words,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  })
}

///|
/// Retained batch shapes and the currently admitted value need separate
/// bounds. The caller names the one normalization workspace they share.
pub fn preparation_value_storage(
  batch : Array[@admitted.ParameterValuePhaseConstructionInventory],
  current : Array[@admitted.ParameterValuePhaseConstructionInventory],
  normalization~ : @canonical.NormalizationConstructionExtent?,
) -> PreparationStorage? {
  guard preparation_value_dimensions(batch, returned=true) is Some(retained) &&
    preparation_value_dimensions(current, returned=false) is Some(temporary) else {
    return None
  }
  let normalizer = normalization
    .map(preparation_normalization_storage)
    .unwrap_or(empty_preparation_units())
  guard compose_preparation_representation([temporary, normalizer])
    is Some(workspace) else {
    return None
  }
  Some({ retained, workspace, })
}
