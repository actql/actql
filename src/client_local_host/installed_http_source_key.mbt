///|
/// The installed profile can declare a conditional key for its selected view.
/// Provider metadata and response order cannot supply this declaration.
pub struct InstalledHttpSourceKey {
  priv names : Array[String]
  wire : String
  bytes : Int32
  nodes : Int32
}

///|
pub fn InstalledHttpSourceAdoption::relation_key(
  self : Self,
  profile : @decode.ObjectView,
  limits : @row_source_host.RowDeclarationLimits,
) -> Result[InstalledHttpSourceKey?, InstalledHttpSourceInstallationIssue] {
  guard @decode.lookup(profile, "key") is Some(original) else {
    return Ok(None)
  }
  let span = @decode.cursor_span(original)
  guard @decode.array_length(original) is Some(count) &&
    count > 0 &&
    count <= limits.max_fields &&
    count <= limits.max_nodes - 4 &&
    span.end_byte >= span.start_byte &&
    @row_source_host.relation_candidate_key_wire_bound(
      count,
      span.end_byte.to_int64() - span.start_byte.to_int64(),
    )
    is Some(bound) else {
    return Err(Profile)
  }
  let bytes = Int64::min(bound, limits.max_bytes.to_int64()).to_int()
  let nodes = count + 4
  let slots = count.to_int64()
  guard @execution.preparation_json_writer_units(
      bytes,
      nodes,
      limits.max_depth,
      copies=2,
      retained_outputs=1,
    )
    is Some(writer) &&
    @execution.preparation_layout_units(
      [
        Records(8L + 6L * slots, headers=1L, references=2L, words=2L),
        ReferenceArrays(1L, arrays=2L, items=2L * slots + 7L),
      ],
      [OwnedText(bytes.to_int64(), copies=1L)],
      base=writer,
    ).bind(@execution.preparation_representation_cost)
    is Some(working) &&
    (self.fund)(working, working) else {
    return Err(Limits)
  }
  guard @row_source_host.read_relation_candidate_key(
      original,
      limits.max_fields,
      _ => true,
    )
    is Ok(names) &&
    @row_source_host.relation_candidate_key_facts_wire(
      names,
      bytes,
      nodes,
      limits.max_depth,
    )
    is Ok(wire) &&
    @scalar.admit_utf8_length(wire, bytes) is Ok(bytes) else {
    return Err(Profile)
  }
  Ok(Some({ names, wire, bytes, nodes, }))
}

///|
pub fn InstalledHttpSourceKey::matches_columns(
  self : Self,
  column : (String) -> @contract.Contract?,
) -> Bool {
  self.names.all(name => {
    column(name).map_or(false, contract => {
      !contract.nullable && @contract.key_comparable(contract, contract)
    })
  })
}
