///|
priv enum EffectCreateChangeValue {
  Source(@json.CanonicalValue)
  Literal(@value.CheckedValue)
}

///|
#derive(Eq, Debug)
pub(all) enum EffectCreateRowIssue {
  InvalidLimits
  InvalidRow
  ForeignLiterals
  WorkLimit
  MissingSourceField(String)
  RejectedNull(String)
  MissingLiteral(String)
  OutputLimit
}

///|
/// Project a result-backed create from its checked row mapping and admitted
/// literals. This is a proposed body only; the captured source and Preview
/// still require their own exact binding and admission.
pub fn effect_create_row_intended_changes_wire(
  terminal : EffectCreateRowTerminal,
  literals : EffectMappingLiterals,
  source_row : @json.CanonicalValue,
  max_fields : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_encode~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[String, EffectCreateRowIssue] {
  if max_fields < 0 ||
    max_work < 0 ||
    max_bytes < 0 ||
    max_nodes < 1 ||
    max_depth < 0 {
    return Err(InvalidLimits)
  }
  guard @json.object_field_count(source_row) is Some(row_width) else {
    return Err(InvalidRow)
  }
  guard effect_create_row_assignment_count(terminal) is Some(count) else {
    return Err(InvalidRow)
  }
  let rule_count = effect_mapping_rule_count(literals.rules)
  let literal_count = effect_mapping_literal_count(literals)
  if count > max_fields ||
    rule_count > max_work ||
    literal_count > max_work - rule_count ||
    count > max_work - rule_count - literal_count {
    return Err(WorkLimit)
  }
  let remaining = max_work - rule_count - literal_count - count
  if count > 0 &&
    (
      row_width > remaining / count ||
      literal_count > remaining / count - row_width
    ) {
    return Err(WorkLimit)
  }
  let mut owns_rule = false
  for index in 0..<rule_count {
    if physical_equal(
        effect_mapping_rule_at(literals.rules, index).unwrap(),
        terminal.rule,
      ) {
      owns_rule = true
    }
  }
  if !owns_rule {
    return Err(ForeignLiterals)
  }
  let changes : Array[(String, EffectCreateChangeValue)] = []
  for index in 0..<count {
    let (target, source, origin, behavior) = match terminal.values {
      Some(values) => {
        let (target, value) = @decode.field_at(values, index).unwrap()
        let wrapper = @decode.open_object(value).unwrap()
        let source = @decode.lookup(wrapper, "field").map(field => {
          @decode.text(field).unwrap()
        })
        (target, source, InlineCreate, "write_null")
      }
      None => {
        let fields = terminal.row_fields.unwrap()
        let (target, source) = @environment.mapping_row_fields_source_at(
          fields, index,
        ).unwrap()
        (
          target,
          source,
          ContractRow,
          @environment.mapping_row_fields_null_behavior_at(fields, index).unwrap(),
        )
      }
    }
    if source is Some(name) {
      let value = match @json.object_field(source_row, name) {
        Some(value) => value
        None => return Err(MissingSourceField(name))
      }
      if value is @json.Null {
        match behavior {
          "reject" => return Err(RejectedNull(target))
          "omit" => continue
          _ => ()
        }
      }
      changes.push((target, Source(value)))
    } else {
      let mut found = false
      for at in 0..<literal_count {
        let binding = effect_mapping_literal_at(literals, at).unwrap()
        if physical_equal(binding.rule, terminal.rule) &&
          binding.target_field == target &&
          binding.origin == origin {
          found = true
          match binding.value {
            Written(value) => changes.push((target, Literal(value)))
            Omitted => ()
          }
        }
      }
      if !found {
        return Err(MissingLiteral(target))
      }
    }
  }
  changes.sort_by((left, right) => @canonical.compare_utf16(left.0, right.0))
  let output = try {
    if before_encode is Some(fund) {
      let (bytes, nodes, depth) = {
        let measured = @encode.measuring_writer(max_bytes, max_nodes, max_depth)
        defer @encode.cancel_writer(measured)
        emit_effect_create_changes(measured, changes)
        @encode.finish_measurement_usage(measured)
      }
      if !fund(bytes, nodes, depth) {
        return Err(OutputLimit)
      }
    }
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    defer @encode.cancel_writer(writer)
    emit_effect_create_changes(writer, changes)
    @encode.finish(writer)
  } catch {
    _ => return Err(OutputLimit)
  }
  Ok(output)
}

///|
/// The checked Mapping supplies the exact number of candidate assignments.
pub fn effect_create_row_assignment_count(
  terminal : EffectCreateRowTerminal,
) -> Int32? {
  match (terminal.row_fields, terminal.values) {
    (Some(fields), None) => Some(@environment.mapping_row_fields_count(fields))
    (None, Some(values)) => @decode.object_length(values)
    _ => None
  }
}

///|
fn emit_effect_create_changes(
  writer : @encode.Writer,
  changes : Array[(String, EffectCreateChangeValue)],
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "state")
  @encode.string_value(writer, "present")
  @encode.key(writer, "value")
  @encode.begin_object(writer)
  for (target, value) in changes {
    @encode.key(writer, target)
    match value {
      Source(value) => @json.emit_value(value, writer)
      Literal(value) => @value.emit_checked_wire_value(value, writer)
    }
  }
  @encode.end_object(writer)
  @encode.end_object(writer)
}
