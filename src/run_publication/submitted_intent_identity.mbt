///|
/// The admitted intent excludes submission and attempt references. Both the
/// sender and the Journal address this exact versioned envelope.
pub fn submitted_intent_cid(
  intent : @json.CanonicalValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.hashing_writer(
    max_bytes + 128,
    max_nodes + 4,
    max_depth + 1,
  )
  @encode.begin_object(writer)
  @encode.key(writer, "intent")
  @json.emit_value(intent, writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-submitted-intent/0.1")
  @encode.end_object(writer)
  "sha256:" + @encode.finish_hash(writer)
}
