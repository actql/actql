///|
/// Quantities for the original relation-name lexer and its returned NameParts.
/// This supplies no permission, allocation or path validation.
pub(all) struct RelationPathConstruction {
  retained : @shape.CollectionConstructionExtent
  retained_utf16_units : Int64
  execution : @shape.CollectionConstructionExtent
  execution_utf16_units : Int64
  execution_wire_bytes : Int64
}

///|
/// The original Document keeps one position per scalar plus its end. Each
/// non-End token consumes at least one source unit. A rejected final token
/// still needs its decoder and diagnostic frame.
pub fn relation_path_construction(
  source : String,
  limits : LexicalLimits,
) -> RelationPathConstruction? {
  if limits.max_source_bytes < 0 ||
    limits.max_source_bytes == 2147483647 ||
    limits.max_tokens < 0 ||
    limits.max_tokens == 2147483647 {
    return None
  }
  // Every well-formed code unit requires at least one byte. Oversized input
  // refuses before the Document constructs any scalar positions.
  let units = if source.length() > limits.max_source_bytes {
    0
  } else {
    source.length()
  }
  let n = units.to_int64()
  let positions = n + 1L
  let tokens = Int64::min(positions, limits.max_tokens.to_int64() + 1L)
  let parts = Int64::min(tokens, 16L)
  // Only QuotedName and Parameter invoke canonical identifier normalization.
  // A rejection is still allowed to have scanned those tokens before grammar.
  let normalizes = units > 0 && (source.contains("`") || source.contains("@"))
  guard @canonical.nfc_lf_retained_output_units(if normalizes { n } else { 0L })
    is Some(normalized) &&
    @shape.collection_construction_extent({
      records: 2L * parts,
      record_references: parts,
      record_words: parts,
      reference_arrays: 1L,
      reference_items: parts,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(retained) &&
    @shape.collection_construction_extent({
      // Position1H6W; Token/lexeme/spelling/origin wrappers per token.
      // Document, scanner/Budget/Tokens, active builder+copies, and one
      // original failure/Range/Span/Result family are fixed.
      records: 40L + positions + 6L * tokens,
      record_references: 48L + 4L * tokens,
      record_words: 56L + 6L * positions + 8L * tokens,
      reference_arrays: 2L,
      reference_items: positions + tokens,
      scalar_arrays: 2L,
      scalar_items: 6L,
      maps: 1L,
      map_entries: if normalizes {
        tokens
      } else {
        0L
      },
    })
    is Some(lexer) else {
    return None
  }
  let admitted = @shape.add_collection_construction_extents(lexer, retained).unwrap()
  let (headers, refs, words, text) = if normalizes {
    let scratch = @canonical.nfc_lf_construction_scratch_extent(units).unwrap()
    (
      scratch.record_headers,
      scratch.reference_slots,
      scratch.scalar_words,
      scratch.owned_utf16_units,
    )
  } else {
    (0L, 0L, 0L, 0L)
  }
  // Cumulative decoded token spellings fit the source spelling. During one
  // token, the builder may grow beside previous strings. Normalization adds
  // one active scratch and cumulative NFC text. The UTF8 comparison also
  // owns its bounded encoded strings before the token owner returns.
  Some({
    retained,
    retained_utf16_units: n + normalized,
    execution: {
      record_headers: admitted.record_headers + headers,
      reference_slots: admitted.reference_slots + refs,
      scalar_words: admitted.scalar_words + words,
    },
    execution_utf16_units: 4L * n + normalized + text + 32L,
    execution_wire_bytes: if normalizes {
      6L * (n + normalized)
    } else {
      0L
    },
  })
}
