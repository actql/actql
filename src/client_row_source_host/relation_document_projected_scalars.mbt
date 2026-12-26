///|
/// The source grammar has admitted the keys in original order. Map them to
/// the original declaration without walking or copying an indexed value tree.
/// Preserve the closed-object decision before admitting fields in schema order.
fn relation_document_projected_scalars(
  row : @source.JsonProjectedRow,
  field_slots : Map[String, Int32],
  positions : Array[Int32],
  columns : Array[String],
  contracts : Array[@contract.Contract],
  bytes : Bytes,
  limits : @admitted.Limits,
  work : Ref[Int32],
) -> Array[@admitted.CheckedValue] raise RelationDocumentStop {
  let fields = @source.json_projected_row_fields(row)
  for index in 0..<positions.length() {
    positions[index] = -1
  }
  for position, field in fields {
    guard field_slots.get(field.key) is Some(index) else {
      raise RelationDocumentStop(InvalidPage)
    }
    positions[index] = position
  }
  columns.mapi((index, name) => {
    guard positions[index] >= 0 else { raise RelationDocumentStop(Value(name)) }
    let field = fields[positions[index]]
    let contract = contracts[index]
    try {
      let integer_token = if contract.shape is @contract.Signed64 &&
        field.value is @source.Number(_) {
        let span = field.span
        let length = span.end_byte - span.start_byte
        relation_document_work(work, length)
        Some(
          @utf8.decode(bytes[span.start_byte:span.end_byte]) catch {
            _ => raise RelationDocumentStop(InvalidPage)
          },
        )
      } else {
        None
      }
      relation_document_work(work, 1)
      @admitted.admit_projected_source_scalar(
        contract,
        field,
        limits,
        integer_token~,
      ).unwrap_or_else(() => raise RelationDocumentStop(InvalidPage))
    } catch {
      _ => raise RelationDocumentStop(Value(name))
    }
  })
}
