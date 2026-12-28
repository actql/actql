///|
/// A checked terminal Sort/Take. The three statement identities commit to
/// physical projection, full validation and the exact ordered key sequence.
/// The original table contributes no row wire or logical relation CID.
pub(all) struct OrderedQueryValidation {
  fields_cid : String
  validation_cid : String
  result_cid : String
  count : Int64
  offset : Int64
  validated_rows : Int64
  transfer_bytes : Int64
}

///|
pub struct OrderedQueryReceipt {
  validation : OrderedQueryValidation
  received_rows : Int32
  wire_bytes : Int32
  rows_cid : String
  cid : String
}

///|
pub fn seal_ordered_query_receipt(
  validation : OrderedQueryValidation,
  source_identity : Array[String],
  request_cid : String,
  run_cid : String,
  authority_scope_cid : String,
  registration : String,
  attempt : String,
  output : @query.CapturedInputSource,
  identity : @execution.RowWireIdentity,
  limits : @execution.RowWireLimits,
  live : () -> Bool,
) -> OrderedQueryReceipt? {
  guard @query.ordered_query_receipt_matches(
      output,
      identity,
      validation.validated_rows,
      validation.count,
      validation.offset,
      live,
    ) &&
    @query.captured_source_statistics(output) is Some(stats) &&
    stats.canonical_wire_bytes == @execution.row_wire_usage(identity).0 &&
    validation.transfer_bytes > 0L &&
    validation.validated_rows >= 0L &&
    validation.count > 0L &&
    validation.offset >= 0L else {
    return None
  }
  let rows_cid = @execution.row_wire_cid(identity)
  let wire_bytes = stats.canonical_wire_bytes
  let received_rows = stats.rows
  let cid = try {
    let writer = @encode.hashing_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    @encode.begin_array(writer)
    @encode.string_value(writer, "actql-ordered-query-receipt/0.1")
    @encode.begin_array(writer)
    for fact in source_identity {
      @encode.string_value(writer, fact)
    }
    @encode.end_array(writer)
    for
      fact in [
        request_cid,
        run_cid,
        authority_scope_cid,
        registration,
        attempt,
        "sort:0",
        "take:1",
        validation.count.to_string(),
        validation.offset.to_string(),
        validation.fields_cid,
        validation.validation_cid,
        validation.result_cid,
        validation.validated_rows.to_string(),
        "values:valid",
        "key:unique",
        received_rows.to_string(),
        wire_bytes.to_string(),
        rows_cid,
        validation.transfer_bytes.to_string(),
      ] {
      @encode.string_value(writer, fact)
    }
    @encode.end_array(writer)
    "sha256:" + @encode.finish_hash(writer)
  } catch {
    _ => return None
  }
  Some({ validation, received_rows, wire_bytes, rows_cid, cid, })
}
