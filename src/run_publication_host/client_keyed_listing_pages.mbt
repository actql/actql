///|
/// A one-use marker for the exact parent and pages already funded on the
/// original lookup. Holding the marker keeps no Source or page data alive.
priv struct ClientKeyedListingPages {
  mut live : Bool
}

///|
priv struct ClientKeyedStagedListingPages {
  marker : ClientKeyedListingPages
  parent : @publication.RunEvidenceValue
  pages : Array[@publication.RunEvidenceValue]
  index : Int
  retained : Int64
}

///|
fn client_keyed_listing_value_retention(
  value : @publication.RunEvidenceValue,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[Int64, ClientKeyedRequestIssue] {
  guard @publication.run_evidence_value_wire_usage(value)
    is Some((bytes, nodes, depth)) &&
    bytes <= max_bytes &&
    nodes <= max_nodes &&
    depth <= max_depth else {
    return Err(Assembly("listing_page_extent"))
  }
  match
    @publication.run_evidence_value_representation_extent(
      value, max_nodes, max_depth, 2147483647,
    ) {
    Err(issue) => Err(Identity(@publication.Contract(issue)))
    Ok(extent) =>
      match publication_protocol_extent_cost(extent) {
        Some(bytes) => Ok(bytes)
        None => Err(Assembly("capacity_overflow"))
      }
  }
}

///|
/// Stage the recipient's original parent and pages while its Row lender is
/// current. This does not bind a Source metadata slot or start a Request.
/// Bind only after the original Row evidence call has returned successfully.
fn stage_client_keyed_query_source_listing_pages(
  lookup : ClientKeyedLookupInput,
  index : Int,
  request : ClientRequestIdentity,
  loan : @row_host.RowListingEvidenceLoan,
  identity : @query.CapturedSourceRelationIdentity,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[ClientKeyedListingPages, ClientKeyedRequestIssue] {
  guard max_bytes > 0 &&
    max_nodes > 0 &&
    max_depth > 0 &&
    native_source_metadata_phase(
      lookup,
      index,
      owned_identity=Some(identity),
      identifying=true,
    ) &&
    client_keyed_native_left_identity(lookup) is Some(_) &&
    lookup.left.composed is Some(composed) &&
    composed.keyed.program is KeyedEffect(prepared) &&
    prepared_client_effect_request_scope(prepared, request) is Ok(_) &&
    composed.sources.get(index) is Some(source) &&
    @row_host.row_captured_input_requirement_at(composed.captures, index)
    is Some(_) &&
    client_keyed_left_available(lookup.left) &&
    native_source_metadata_phase(
      lookup,
      index,
      owned_identity=Some(identity),
      identifying=true,
    ) &&
    @row_host.row_listing_evidence_loan_original(loan, source)
    is Some((parent, count)) &&
    @publication.source_evidence_file_listing_page_count(parent) == Some(count) &&
    count > 0 else {
    return Err(Assembly("foreign_listing_page_source"))
  }
  let state = match keyed_lookup_source_metadata_state(lookup, request) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  retain_client_keyed_listing_pages(
    lookup,
    state,
    index,
    parent,
    count,
    ordinal => @row_host.row_listing_evidence_loan_page(loan, ordinal),
    () => {
      guard @row_host.row_listing_evidence_loan_original(loan, source)
        is Some((same_parent, same_count)) else {
        return false
      }
      physical_equal(parent, same_parent) && count == same_count
    },
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn retain_client_keyed_listing_pages(
  lookup : ClientKeyedLookupInput,
  state : ClientKeyedNativeSourceState,
  index : Int,
  parent : @publication.RunEvidenceValue,
  count : Int,
  read_page : (Int) -> @publication.RunEvidenceValue?,
  current : () -> Bool,
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[ClientKeyedListingPages, ClientKeyedRequestIssue] {
  guard state.staged_listing is None else {
    return Err(Assembly("claimed_listing_pages"))
  }
  let max_depth = Int::min(max_depth, 16)
  guard @execution.preparation_array_representation(1L, count.to_int64(), false)
    is Some(array) &&
    @execution.preparation_representation_cost({
      ..array,
      // Staged record, one-use marker, and owner's Some carrier.
      record_headers: array.record_headers + 3L,
      reference_slots: array.reference_slots + 4L,
      scalar_words: array.scalar_words + 4L,
    })
    is Some(fixed) &&
    @encode.measuring_writer_construction_extent(0, 4) is Some(measure) else {
    return Err(Assembly("capacity_overflow"))
  }
  let frames = 4L * (max_depth.to_int64() + 1L)
  let workspace = @execution.preparation_representation_cost({
    // One canonical extent cursor, one borrowed member validation, and the
    // ordered measuring writer for the bounded small inline-overflow check.
    record_headers: measure.record_headers + frames + 32L,
    reference_slots: measure.reference_slots + 4L * frames + 40L,
    scalar_words: measure.scalar_words + 4L * frames + 32L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let settled = with_keyed_body_construction(
    lookup,
    @execution.execution_capacity(fixed, fixed + workspace).unwrap(),
    0L,
    fn(grow) {
      let pages : Array[@publication.RunEvidenceValue] = Array(capacity=count)
      let mut retained = fixed
      for ordinal in -1..<count {
        let value = if ordinal < 0 {
          parent
        } else {
          guard read_page(ordinal) is Some(page) else {
            return Err(Assembly("missing_listing_page"))
          }
          if lookup.closed || lookup.left.lookup_issue is Some(_) {
            return Err(Assembly("retired_listing_pages"))
          }
          page
        }
        let bytes = match
          client_keyed_listing_value_retention(
            value, max_bytes, max_nodes, max_depth,
          ) {
          Err(issue) => return Err(issue)
          Ok(value) => value
        }
        guard @execution.checked_preparation_add_product(retained, bytes, 1L)
          is Some(next) &&
          @execution.checked_preparation_add_product(next, workspace, 1L)
          is Some(peak) &&
          @execution.execution_capacity(next, peak) is Some(capacity) else {
          return Err(Assembly("capacity_overflow"))
        }
        match grow(capacity) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        retained = next
        if ordinal >= 0 {
          pages.push(value)
        }
      }
      guard @publication.validate_source_evidence_file_listing_pages(
          parent, pages,
        )
        is Ok(_) else {
        return Err(Assembly("foreign_listing_pages"))
      }
      Ok({ marker: { live: true, }, parent, pages, index, retained, })
    },
    value => {
      guard lookup.native_sources is Some(original) &&
        physical_equal(original, state) &&
        state.staged_listing is None &&
        state.sources.length() == index &&
        current() else {
        return Err(Assembly("retired_listing_pages"))
      }
      state.staged_listing = Some(value)
      Ok(())
    },
    value => @execution.execution_capacity(value.retained, value.retained),
  )
  match settled {
    Err(issue) => Err(issue)
    Ok(value) => Ok(value.value.marker)
  }
}

///|
fn client_keyed_listing_stage_for_parent(
  lookup : ClientKeyedLookupInput,
  index : Int,
  parent : @publication.RunEvidenceValue,
  marker : ClientKeyedListingPages?,
) -> Result[ClientKeyedStagedListingPages?, ClientKeyedRequestIssue] {
  let staged = lookup.native_sources.bind(state => state.staged_listing)
  match
    (
      @publication.source_evidence_file_listing_page_count(parent),
      marker,
      staged,
    ) {
    (None, None, None) => Ok(None)
    (Some(_), Some(marker), Some(receipt)) if marker.live &&
      receipt.index == index &&
      physical_equal(receipt.marker, marker) &&
      physical_equal(receipt.parent, parent) => Ok(Some(receipt))
    _ => Err(Assembly("foreign_listing_page_stage"))
  }
}
