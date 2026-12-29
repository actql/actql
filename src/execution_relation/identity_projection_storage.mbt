///|
priv enum ProjectionStorageFunding {
  ProjectionUnfunded
  ProjectionOriginal(OutputWorkspaceOriginal)
  // The typed import measured either copied DATA or the original pinned rows.
  // The Result must independently reserve it before using the immutable rows.
  ProjectionImported(Int64)
}

///|
fn projection_output_funding(
  funding : OutputWorkspaceOriginal?,
) -> ProjectionStorageFunding {
  match funding {
    None => ProjectionUnfunded
    Some(original) => ProjectionOriginal(original)
  }
}

///|
/// Exact admitted usage of a sealed dense scalar projection, with the
/// original output-accounting identity and no callbacks.
priv struct ProjectionStorageMeasure {
  usage : ValueUsage
  depth : Int32
  funding : ProjectionStorageFunding
}

///|
fn flat_projection_storage_schema(schema : @schema.Schema) -> Bool {
  if !@schema.all_fields_required(schema) {
    return false
  }
  for index in 0..<@schema.field_count(schema) {
    match @schema.field_at(schema, index).unwrap().contract.shape {
      @contract.Number
      | @contract.Signed64
      | @contract.Boolean
      | @contract.Text(_)
      | @contract.Date
      | @contract.Timestamp
      | @contract.Decimal(..)
      | @contract.Bytes => ()
      _ => return false
    }
  }
  true
}

///|
fn projection_storage_measure(
  rows : AdmittedOutputRows,
  funding : OutputWorkspaceOriginal?,
) -> ProjectionStorageMeasure {
  let depth = if rows.rows.is_empty() {
    0
  } else if @schema.field_count(rows.schema) == 0 {
    1
  } else {
    2
  }
  { usage: rows.usage, depth, funding: projection_output_funding(funding), }
}

///|
fn projection_usage_fits(
  measure : ProjectionStorageMeasure,
  limits : ValueLimits,
) -> Bool {
  let usage = measure.usage
  usage.nodes <= limits.max_nodes &&
  usage.text_bytes <= limits.max_text_bytes &&
  usage.work <= limits.max_work &&
  measure.depth <= limits.max_depth
}

///|
fn identity_projection_storage(
  input : FixedRelationRead,
  projection : @lower.PreparedProjection?,
  input_schema : @schema.Schema,
  output_schema : @schema.Schema,
  funding : OutputWorkspaceOriginal?,
  without_account : Bool,
) -> CompletedAdmitted? {
  guard input is CompletedRelation(read) &&
    projection is Some(view) &&
    read.bound.output.representation is None &&
    read.bound.output.table is Some(AdmittedTable(table)) &&
    table.projection_measure is Some(measure) else {
    return None
  }
  let usable = match (measure.funding, funding) {
    (ProjectionImported(_), Some(_)) => true
    (ProjectionOriginal(original), Some(receiver)) =>
      same_output_workspace_original(original, receiver)
    (ProjectionUnfunded, None) => without_account
    _ => false
  }
  if !usable {
    return None
  }
  let width = @schema.field_count(input_schema)
  if width != @schema.field_count(output_schema) ||
    width != table.names.length() ||
    width != read.columns.length() ||
    !@schema.all_fields_required(output_schema) {
    return None
  }
  for index in 0..<width {
    guard read.columns[index] == index &&
      @lower.projection_field_at(view, index) is Some(field) &&
      @schema.field_at(input_schema, index) is Some(source) &&
      @schema.field_at(output_schema, index) is Some(destination) &&
      field.input == source.name &&
      field.output == source.name &&
      destination.name == source.name &&
      @schema.field_reference_name_at(input_schema, index) ==
      Some(table.names[index]) else {
      return None
    }
    if !(@contract.type_equal(source.contract, destination.contract, 1) catch {
        _ => false
      }) {
      return None
    }
  }
  Some(table)
}
