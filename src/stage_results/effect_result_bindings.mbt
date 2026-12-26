///|
#derive(Eq, Debug)
pub(all) enum EffectResultBindingIssueKind {
  InvalidLimits
  WorkLimit
  ForeignProgram
  MissingResult
  MissingTableInput
  MissingField
  InvalidCommandTarget
  InvalidCommandIdentifier
  UnsupportedTableInput
  InvalidCommandInputKey
}

///|
pub struct EffectResultBindingIssue {
  kind : EffectResultBindingIssueKind
  priv command : Bool
  stage_index : Int32
  effect_id : String
  field : String?
}

///|
pub fn effect_result_binding_issue_kind(
  issue : EffectResultBindingIssue,
) -> EffectResultBindingIssueKind {
  issue.kind
}

///|
pub fn effect_result_binding_issue_stage(
  issue : EffectResultBindingIssue,
) -> Int32 {
  issue.stage_index
}

///|
pub fn effect_result_binding_issue_effect(
  issue : EffectResultBindingIssue,
) -> String {
  issue.effect_id
}

///|
pub fn effect_result_binding_issue_field(
  issue : EffectResultBindingIssue,
) -> String? {
  issue.field
}

///|
pub struct EffectResultBinding {
  header : @syntax.EffectHeader
  result : @results.ResultDefinition?
  table_input : @results.TableInputDefinition?
  fields : Array[EffectResultFieldBinding]
}

///|
#derive(Eq, Debug)
pub(all) enum EffectResultFieldRole {
  EffectSelector
  EffectUpsertKey
  EffectTupleSelector(String)
  EffectCommandTarget
  EffectCommandIdentifier
  EffectValue(String)
  EffectCommandInputKey
}

///|
pub struct EffectResultFieldBinding {
  role : EffectResultFieldRole
  field : @schema.Field
}

///|
pub fn effect_result_field_binding_role(
  binding : EffectResultFieldBinding,
) -> EffectResultFieldRole {
  binding.role
}

///|
pub fn effect_result_field_binding_field(
  binding : EffectResultFieldBinding,
) -> @schema.Field {
  binding.field
}

///|
pub fn effect_result_field_binding_count(
  binding : EffectResultBinding,
) -> Int32 {
  binding.fields.length()
}

///|
pub fn effect_result_field_binding_at(
  binding : EffectResultBinding,
  index : Int32,
) -> EffectResultFieldBinding? {
  binding.fields.get(index)
}

///|
pub fn effect_result_binding_header(
  binding : EffectResultBinding,
) -> @syntax.EffectHeader {
  binding.header
}

///|
pub fn effect_result_binding_result(
  binding : EffectResultBinding,
) -> @results.ResultDefinition? {
  binding.result
}

///|
/// A private Table source is never returned through the public Result getter.
pub fn effect_result_binding_table_input(
  binding : EffectResultBinding,
) -> @results.TableInputDefinition? {
  binding.table_input
}

///|
pub struct EffectResultBindings {
  owner : Checked
  headers : @syntax.EffectHeaders
  members : Array[EffectResultBinding]
  work : Int32
}

///|
pub fn effect_result_bindings_owner(value : EffectResultBindings) -> Checked {
  value.owner
}

///|
pub fn effect_result_bindings_headers(
  value : EffectResultBindings,
) -> @syntax.EffectHeaders {
  value.headers
}

///|
pub fn effect_result_binding_count(value : EffectResultBindings) -> Int32 {
  value.members.length()
}

///|
pub fn effect_result_binding_at(
  value : EffectResultBindings,
  index : Int32,
) -> EffectResultBinding? {
  value.members.get(index)
}

///|
pub fn effect_result_bindings_work(value : EffectResultBindings) -> Int32 {
  value.work
}

///|
fn binding_issue(
  kind : EffectResultBindingIssueKind,
  header : @syntax.EffectHeader,
  field~ : String? = None,
) -> EffectResultBindingIssue {
  {
    kind,
    command: @syntax.effect_header_kind(header) == "command",
    stage_index: @syntax.effect_header_stage(header),
    effect_id: @syntax.effect_header_id(header),
    field,
  }
}

///|
fn binding_field(
  header : @syntax.EffectHeader,
  result : @results.ResultDefinition,
  name : String,
) -> Result[@schema.Field, EffectResultBindingIssue] {
  match @schema.lookup_reference(@results.output_schema(result), name) {
    None => Err(binding_issue(MissingField, header, field=Some(name)))
    Some(field) => Ok(field)
  }
}

///|
fn binding_charge(
  header : @syntax.EffectHeader,
  remaining : Int32,
  amount : Int32,
) -> Result[Int32, EffectResultBindingIssue] {
  if amount > remaining {
    Err(binding_issue(WorkLimit, header))
  } else {
    Ok(remaining - amount)
  }
}

///|
/// Bind authored member fields to the admitted Stage Result schema, or a
/// whole-Relation Store source to its checked private Table declaration.
/// This retains exact source ownership and checked field contracts, and
/// rejects an ordinary Command field target that is not a non-null ResourceRef.
/// A published STORE selector has no row target field; the original pair is
/// checked separately by bind_effect_command_targets. This does not establish
/// Mapping/Command compatibility, current authority, Preview, or apply
/// admission. The binding is not an execution permit.
pub fn bind_effect_results(
  headers : @syntax.EffectHeaders,
  checked : Checked,
  max_work : Int32,
) -> Result[EffectResultBindings, EffectResultBindingIssue] {
  if max_work < 0 {
    return Err({
      kind: InvalidLimits,
      command: false,
      stage_index: -1,
      effect_id: "",
      field: None,
    })
  }
  let program = match
    @parameters.complete_program(
      @parameters.operations_source(operations(checked)),
    ) {
    Some(program) => program
    None =>
      return Err({
        kind: ForeignProgram,
        command: false,
        stage_index: -1,
        effect_id: "",
        field: None,
      })
  }
  if !physical_equal(@syntax.effect_headers_owner(headers), program) {
    return Err({
      kind: ForeignProgram,
      command: false,
      stage_index: -1,
      effect_id: "",
      field: None,
    })
  }
  let count = @syntax.effect_header_count(headers)
  let first = @syntax.effect_header_at(headers, 0)
  if count > max_work {
    return Err(binding_issue(WorkLimit, first.unwrap()))
  }
  let mut remaining = max_work - count
  let members : Array[EffectResultBinding] = []
  for index in 0..<count {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    let table_input = match @syntax.effect_header_source_table_input(header) {
      None => None
      Some(name) => {
        if @syntax.effect_header_kind(header) != "store" ||
          @syntax.effect_header_source_result(header) is Some(_) {
          return Err(binding_issue(UnsupportedTableInput, header))
        }
        guard stage_table_inputs_at(
            checked,
            @syntax.effect_header_stage(header),
          )
          is Some(inputs) &&
          @results.lookup_table_input(inputs, name) is Some(input) else {
          return Err(binding_issue(MissingTableInput, header))
        }
        Some(input)
      }
    }
    let fields : Array[EffectResultFieldBinding] = []
    let result = match @syntax.effect_header_source_result(header) {
      None => None
      Some(name) => {
        let stage = match
          stage_at(checked, @syntax.effect_header_stage(header)) {
          Some(value) => value
          None => return Err(binding_issue(MissingResult, header))
        }
        match @results.lookup(stage, name) {
          Some(value) => Some(value)
          None => return Err(binding_issue(MissingResult, header))
        }
      }
    }
    if result is Some(definition) {
      let body = @decode.open_object(@syntax.effect_header_body(header)).unwrap()
      let kind = @syntax.effect_header_kind(header)
      let tuple = if kind == "upsert" {
        @decode.lookup(body, "key_tuple")
      } else {
        @decode.lookup(body, "match_tuple")
      }
      if tuple is Some(tuple) {
        let count = @decode.array_length(tuple).unwrap()
        remaining = match binding_charge(header, remaining, count) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        for index in 0..<count {
          let pair = @decode.open_object(
            @decode.element_at(tuple, index).unwrap(),
          ).unwrap()
          let target = @decode.text(
            @decode.lookup(pair, "target_field").unwrap(),
          ).unwrap()
          let name = @decode.text(@decode.lookup(pair, "result_field").unwrap()).unwrap()
          match binding_field(header, definition, name) {
            Ok(field) =>
              fields.push({ role: EffectTupleSelector(target), field, })
            Err(issue) => return Err(issue)
          }
        }
      }
      let mut direct : @decode.Cursor? = None
      let mut direct_role = EffectSelector
      if kind == "update" || kind == "delete" {
        if @decode.lookup(body, "id") is Some(value) {
          direct = Some(value)
        } else if @decode.lookup(body, "match") is Some(value) {
          let match_body = @decode.open_object(value).unwrap()
          direct = @decode.lookup(match_body, "result_field")
        }
      } else if kind == "upsert" {
        direct = @decode.lookup(body, "key")
        direct_role = EffectUpsertKey
      } else if kind == "command" {
        let target = @decode.lookup(body, "target").unwrap()
        direct = @decode.lookup(@decode.open_object(target).unwrap(), "field")
        direct_role = EffectCommandTarget
        if @syntax.effect_header_published_command_target(header)
          is Some((_, identifier)) {
          if identifier is Some(_) {
            let publication = @decode.lookup(
              @decode.open_object(target).unwrap(),
              "published_command",
            ).unwrap()
            direct = @decode.lookup(
              @decode.open_object(publication).unwrap(),
              "identifier_field",
            )
            direct_role = EffectCommandIdentifier
          }
        }
      }
      if direct is Some(cursor) {
        remaining = match binding_charge(header, remaining, 1) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let name = @decode.text(cursor).unwrap()
        match binding_field(header, definition, name) {
          Ok(field) => {
            if direct_role == EffectCommandTarget &&
              @contract.nonnull_resource_ref_kind(@schema.field_contract(field))
              is None {
              return Err(
                binding_issue(InvalidCommandTarget, header, field=Some(name)),
              )
            }
            if direct_role == EffectCommandIdentifier &&
              @schema.field_presence(field) != @schema.Required {
              return Err(
                binding_issue(
                  InvalidCommandIdentifier,
                  header,
                  field=Some(name),
                ),
              )
            }
            fields.push({ role: direct_role, field, })
          }
          Err(issue) => return Err(issue)
        }
      }
      if @syntax.effect_header_command_input_key(header) is Some(name) {
        remaining = match binding_charge(header, remaining, 1) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let field = match binding_field(header, definition, name) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let contract = @schema.field_contract(field)
        if @schema.field_presence(field) != @schema.Required ||
          contract.nullable ||
          !@contract.key_comparable(contract, contract) {
          return Err(
            binding_issue(InvalidCommandInputKey, header, field=Some(name)),
          )
        }
        fields.push({ role: EffectCommandInputKey, field, })
      }
      let values = if kind == "command" {
        @decode.lookup(body, "input")
      } else if kind == "update" || kind == "upsert" {
        @decode.lookup(body, "set")
      } else if kind == "create" {
        @syntax.effect_header_create_values(header)
      } else {
        None
      }
      if values is Some(map) {
        let n = @decode.object_length(map).unwrap()
        remaining = match binding_charge(header, remaining, n) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        for i in 0..<n {
          let (target, value) = @decode.field_at(map, i).unwrap()
          let wrapper = @decode.open_object(value).unwrap()
          if @decode.lookup(wrapper, "field") is Some(field) {
            let name = @decode.text(field).unwrap()
            match binding_field(header, definition, name) {
              Ok(field) => fields.push({ role: EffectValue(target), field, })
              Err(issue) => return Err(issue)
            }
          }
        }
      }
    }
    members.push({ header, result, table_input, fields, })
  }
  Ok({ owner: checked, headers, members, work: max_work - remaining, })
}
