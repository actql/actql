///|
/// Encode the existing Native Store association for an original Run and Source.
/// The caller supplies the already-serialized PublicationPayload request and
/// retains all binding checks, physical custody and cleanup responsibility.
/// These bytes are not an admitted contract, storage proof or execution permit.
pub fn native_effect_source_custody_record_json(
  run : PublicationContract,
  source : CapturedEffectSourceArtifact,
  request_wire : String,
  store_authority_cid : String,
  physical_digest : String,
  physical_bytes : Int64,
  cleanup_complete : Bool,
  max_record_bytes : Int32,
) -> Result[String, PublicationContractIssue] {
  encode_effect_source_custody_wire(
    {
      cleanup_complete,
      holding_cid: captured_effect_source_holding_cid(source),
      request_wire,
      physical_bytes,
      physical_digest,
      run_wire: publication_contract_json(run),
      source_wire: captured_effect_source_artifact_json(source),
      store_authority_cid,
    },
    max_record_bytes,
  )
}

///|
const EFFECT_SOURCE_CUSTODY_WIRE_VERSION : String = "actql-native-effect-source-custody/0.1"

///|
/// The original row's fields, before proof of membership or physical custody.
pub struct EffectSourceCustodyWire {
  cleanup_complete : Bool
  holding_cid : String
  request_wire : String
  physical_bytes : Int64
  physical_digest : String
  run_wire : String
  source_wire : String
  store_authority_cid : String
}

///|
fn encode_effect_source_custody_wire(
  original : EffectSourceCustodyWire,
  max_record_bytes : Int32,
) -> Result[String, PublicationContractIssue] {
  let writer = @encode.writer(max_record_bytes, 128, 4) catch {
    _ => return Err(Encoding)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "cleanup_complete")
    @encode.bool_value(writer, original.cleanup_complete)
    @encode.key(writer, "holding_cid")
    @encode.string_value(writer, original.holding_cid)
    @encode.key(writer, "payload_request")
    @encode.string_value(writer, original.request_wire)
    @encode.key(writer, "physical_bytes")
    @encode.string_value(writer, original.physical_bytes.to_string())
    @encode.key(writer, "physical_digest")
    @encode.string_value(writer, original.physical_digest)
    @encode.key(writer, "run_definition")
    @encode.string_value(writer, original.run_wire)
    @encode.key(writer, "source_artifact")
    @encode.string_value(writer, original.source_wire)
    @encode.key(writer, "store_authority_cid")
    @encode.string_value(writer, original.store_authority_cid)
    @encode.key(writer, "version")
    @encode.string_value(writer, EFFECT_SOURCE_CUSTODY_WIRE_VERSION)
    @encode.end_object(writer)
  } catch {
    _ => return Err(Encoding)
  }
  let wire = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok(wire)
}

///|
/// Read the existing bounded custody record. Embedded contracts are still
/// wire and the returned value conveys no authority to reclaim the payload.
pub fn decode_effect_source_custody_wire(
  wire : String,
  max_record_bytes : Int32,
) -> Result[EffectSourceCustodyWire, PublicationContractIssue] {
  let body = match
    parse_contract_wire(wire, max_record_bytes, 128, 4, data_keys=true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  fn text(key : String) -> String? {
    optional_string(@json.object_field(body, key))
  }
  guard @json.object_field_count(body) == Some(9) &&
    text("version") == Some(EFFECT_SOURCE_CUSTODY_WIRE_VERSION) &&
    @json.object_field(body, "cleanup_complete")
    is Some(@json.Bool(cleanup_complete)) &&
    text("holding_cid") is Some(holding_cid) &&
    text("payload_request") is Some(request_wire) &&
    text("physical_bytes") is Some(physical_size) &&
    @scalar.read_decimal_int64(physical_size) is Ok(physical_bytes) &&
    physical_bytes >= 0L &&
    text("physical_digest") is Some(physical_digest) &&
    text("run_definition") is Some(run_wire) &&
    text("source_artifact") is Some(source_wire) &&
    text("store_authority_cid") is Some(store_authority_cid) else {
    return Err(InvalidWire)
  }
  let original = {
    cleanup_complete,
    holding_cid,
    request_wire,
    physical_bytes,
    physical_digest,
    run_wire,
    source_wire,
    store_authority_cid,
  }
  guard encode_effect_source_custody_wire(original, max_record_bytes) ==
    Ok(wire) else {
    return Err(InvalidWire)
  }
  Ok(original)
}

///|
pub fn EffectSourceCustodyWire::completed_wire(
  self : Self,
  max_record_bytes : Int32,
) -> Result[String, PublicationContractIssue] {
  encode_effect_source_custody_wire(
    { ..self, cleanup_complete: true, },
    max_record_bytes,
  )
}

///|
/// This secondary key marks a physical request with shared custody.
/// Its body stores the material CID and owns no separate allocation.
pub fn effect_source_custody_share_index_key(material : String) -> String {
  material + "/shared"
}
