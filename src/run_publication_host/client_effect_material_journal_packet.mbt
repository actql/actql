///|
/// Exact private envelope of the existing saved Effect material. These are
/// serialization fields, not admitted material, current authority or a Run.
pub(all) struct ClientEffectMaterialJournalPacket {
  intent_cid : String
  materials_cid : String
  materials_wire : String
  request_scope_cid : String
  run_definition_cid : String
  submission_reference : String
}

///|
pub fn prepare_client_effect_material_journal_packet(
  packet : ClientEffectMaterialJournalPacket,
) -> Result[(String, Array[(String, String)]), ClientJournalEncodingIssue] {
  let key = packet.request_scope_cid
  let chunks = match
    client_task_material_original_chunks(key, packet.materials_wire) {
    Ok(chunks) => chunks
    Err(issue) => return Err(issue)
  }
  let byte_count = @utf8.encode(packet.materials_wire).length()
  write_effect_material_journal_locator(packet, byte_count, chunks.length()).map(wire => {
      (wire, chunks)
    },
  )
}

///|
fn write_effect_material_journal_locator(
  packet : ClientEffectMaterialJournalPacket,
  byte_count : Int32,
  part_count : Int32,
) -> Result[String, ClientJournalEncodingIssue] {
  try {
    let writer = @encode.writer(131072, 16, 2)
    @encode.begin_object(writer)
    for
      (key, value) in [
        ("intent_cid", packet.intent_cid),
        ("materials_byte_count", byte_count.to_string()),
        ("materials_cid", packet.materials_cid),
        ("materials_part_count", part_count.to_string()),
        ("request_scope_cid", packet.request_scope_cid),
        ("run_definition_cid", packet.run_definition_cid),
        ("submission_reference", packet.submission_reference),
      ] {
      @encode.key(writer, key)
      @encode.string_value(writer, value)
    }
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}

///|
fn read_effect_material_journal_locator(
  wire : String,
) -> (ClientEffectMaterialJournalPacket, Int32, Int32)? {
  let source = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: 131072,
      max_nodes: 16,
      max_depth: 2,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  let cursor = match
    @decode.admit(source, {
      max_nodes: 16,
      max_depth: 2,
      max_string_bytes: 131072,
      max_total_string_bytes: 131072,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  guard @decode.closed_object(cursor, [
      "intent_cid", "materials_byte_count", "materials_cid", "materials_part_count",
      "request_scope_cid", "run_definition_cid", "submission_reference",
    ])
    is Ok(fields) &&
    effect_material_journal_text(fields, "intent_cid") is Some(intent_cid) &&
    effect_material_journal_text(fields, "materials_cid") is Some(materials_cid) &&
    effect_material_journal_text(fields, "materials_byte_count")
    is Some(byte_count) &&
    @scalar.read_decimal_int64(byte_count) is Ok(bytes) &&
    bytes > 0L &&
    bytes <= @remote.REMOTE_RUN_MATERIALS_MAX_BYTES.to_int64() &&
    effect_material_journal_text(fields, "materials_part_count")
    is Some(part_count) &&
    @scalar.read_decimal_int64(part_count) is Ok(parts) &&
    parts > 0L &&
    parts <= 3L &&
    effect_material_journal_text(fields, "request_scope_cid")
    is Some(request_scope_cid) &&
    effect_material_journal_text(fields, "run_definition_cid")
    is Some(run_definition_cid) &&
    effect_material_journal_text(fields, "submission_reference")
    is Some(submission_reference) else {
    return None
  }
  let packet : ClientEffectMaterialJournalPacket = {
    intent_cid,
    materials_cid,
    materials_wire: "",
    request_scope_cid,
    run_definition_cid,
    submission_reference,
  }
  guard write_effect_material_journal_locator(
      packet,
      bytes.to_int(),
      parts.to_int(),
    )
    is Ok(canonical) &&
    canonical == wire else {
    return None
  }
  Some((packet, bytes.to_int(), parts.to_int()))
}

///|
pub fn client_effect_material_journal_locator_cid(
  wire : String,
  request_scope_cid : String,
  definition_cid : String,
) -> String? {
  guard read_effect_material_journal_locator(wire) is Some((packet, _, _)) &&
    packet.matches_run(request_scope_cid, definition_cid) else {
    return None
  }
  Some(packet.materials_cid)
}

///|
pub fn[E] read_client_effect_material_journal_packet(
  wire : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund_workspace~ : ((Int64) -> Result[Unit, E])? = None,
) -> Result[ClientEffectMaterialJournalPacket, E] {
  guard read_effect_material_journal_locator(wire)
    is Some((packet, bytes, parts)) else {
    return Err(custody_lost)
  }
  let key = packet.request_scope_cid
  let original : ClientTaskMaterialsOriginal[Unit]? = None
  let mut funded = 0L
  let grow = fund_workspace.map(reserve => {
    peak => {
      if peak <= funded {
        Ok(())
      } else {
        reserve(peak - funded).map(_ => funded = peak)
      }
    }
  })
  read_task_material_original_details_with_original(
    key,
    packet.materials_cid,
    read,
    custody_lost,
    original,
    fund_workspace=grow,
  ).bind(value => {
    let (materials_wire, chunks) = value
    guard chunks.length() == parts &&
      @scalar.admit_utf8_length(materials_wire, bytes) is Ok(actual) &&
      actual == bytes else {
      return Err(custody_lost)
    }
    Ok({ ..packet, materials_wire, })
  })
}

///|
fn ClientEffectMaterialJournalPacket::matches_run(
  self : ClientEffectMaterialJournalPacket,
  request_scope_cid : String,
  definition_cid : String,
) -> Bool {
  self.request_scope_cid == request_scope_cid &&
  self.run_definition_cid == definition_cid
}

///|
fn ClientEffectMaterialJournalPacket::matches_submission(
  self : ClientEffectMaterialJournalPacket,
  record : ClientSubmittedJournalEncoding,
) -> Bool {
  self.intent_cid == client_submitted_intent_cid(record.intent) &&
  self.submission_reference ==
  client_submission_reference_record_wire(record.reference)
}

///|
fn effect_material_journal_text(
  object : @decode.ObjectView,
  key : String,
) -> String? {
  @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
}
