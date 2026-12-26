///|
/// A borrowed projection of one checked Preview row. It contains no authority,
/// physical operation, reservation or Store owner. The Host funds both passes.
pub struct FileRequest {
  priv binding : String
  priv mapping : String
  priv identity : String
  priv target : @canonical.CanonicalValue
  priv value : @canonical.CanonicalValue?
  priv guarded : (@canonical.CanonicalValue, String)?
  priv ordered_target : @canonical.CanonicalValue?
}

///|
/// The caller has matched the original member, Mapping, binding and execution
/// ordinal. CREATE assigns its own key. UPSERT keeps the full ordered key even
/// when the original observation completed without a row.
pub fn file_request_from_preview(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_ordinal : Int32,
  row : @canonical.CanonicalValue,
  run_definition : @publication.PublicationContract,
  binding : String,
  mapping : String,
  kind : String,
  ordered_key~ : Bool,
) -> FileRequest? {
  guard @canonical.object_field(row, "target_row_identity") is Some(target) &&
    @canonical.object_field(row, "intended_changes") is Some(intended) &&
    @canonical.object_field(row, "before") is Some(before) &&
    @canonical.object_field(row, "target_guard") is Some(target_guard) else {
    return None
  }
  guard (kind != "upsert" || ordered_key) && (kind != "create" || !ordered_key) else {
    return None
  }
  let selected_identity = if kind == "create" {
    ""
  } else {
    match target {
      @canonical.String(identity) if !ordered_key => identity
      @canonical.Array(_) if ordered_key => {
        guard @publication.effect_preview_ordered_row_correlation_wire(
            preview, member_index, row_ordinal,
          )
          is Some(wire) else {
          return None
        }
        wire
      }
      _ => return None
    }
  }
  let absent = @canonical.object_field(before, "state")
    is Some(@canonical.String("absent"))
  let guarded = if kind == "create" || (kind == "upsert" && absent) {
    guard absent &&
      @canonical.object_field_count(before) == Some(1) &&
      @canonical.object_field(target_guard, "state")
      is Some(@canonical.String("not_applicable")) &&
      @canonical.object_field_count(target_guard) == Some(1) else {
      return None
    }
    None
  } else {
    guard @canonical.object_field(before, "state")
      is Some(@canonical.String("present")) &&
      @canonical.object_field(before, "value") is Some(full_before) &&
      @canonical.object_field(target_guard, "state")
      is Some(@canonical.String("version")) &&
      @canonical.object_field(target_guard, "version_cid")
      is Some(@canonical.String(version)) else {
      return None
    }
    Some((full_before, version))
  }
  if kind == "upsert" {
    guard @canonical.object_field(row, "after") is Some(after) &&
      @canonical.object_field(after, "state")
      is Some(@canonical.String("present")) else {
      return None
    }
  }
  let original_value = @canonical.object_field(intended, "value")
  match kind {
    "create" | "update" | "upsert" => {
      guard @canonical.object_field(intended, "state")
        is Some(@canonical.String("present")) &&
        original_value is Some(_) else {
        return None
      }
    }
    "delete" => {
      guard @canonical.object_field_count(intended) == Some(1) &&
        @canonical.object_field(intended, "state")
        is Some(@canonical.String("not_applicable")) &&
        original_value is None &&
        @canonical.object_field(row, "after") is Some(after) &&
        @canonical.object_field_count(after) == Some(1) &&
        @canonical.object_field(after, "state")
        is Some(@canonical.String("absent")) else {
        return None
      }
    }
    _ => return None
  }
  let identity = match guarded {
    Some(_) => selected_identity
    None if kind == "upsert" => selected_identity
    None => {
      guard @publication.effect_file_create_storage_key_from_preview(
          preview,
          member_index,
          row_ordinal,
          @publication.publication_contract_identity(run_definition),
          binding,
        )
        is Ok(identity) else {
        return None
      }
      identity
    }
  }
  let ordered_target = if kind == "upsert" && absent {
    Some(target)
  } else {
    None
  }
  Some({
    binding,
    mapping,
    identity,
    target,
    value: original_value,
    guarded,
    ordered_target,
  })
}

///|
// Bind the row shape once for both the funded measurement and emission.
fn FileRequest::emit(
  self : Self,
  writer : @encode.Writer,
) -> Bool raise @encode.EncodeFailure {
  match self.guarded {
    Some((before, version)) =>
      emit_file_request(
        writer,
        self.binding,
        self.mapping,
        self.target,
        self.value,
        before,
        version,
      )
    None => {
      guard self.value is Some(value) else { return false }
      emit_file_insert_request(
        writer,
        self.binding,
        self.mapping,
        self.identity,
        value,
        self.ordered_target,
      )
    }
  }
  true
}

///|
/// Measure the canonical body without allocating its text or issuing a CID.
pub fn FileRequest::measure(
  self : Self,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (Int32, Int32, Int32)? {
  try {
    let writer = @encode.measuring_writer(max_bytes, max_nodes, max_depth)
    guard self.emit(writer) else { return None }
    Some(@encode.finish_measurement_usage(writer))
  } catch {
    _ => None
  }
}

///|
/// Use the selected Preview, including its old row version, after the caller
/// has funded the measured request, changes and digest.
pub fn FileRequest::materialize(
  self : Self,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (String, String, String, String, String)? {
  let request = try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    guard self.emit(writer) else { return None }
    @encode.finish(writer)
  } catch {
    _ => return None
  }
  let changes_wire = match self.value {
    None => ""
    Some(changes) =>
      @canonical.stringify_value(changes, max_bytes, max_nodes, max_depth) catch {
        _ => return None
      }
  }
  guard @sha.text_hex(request) is Ok(digest) else { return None }
  let version = match self.guarded {
    None => ""
    Some((_, original)) => original
  }
  Some((request, "sha256:" + digest, self.identity, changes_wire, version))
}
