///|
// The shortest possible nonempty point is ["n","k"]. The full record's
// existing wire ceiling also includes the array, link and phase envelopes.
const CLIENT_MODEL_CUT_MIN_POINT_BYTES : Int32 = 9

///|
let client_model_cut_max_original_points : Int32 = CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES /
  CLIENT_MODEL_CUT_MIN_POINT_BYTES

///|
fn encode_client_model_cut_link(
  transition : ClientModelResourceCutTransition,
  present : FixedArray[ClientJournalPhysicalExactRow],
  absent : FixedArray[ClientJournalPhysicalKey],
  fund : (Int64) -> Bool,
) -> (String, Int64)? {
  guard client_model_cut_originals_fit(present, absent) else { return None }
  let nodes = 7 + 5 * present.length() + 3 * absent.length()
  fn write(writer, digest) raise @encode.EncodeFailure {
    @encode.begin_object(writer)
    @encode.key(writer, "link")
    @encode.string_value(writer, transition.linked_cut_wire)
    @encode.key(writer, "resourceStateCid")
    @encode.string_value(writer, transition.resource_state_cid)
    @encode.key(writer, "originalFacts")
    write_client_model_cut_originals(writer, present, absent, digest)
    @encode.end_object(writer)
  }
  try {
    let measure = @encode.measuring_writer(
      CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES,
      nodes,
      3,
    )
    let digest_extent = "sha256:" + "0".repeat(64)
    write(measure, _ => digest_extent)
    let bytes = @encode.finish_measurement(measure)
    guard @encode.text_writer_live_key_inventory(bytes, 3, 3) is Some(writer) &&
      @execution.preparation_representation_cost({
        record_headers: writer.record_headers,
        reference_slots: writer.reference_slots,
        scalar_words: writer.scalar_words,
        owned_utf16_units: writer.owned_utf16_units,
        owned_wire_bytes: 0L,
      })
      is Some(working) &&
      fund(working) else {
      return None
    }
    let writer = @encode.writer(bytes, nodes, 3)
    write(writer, body => "sha256:" + @sha.hex(body))
    let value = @encode.finish(writer)
    Some((value, 2L * value.length().to_int64()))
  } catch {
    _ => None
  }
}

///|
fn write_client_model_cut_originals(
  writer : @encode.Writer,
  present : FixedArray[ClientJournalPhysicalExactRow],
  absent : FixedArray[ClientJournalPhysicalKey],
  digest : (Bytes) -> String,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_array(writer)
  for point in present {
    @encode.begin_array(writer)
    @encode.string_value(writer, point.namespace_name)
    @encode.string_value(writer, point.row.key)
    @encode.number_value(writer, point.row.revision.to_double())
    @encode.string_value(writer, digest(point.row.body))
    @encode.end_array(writer)
  }
  for point in absent {
    @encode.begin_array(writer)
    @encode.string_value(writer, point.namespace_name)
    @encode.string_value(writer, point.key)
    @encode.end_array(writer)
  }
  @encode.end_array(writer)
}

///|
fn client_model_cut_originals_fit(
  present : FixedArray[ClientJournalPhysicalExactRow],
  absent : FixedArray[ClientJournalPhysicalKey],
) -> Bool {
  let maximum = client_model_cut_max_original_points
  present.length() <= maximum &&
  absent.length() <= maximum - present.length() &&
  present.all(point => {
    !point.namespace_name.is_empty() &&
    !point.row.key.is_empty() &&
    point.row.revision >= 0L &&
    point.row.revision <= 9007199254740991L
  }) &&
  absent.all(point => !point.namespace_name.is_empty() && !point.key.is_empty())
}

///|
/// A mismatch is a refusal. A failed point read is never treated as absence.
/// The caller supplies the original Write's synchronous point reader.
fn client_model_cut_originals_current(
  records : @decode.Cursor,
  run_key : String,
  definition_cid : String,
  read : ((ClientJournalPhysicalKey) -> Result[ClientJournalPhysicalRow?, Unit])?,
) -> Bool {
  guard @decode.array_length(records) is Some(count) &&
    count >= 2 &&
    count <= client_model_cut_max_original_points else {
    return false
  }
  for index in 0..<count {
    guard @decode.element_at(records, index) is Some(point) &&
      @decode.array_length(point) is Some(fields) &&
      @decode.element_at(point, 0).bind(p => @decode.text(p).to_option())
      is Some(namespace_name) &&
      @decode.element_at(point, 1).bind(p => @decode.text(p).to_option())
      is Some(key) &&
      !namespace_name.is_empty() &&
      !key.is_empty() else {
      return false
    }
    let target = { namespace_name, key, }
    if index == 0 &&
      (fields != 4 || namespace_name != "client_runs" || key != run_key) {
      return false
    }
    if index == 1 &&
      (
        fields != 4 ||
        namespace_name != "client_model_call_scopes" ||
        key != definition_cid
      ) {
      return false
    }
    match fields {
      2 =>
        if read is Some(point) && !(point(target) is Ok(None)) {
          return false
        }
      4 => {
        guard @decode.element_at(point, 2).bind(value => {
            @decode.safe_integer(value).to_option()
          })
          is Some(revision) &&
          revision >= 0L &&
          @decode.element_at(point, 3).bind(p => @decode.text(p).to_option())
          is Some(digest) &&
          @publication.valid_contract_cid(digest) else {
          return false
        }
        if read is Some(point) {
          guard point(target) is Ok(Some(row)) &&
            row.key == key &&
            row.revision == revision &&
            "sha256:" + @sha.hex(row.body) == digest else {
            return false
          }
        }
      }
      _ => return false
    }
  }
  true
}

///|
fn read_client_model_cut_originals(
  link : String,
  resource_state_cid : String?,
  fund : (Int64) -> Bool,
) -> @decode.Cursor? {
  let maximum = CLIENT_MODEL_RESOURCE_CUT_MAX_WIRE_BYTES
  let nodes = 7 + 5 * (link.length() / CLIENT_MODEL_CUT_MIN_POINT_BYTES)
  guard link.length() <= maximum &&
    @decode.preserving_json_admission_construction_inventory(
      link.length(),
      nodes,
      3,
    )
    is Some(inventory) &&
    @execution.preparation_representation_cost({
      record_headers: inventory.record_headers,
      reference_slots: inventory.reference_slots,
      scalar_words: inventory.scalar_words,
      owned_utf16_units: inventory.owned_utf16_units,
      owned_wire_bytes: 3L * link.length().to_int64(),
    })
    is Some(working) &&
    fund(working) &&
    @source.parse_json_bytes_preserving(@utf8.encode(link), {
      max_input_bytes: maximum,
      max_nodes: nodes,
      max_depth: 3,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: nodes,
      max_depth: 3,
      max_string_bytes: maximum,
      max_total_string_bytes: maximum,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, ["link", "resourceStateCid", "originalFacts"])
    is Ok(fields) &&
    client_checkpoint_text(fields, "link") is Some(data) &&
    !data.is_empty() &&
    client_checkpoint_text(fields, "resourceStateCid") is Some(cid) &&
    @publication.valid_contract_cid(cid) &&
    (resource_state_cid is None || resource_state_cid == Some(cid)) else {
    return None
  }
  @decode.lookup(fields, "originalFacts")
}

///|
/// Compare an outstanding cut's recorded facts against the Write that is
/// about to commit. A confirmed invalidation no longer fences later changes.
pub fn client_model_resource_cut_precommit_current(
  row : ClientJournalPhysicalRow,
  read : (ClientJournalPhysicalKey) -> Result[ClientJournalPhysicalRow?, Unit],
  fund : (Int64) -> Bool,
) -> Bool {
  guard row.key.length() == 143 &&
    row.key[71] == ':' &&
    read_client_model_resource_cut_record(row.body, None) is Some(saved) &&
    saved.phase.revision() == row.revision &&
    row.key[72:].to_owned() == saved.scope_cid &&
    read_client_model_cut_originals(
      saved.linked_cut_wire,
      saved.resource_state_cid,
      fund,
    )
    is Some(originals) else {
    return false
  }
  let run_key = row.key[:71].to_owned()
  @publication.valid_contract_cid(run_key) &&
  client_model_cut_originals_current(
    originals,
    run_key,
    saved.definition_cid,
    if saved.phase is CutConfirmed {
      None
    } else {
      Some(read)
    },
  )
}
