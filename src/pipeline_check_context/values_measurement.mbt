///|
#derive(Debug)
pub(all) enum ValuesMeasurementIssue {
  InvalidRequirement
  ForeignOwner
  NeedsBinding(Int32, Int32)
  Encoding(@encode.EncodeFailure)
}

///|
/// Measure the execution params' complete /rows JSON value for one owned values
/// requirement. Returns (UTF-8 bytes, value nodes, peak container depth), including
/// the outer array and row objects, but not the schema or params envelope.
/// Bindings come only from this cell-resolution owner's exact occurrences.
/// These numbers are measurement material, not bound witnesses, selected Host
/// ceilings or a discharge of ResolvePublicationResources.
pub fn measure_operation_values_rows(
  cells : ProgramOperationCells,
  requirement_index : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, Int32, Int32), ValuesMeasurementIssue] {
  let owner = match bound_values_resource_owner(cells, requirement_index) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  measure_values_resource_rows(owner, max_bytes, max_nodes, max_depth)
}

///|
fn measure_values_resource_rows(
  owner : ValuesResourceOwner,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(Int32, Int32, Int32), ValuesMeasurementIssue] {
  let values = owner.values
  let schema = @values.output_schema(values)
  let width = @schema.field_count(schema)
  let mut next_binding = 1
  try {
    let out = @encode.measuring_writer(max_bytes, max_nodes, max_depth)
    @encode.begin_array(out)
    for row_index in 0..<@values.row_count(values) {
      @encode.begin_object(out)
      let row = @values.row_at(values, row_index).unwrap()
      for column in 0..<width {
        let field = @schema.field_at(schema, column).unwrap()
        @encode.key(out, @schema.reference_name(field.name))
        let (value, next) = match
          values_resource_cell(owner, row, row_index, column, next_binding) {
          Ok(v) => v
          Err(e) => return Err(e)
        }
        next_binding = next
        @value.emit_wire_value(value.value, out)
      }
      @encode.end_object(out)
    }
    if next_binding != @values.pending_validation_count(values) {
      return Err(ForeignOwner)
    }
    @encode.end_array(out)
    Ok(@encode.finish_measurement_usage(out))
  } catch {
    error => Err(Encoding(error))
  }
}

///|
fn resolved_values_cell(
  cells : ProgramOperationCells,
  site : OperationRequirementSite,
  values : @values.CheckedValues,
  requirement_index : Int32,
  row : @values.Row,
  row_index : Int32,
  column : Int32,
  next_binding : Int32,
) -> Result[(@value.CheckedValue, Int32), ValuesMeasurementIssue] {
  match @values.cell_at(row, column).unwrap() {
    @values.Literal(value, ..) => Ok((value, next_binding))
    @values.Parameter(_, ..) => {
      let requirements = cells.requirements
      if next_binding >= requirements.entries.length() - requirement_index {
        return Err(ForeignOwner)
      }
      let position = requirement_index + next_binding
      guard cells.by_requirement.get(position) is Some(index) else {
        return Err(ForeignOwner)
      }
      let entry = cells.entries[index]
      if !physical_equal(entry.site, requirements.entries[position]) ||
        !physical_equal(entry.values, values) ||
        !physical_equal(entry.site.obligations, site.obligations) ||
        !physical_equal(entry.site.pipeline, site.pipeline) ||
        entry.site.stage != site.stage ||
        entry.site.producer_visit != site.producer_visit ||
        entry.site.step != site.step ||
        entry.site.group != site.group ||
        entry.site.index != next_binding ||
        entry.occurrence.row != row_index ||
        entry.occurrence.column != column {
        return Err(ForeignOwner)
      }
      guard entry.site.requirement
        is @pipeline.ValuesRequirement(@values.BindCell(_)) else {
        return Err(ForeignOwner)
      }
      // Name/type checks belong to this exact resolved occurrence. Do not
      // rescan a potentially long Parameter name while measuring values.
      Ok((entry.parameter.value, next_binding + 1))
    }
  }
}
