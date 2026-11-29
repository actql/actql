///|
let file_effect_projection_version = "actql-native-file-effect-capture-projection/0.1"

///|
/// The Store authenticates this private packet independently of the Run and
/// Checkpoint. The canonical Capture and Preview keep their original identities.
pub struct FileEffectProjectionPacket {
  run_cid : String
  request_scope : String
  authority_scope : String
  store_authority : String
  capture_cid : String
  capture_digest : String
  preview_cid : String
  preview_digest : String
  pair_digest : String
  selection : FileEffectProjectionSelection
  logical_limits : (Int, Int, Int)
  capture : String
  preview : String
  wire : String
  priv packet_digest : String
}

///|
fn file_effect_projection_wire_digest(wire : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(wire))
}

///|
pub fn FileEffectProjectionPacket::digest(self : Self) -> String {
  self.packet_digest
}

///|
fn file_effect_projection_packet_extent(
  root : @json.CanonicalValue,
  field : String,
  max : Int,
) -> Int raise @encode.EncodeFailure {
  guard @json.object_field(root, field) is Some(@json.Number(value)) &&
    value >= 1.0 &&
    value <= max.to_double() &&
    value.to_int().to_double() == value else {
    raise @encode.InvalidStructure
  }
  value.to_int()
}

///|
pub fn admit_file_effect_projection_packet(
  wire : String,
  max_record_bytes : Int,
) -> Result[FileEffectProjectionPacket, FileEffectProjectionIssue] {
  let limits = (max_record_bytes, 8192, 4)
  try {
    let root = file_effect_projection_parse(wire, limits)
    guard @json.object_field_count(root) == Some(18) &&
      evidence_string(root, "version") == Some(file_effect_projection_version) &&
      file_effect_projection_canonical(root, limits) == wire &&
      @json.object_field(root, "slots") is Some(slot_value) &&
      evidence_string_array(slot_value) is Some(slots) &&
      !slots.is_empty() &&
      slots.length() <= 4096 else {
      return Err(InvalidProjection)
    }
    let select_cid = fn(name) raise @encode.EncodeFailure {
      let cid = file_effect_projection_field(root, name)
      if !valid_contract_cid(cid) {
        raise @encode.InvalidStructure
      }
      cid
    }
    let seen : Map[String, Bool] = Map([])
    for slot in slots {
      if !valid_contract_cid(slot) || seen.contains(slot) {
        return Err(InvalidProjection)
      }
      seen[slot] = true
    }
    Ok({
      run_cid: select_cid("run_cid"),
      request_scope: select_cid("request_scope_cid"),
      authority_scope: select_cid("authority_scope_cid"),
      store_authority: select_cid("store_authority_cid"),
      capture_cid: select_cid("captured_run_cid"),
      capture_digest: select_cid("captured_wire_digest"),
      preview_cid: select_cid("preview_cid"),
      preview_digest: select_cid("preview_wire_digest"),
      pair_digest: select_cid("pair_digest"),
      selection: {
        batch_cid: select_cid("batch_cid"),
        accounting_cid: select_cid("accounting_cid"),
        slots,
      },
      logical_limits: (
        file_effect_projection_packet_extent(root, "wire_bytes", 16777216),
        file_effect_projection_packet_extent(root, "nodes", 100000),
        file_effect_projection_packet_extent(root, "depth", 64),
      ),
      capture: file_effect_projection_field(root, "capture"),
      preview: file_effect_projection_field(root, "preview"),
      wire,
      packet_digest: file_effect_projection_wire_digest(wire),
    })
  } catch {
    @encode.OutputLimit => Err(InvalidExtent)
    _ => Err(InvalidProjection)
  }
}

///|
pub fn issue_file_effect_projection_packet(
  capture : PreparedCapturedEffectRun,
  preview : EffectPreviewIdentity,
  preview_wire : String,
  originals : FileEffectProjectionOriginals,
  selection : FileEffectProjectionSelection,
  request_scope : String,
  authority_scope : String,
  store_authority : String,
  pair_digest : String,
  max_record_bytes : Int,
) -> Result[FileEffectProjectionPacket, FileEffectProjectionIssue] {
  let limits = prepared_captured_effect_run_limits(capture)
  let captured = capture.captured
  let projected_capture = match
    file_effect_projection_transform(
      originals,
      captured.value,
      false,
      limits,
      false,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let capture_digest = file_effect_projection_wire_digest(captured.wire)
  match
    restore_file_effect_capture_projection(
      originals, projected_capture, false, capture_digest, limits,
    ) {
    Ok(value) if value == captured.wire => ()
    Ok(_) => return Err(ChangedIdentity)
    Err(issue) => return Err(issue)
  }
  let projected_preview = match
    issue_file_effect_capture_projection(originals, preview_wire, true, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  try {
    let writer = @encode.writer(max_record_bytes, 8192, 4)
    defer @encode.cancel_writer(writer)
    @encode.begin_ordered_object(writer)
    for
      (key, value) in [
        ("accounting_cid", selection.accounting_cid),
        ("authority_scope_cid", authority_scope),
        ("batch_cid", selection.batch_cid),
        ("capture", projected_capture),
        ("captured_run_cid", captured.identity),
        ("captured_wire_digest", capture_digest),
      ] {
      @encode.ordered_key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.ordered_key(writer, "depth")
    @encode.number_value(writer, limits.2.to_double())
    @encode.ordered_key(writer, "nodes")
    @encode.number_value(writer, limits.1.to_double())
    for
      (key, value) in [
        ("pair_digest", pair_digest),
        ("preview", projected_preview),
        ("preview_cid", preview.semantic_cid),
        (
          "preview_wire_digest",
          file_effect_projection_wire_digest(preview_wire),
        ),
        ("request_scope_cid", request_scope),
        ("run_cid", preview.run_identity_cid),
      ] {
      @encode.ordered_key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.ordered_key(writer, "slots")
    @encode.begin_array(writer)
    for slot in selection.slots {
      @encode.string_value(writer, slot)
    }
    @encode.end_array(writer)
    @encode.ordered_key(writer, "store_authority_cid")
    @encode.string_value(writer, store_authority)
    @encode.ordered_key(writer, "version")
    @encode.string_value(writer, file_effect_projection_version)
    @encode.ordered_key(writer, "wire_bytes")
    @encode.number_value(writer, limits.0.to_double())
    @encode.end_object(writer)
    admit_file_effect_projection_packet(
      @encode.finish(writer),
      max_record_bytes,
    )
  } catch {
    @encode.OutputLimit => Err(InvalidExtent)
    _ => Err(InvalidProjection)
  }
}

///|
/// The final Receipt identifies the canonical Capture even when its backing
/// is stored behind the selected private File locator.
pub fn publication_receipt_capture_cid(
  receipt : PublicationContract,
) -> String? {
  if receipt.name != "run_receipt" {
    return None
  }
  contract_string(receipt, "captured_run_cid")
}
