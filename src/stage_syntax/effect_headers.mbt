///|
#derive(Eq, Debug)
pub(all) enum EffectHeaderIssueKind {
  InvalidLimits
  BudgetExceeded
  InvalidDeclaration
  InvalidKind
  InvalidBody
  InvalidSourceResult
  InvalidFailurePolicy
  InvalidMaxItems
}

///|
pub struct EffectHeaderIssue {
  kind : EffectHeaderIssueKind
  source : @wire.Cursor
}

///|
pub fn effect_header_issue_kind(
  issue : EffectHeaderIssue,
) -> EffectHeaderIssueKind {
  issue.kind
}

///|
pub fn effect_header_issue_source(issue : EffectHeaderIssue) -> @wire.Cursor {
  issue.source
}

///|
pub struct EffectHeader {
  stage_index : Int32
  effect_id : String
  kind : String
  source_result : String?
  source_table_input : String?
  contract_ref : String
  failure_policy : String
  body : @wire.Cursor
  published_store : (String, String)?
  published_command : (String, String?)?
  command_input_key : String?
}

///|
pub fn effect_header_stage(value : EffectHeader) -> Int32 {
  value.stage_index
}

///|
pub fn effect_header_id(value : EffectHeader) -> String {
  value.effect_id
}

///|
pub fn effect_header_kind(value : EffectHeader) -> String {
  value.kind
}

///|
pub fn effect_header_source_result(value : EffectHeader) -> String? {
  value.source_result
}

///|
/// Private Table input names never resolve through the ordinary Result map.
pub fn effect_header_source_table_input(value : EffectHeader) -> String? {
  value.source_table_input
}

///|
pub fn effect_header_contract_ref(value : EffectHeader) -> String {
  value.contract_ref
}

///|
pub fn effect_header_failure_policy(value : EffectHeader) -> String {
  value.failure_policy
}

///|
pub fn effect_header_body(value : EffectHeader) -> @wire.Cursor {
  value.body
}

///|
/// Original per-row target values only. Mapping, captured-input admission and
/// execution remain with the existing Effect owners; absence is legacy create.
pub fn effect_header_create_values(value : EffectHeader) -> @wire.Cursor? {
  if value.kind != "create" {
    None
  } else {
    @wire.lookup(@wire.open_object(value.body).unwrap(), "values")
  }
}

///|
/// Structural references only. The existing Environment owner must resolve the
/// original Mapping/Command pair; this does not issue a target or permission.
pub fn effect_header_published_store_target(
  value : EffectHeader,
) -> (String, String)? {
  value.published_store
}

///|
/// Fixed installation or declared identifier selection data. The original
/// Command and installed issuer must still bind the same occurrence.
pub fn effect_header_published_command_target(
  value : EffectHeader,
) -> (String, String?)? {
  value.published_command
}

///|
/// Original input-row correspondence only, separate from target selection and
/// mutation identity. The input owner still validates the complete key scope.
pub fn effect_header_command_input_key(value : EffectHeader) -> String? {
  value.command_input_key
}

///|
/// Authored Table intent and the fixed selected write binding remain in the
/// same checked Effect body. This reference is not a dispatch permission.
pub fn effect_header_table_write(value : EffectHeader) -> @wire.Cursor? {
  if value.kind != "store" {
    return None
  }
  @wire.lookup(@wire.open_object(value.body).unwrap(), "table_write")
}

///|
fn header_table_cid(source : @wire.Cursor) -> Unit raise EffectHeaderStop {
  let value = header_text(source)
  if value.length() != 71 || !value.has_prefix("sha256:") {
    header_fail(source, InvalidBody)
  }
  for index in 7..<value.length() {
    let c = value[index]
    if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) {
      header_fail(source, InvalidBody)
    }
  }
}

///|
fn header_table_write(
  source : @wire.Cursor,
  budget : HeaderBudget,
) -> Unit raise EffectHeaderStop {
  header_spend(budget, 6, source)
  let body = header_object(source, [
    "intent", "action", "expected_table", "mapping_cid", "capability_cid", "installation_binding_cid",
  ])
  let intent = header_text(header_required(body, "intent", source))
  let action = header_text(header_required(body, "action", source))
  if !["create", "create_or_replace"].contains(intent) ||
    !["create", "replace"].contains(action) ||
    (intent == "create" && action != "create") {
    header_fail(source, InvalidBody)
  }
  for name in ["mapping_cid", "capability_cid", "installation_binding_cid"] {
    header_table_cid(header_required(body, name, source))
  }
  let expected = header_required(body, "expected_table", source)
  if action == "create" {
    if !(@wire.view(expected) is @wire.NullValue) {
      header_fail(expected, InvalidBody)
    }
  } else {
    header_spend(budget, 2, expected)
    let expected_body = header_object(expected, ["table_uuid", "generation_cid"])
    let uuid = header_text(
      header_required(expected_body, "table_uuid", expected),
    )
    if uuid.length() != 36 {
      header_fail(expected, InvalidBody)
    }
    for index in 0..<uuid.length() {
      let c = uuid[index]
      if [8, 13, 18, 23].contains(index) {
        if c != '-' {
          header_fail(expected, InvalidBody)
        }
      } else if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) {
        header_fail(expected, InvalidBody)
      }
    }
    header_table_cid(header_required(expected_body, "generation_cid", expected))
  }
}

///|
pub struct EffectHeaders {
  owner : Program
  members : Array[EffectHeader]
  work : Int32
}

///|
pub fn effect_header_count(value : EffectHeaders) -> Int32 {
  value.members.length()
}

///|
pub fn effect_header_at(value : EffectHeaders, index : Int32) -> EffectHeader? {
  value.members.get(index)
}

///|
pub fn effect_headers_owner(value : EffectHeaders) -> Program {
  value.owner
}

///|
pub fn effect_headers_work(value : EffectHeaders) -> Int32 {
  value.work
}

///|
priv suberror EffectHeaderStop {
  EffectHeaderStop(EffectHeaderIssue)
}

///|
priv struct HeaderBudget {
  mut remaining : Int32
}

///|
fn[T] header_fail(
  source : @wire.Cursor,
  kind : EffectHeaderIssueKind,
) -> T raise EffectHeaderStop {
  raise EffectHeaderStop({ kind, source, })
}

///|
fn header_spend(
  budget : HeaderBudget,
  count : Int32,
  source : @wire.Cursor,
) -> Unit raise EffectHeaderStop {
  if count > budget.remaining {
    header_fail(source, BudgetExceeded)
  }
  budget.remaining -= count
}

///|
fn header_object(
  source : @wire.Cursor,
  fields : Array[String],
) -> @wire.ObjectView raise EffectHeaderStop {
  match @wire.closed_object(source, fields) {
    Ok(value) => value
    Err(_) => header_fail(source, InvalidBody)
  }
}

///|
fn header_required(
  object : @wire.ObjectView,
  name : String,
  source : @wire.Cursor,
) -> @wire.Cursor raise EffectHeaderStop {
  match @wire.lookup(object, name) {
    Some(value) => value
    None => header_fail(source, InvalidBody)
  }
}

///|
fn header_text(source : @wire.Cursor) -> String raise EffectHeaderStop {
  match @wire.text(source) {
    Ok(text) =>
      if text.is_empty() {
        header_fail(source, InvalidBody)
      } else {
        text
      }
    Err(_) => header_fail(source, InvalidBody)
  }
}

///|
fn header_from(
  body : @wire.ObjectView,
  stage : Stage,
  required : Bool,
  source : @wire.Cursor,
  allow_table_input~ : Bool = false,
) -> String? raise EffectHeaderStop {
  match @wire.lookup(body, "from") {
    None =>
      if required {
        header_fail(source, InvalidSourceResult)
      } else {
        None
      }
    Some(from) => {
      if allow_table_input &&
        @wire.open_object(from) is Ok(reference) &&
        @wire.lookup(reference, "table_input") is Some(_) {
        // Store alone can structurally name this private port. Semantic Table
        // capability, capture and execution are not granted by this header.
        let reference = header_object(from, ["table_input"])
        let input = header_text(header_required(reference, "table_input", from))
        if !stage.table_input_index.contains(input) {
          header_fail(from, InvalidSourceResult)
        }
        return None
      }
      let reference = header_object(from, ["result"])
      let result = header_text(header_required(reference, "result", from))
      if !stage.result_index.contains(result) {
        header_fail(from, InvalidSourceResult)
      }
      Some(result)
    }
  }
}

///|
fn header_object_shape(source : @wire.Cursor) -> Unit raise EffectHeaderStop {
  match @wire.object_length(source) {
    Some(_) => ()
    _ => header_fail(source, InvalidBody)
  }
}

///|
fn header_nonempty_array(source : @wire.Cursor) -> Unit raise EffectHeaderStop {
  match @wire.array_length(source) {
    Some(n) if n > 0 => ()
    _ => header_fail(source, InvalidBody)
  }
}

///|
fn header_positive_guard(source : @wire.Cursor) -> Unit raise EffectHeaderStop {
  match @wire.safe_integer(source) {
    Ok(value) if value > 0L => return
    _ => ()
  }
  if @wire.object_length(source) != Some(1) {
    header_fail(source, InvalidMaxItems)
  }
  let parameter = match @wire.closed_object(source, ["$param"]) {
    Ok(value) => value
    Err(_) => header_fail(source, InvalidMaxItems)
  }
  match @wire.lookup(parameter, "$param") {
    Some(value) =>
      match @wire.text(value) {
        Ok(name) if !name.is_empty() => ()
        _ => header_fail(value, InvalidMaxItems)
      }
    None => header_fail(source, InvalidMaxItems)
  }
}

///|
fn header_metadata(
  outer : @wire.ObjectView,
  budget : HeaderBudget,
) -> Unit raise EffectHeaderStop {
  match @wire.lookup(outer, "meta") {
    None => ()
    Some(node) => {
      let count = match @wire.object_length(node) {
        Some(n) if n > 0 => n
        _ => header_fail(node, InvalidDeclaration)
      }
      header_spend(budget, count, node)
      for i in 0..<count {
        let (key, value) = @wire.field_at(node, i).unwrap()
        if key.has_prefix("actql_") {
          header_fail(value, InvalidDeclaration)
        }
      }
    }
  }
}

///|
fn header_value_map(
  source : @wire.Cursor,
  nonempty : Bool,
  allow_field : Bool,
  budget : HeaderBudget,
) -> Unit raise EffectHeaderStop {
  let count = match @wire.object_length(source) {
    Some(n) if !nonempty || n > 0 => n
    _ => header_fail(source, InvalidBody)
  }
  header_spend(budget, count, source)
  for i in 0..<count {
    let (name, value) = @wire.field_at(source, i).unwrap()
    if name.is_empty() {
      header_fail(value, InvalidBody)
    }
    let wrapper = header_object(value, ["literal", "field"])
    let literal = @wire.lookup(wrapper, "literal")
    let field = @wire.lookup(wrapper, "field")
    if (literal is Some(_)) == (field is Some(_)) {
      header_fail(value, InvalidBody)
    }
    if field is Some(field_source) {
      if !allow_field {
        header_fail(field_source, InvalidSourceResult)
      }
      ignore(header_text(field_source))
    }
  }
}

///|
fn header_tuple_selector(
  source : @wire.Cursor,
  budget : HeaderBudget,
) -> Unit raise EffectHeaderStop {
  guard @wire.array_length(source) is Some(count) && count >= 2 else {
    header_fail(source, InvalidBody)
  }
  header_spend(budget, count, source)
  let targets : Map[String, Bool] = Map([])
  for index in 0..<count {
    let component = @wire.element_at(source, index).unwrap()
    let pair = header_object(component, ["target_field", "result_field"])
    let target = header_text(header_required(pair, "target_field", component))
    let result = header_text(header_required(pair, "result_field", component))
    header_spend(budget, target.length(), component)
    header_spend(budget, result.length(), component)
    if targets.contains(target) {
      header_fail(component, InvalidBody)
    }
    targets[target] = true
  }
}

///|
fn header_selector(
  body : @wire.ObjectView,
  stage : Stage,
  source : @wire.Cursor,
  budget : HeaderBudget,
) -> String? raise EffectHeaderStop {
  let mut selector : String? = None
  for key in ["id", "match", "ids", "external_id", "where", "match_tuple"] {
    if @wire.lookup(body, key) is Some(_) {
      if selector is Some(_) {
        header_fail(source, InvalidBody)
      }
      selector = Some(key)
    }
  }
  let selected = match selector {
    Some(value) => value
    None => header_fail(source, InvalidBody)
  }
  match selected {
    "id" => ignore(header_text(@wire.lookup(body, "id").unwrap()))
    "match" => {
      let node = @wire.lookup(body, "match").unwrap()
      let pair = header_object(node, ["target_field", "result_field"])
      ignore(header_text(header_required(pair, "target_field", node)))
      ignore(header_text(header_required(pair, "result_field", node)))
    }
    "match_tuple" =>
      header_tuple_selector(@wire.lookup(body, "match_tuple").unwrap(), budget)
    "ids" => header_nonempty_array(@wire.lookup(body, "ids").unwrap())
    "external_id" => {
      let node = @wire.lookup(body, "external_id").unwrap()
      let pair = header_object(node, ["field", "value"])
      ignore(header_text(header_required(pair, "field", node)))
      ignore(header_required(pair, "value", node))
    }
    "where" => header_nonempty_array(@wire.lookup(body, "where").unwrap())
    _ => abort("closed selector inventory")
  }
  let correlated = selected == "id" ||
    selected == "match" ||
    selected == "match_tuple"
  let from = header_from(body, stage, correlated, source)
  if !correlated && from is Some(_) {
    header_fail(source, InvalidSourceResult)
  }
  from
}

///|
fn header_member(
  stage_index : Int32,
  stage : Stage,
  effect_id : String,
  declaration : @wire.Cursor,
  budget : HeaderBudget,
) -> EffectHeader raise EffectHeaderStop {
  let outer = match
    @wire.closed_object(declaration, [
      "meta", "create", "update", "upsert", "delete", "command", "store",
    ]) {
    Ok(value) => value
    Err(_) => header_fail(declaration, InvalidDeclaration)
  }
  header_metadata(outer, budget)
  let mut kind : String? = None
  for candidate in ["create", "update", "upsert", "delete", "command", "store"] {
    if @wire.lookup(outer, candidate) is Some(_) {
      if kind is Some(_) {
        header_fail(declaration, InvalidKind)
      }
      kind = Some(candidate)
    }
  }
  let selected = match kind {
    Some(value) => value
    None => header_fail(declaration, InvalidKind)
  }
  let source = @wire.lookup(outer, selected).unwrap()
  let fields = match selected {
    "create" =>
      [
        "target", "mapping", "from", "payload", "values", "max_items", "on_item_failure",
      ]
    "update" =>
      [
        "target", "mapping", "from", "id", "match", "ids", "external_id", "where",
        "match_tuple", "set", "max_items", "on_item_failure",
      ]
    "upsert" =>
      [
        "target", "mapping", "from", "key", "key_tuple", "set", "max_items", "on_item_failure",
      ]
    "delete" =>
      [
        "target", "mapping", "from", "id", "match", "ids", "external_id", "where",
        "match_tuple", "max_items", "on_item_failure",
      ]
    "store" =>
      [
        "target", "mapping", "from", "table_write", "max_items", "on_item_failure",
      ]
    "command" =>
      [
        "from", "target", "contract", "input", "input_key", "max_items", "on_item_failure",
      ]
    _ => abort("closed effect kind")
  }
  let body = header_object(source, fields)
  if selected == "store" &&
    @wire.lookup(body, "table_write") is Some(table_write) {
    header_table_write(table_write, budget)
  }
  let contract_source = header_required(
    body,
    if selected == "command" {
      "contract"
    } else {
      "mapping"
    },
    source,
  )
  let contract_ref = header_text(contract_source)
  let valid_ref = if selected == "command" {
    @contract_ref.valid_command_ref(contract_ref)
  } else {
    @contract_ref.valid_mapping_ref(contract_ref)
  }
  if !valid_ref {
    header_fail(contract_source, InvalidBody)
  }
  let mut published_command : (String, String?)? = None
  let published_store = if selected == "command" {
    let target = header_required(body, "target", source)
    let view = header_object(target, [
      "field", "published_store", "published_command",
    ])
    let publication = match @wire.lookup(view, "published_store") {
      Some(publication) => {
        ignore(header_object(target, ["published_store"]))
        let selector = header_object(publication, ["target_ref", "mapping_ref"])
        let target_ref = header_text(
          header_required(selector, "target_ref", publication),
        )
        let mapping_ref = header_text(
          header_required(selector, "mapping_ref", publication),
        )
        if !target_ref.has_prefix("connector://") ||
          !@contract_ref.valid_mapping_ref(mapping_ref) {
          header_fail(publication, InvalidBody)
        }
        Some((target_ref, mapping_ref))
      }
      None => {
        match @wire.lookup(view, "published_command") {
          Some(publication) => {
            ignore(header_object(target, ["published_command"]))
            let selector = header_object(publication, [
              "target_ref", "identifier_field",
            ])
            let target_ref = header_text(
              header_required(selector, "target_ref", publication),
            )
            if !target_ref.has_prefix("connector://") {
              header_fail(publication, InvalidBody)
            }
            let identifier = match @wire.lookup(selector, "identifier_field") {
              None => None
              Some(value) => Some(header_text(value))
            }
            published_command = Some((target_ref, identifier))
          }
          None => {
            ignore(header_object(target, ["field"]))
            ignore(header_text(header_required(view, "field", target)))
          }
        }
        None
      }
    }
    ignore(header_required(body, "input", source))
    publication
  } else {
    ignore(header_text(header_required(body, "target", source)))
    None
  }
  let failure_policy = match @wire.lookup(body, "on_item_failure") {
    None => "halt"
    Some(policy) => {
      if @wire.text(policy) != Ok("continue") {
        header_fail(policy, InvalidFailurePolicy)
      }
      "continue"
    }
  }
  if @wire.lookup(body, "max_items") is Some(max_items) {
    header_positive_guard(max_items)
  }
  let from = match selected {
    "create" => {
      let value = header_from(body, stage, false, source)
      let payload = @wire.lookup(body, "payload")
      if (value is Some(_)) == (payload is Some(_)) {
        header_fail(source, InvalidSourceResult)
      }
      if payload is Some(node) {
        header_object_shape(node)
      }
      if @wire.lookup(body, "values") is Some(values) {
        if value is None {
          header_fail(values, InvalidSourceResult)
        }
        // Empty maps are structural input; original Mapping requirements,
        // rather than UPDATE's nonempty SET rule, decide their admissibility.
        header_value_map(values, false, true, budget)
      }
      value
    }
    "update" | "delete" => header_selector(body, stage, source, budget)
    "store" => header_from(body, stage, true, source, allow_table_input=true)
    "upsert" | "command" => header_from(body, stage, true, source)
    _ => abort("closed effect kind")
  }
  if selected == "update" || selected == "upsert" {
    header_value_map(
      header_required(body, "set", source),
      true,
      from is Some(_),
      budget,
    )
  }
  if selected == "command" {
    header_value_map(
      header_required(body, "input", source),
      false,
      true,
      budget,
    )
  }
  let command_input_key = if selected == "command" {
    match @wire.lookup(body, "input_key") {
      None => None
      Some(value) => Some(header_text(value))
    }
  } else {
    None
  }
  if selected == "upsert" {
    match (@wire.lookup(body, "key"), @wire.lookup(body, "key_tuple")) {
      (Some(key), None) => ignore(header_text(key))
      (None, Some(tuple)) => header_tuple_selector(tuple, budget)
      _ => header_fail(source, InvalidBody)
    }
  }
  {
    stage_index,
    effect_id,
    kind: selected,
    source_result: from,
    source_table_input: if selected == "store" && from is None {
      let reference = @wire.open_object(@wire.lookup(body, "from").unwrap()).unwrap()
      Some(header_text(header_required(reference, "table_input", source)))
    } else {
      None
    },
    contract_ref,
    failure_policy,
    body: source,
    published_store,
    published_command,
    command_input_key,
  }
}

///|
/// Retain bounded structural Effect headers from the original Program. This
/// does not resolve Mapping/Command Contracts, Result field types, Preview
/// guards, current authority, or execution permission. Work counts one unit
/// per Effect, metadata field, or EffectValue field; all other reads are
/// constant-sized header checks over a separately admitted source tree.
pub fn collect_effect_headers(
  program : Program,
  max_members : Int32,
  max_work : Int32,
) -> Result[EffectHeaders, EffectHeaderIssue] {
  if max_members < 0 || max_work < 0 {
    return Err({ kind: InvalidLimits, source: program.body, })
  }
  let members : Array[EffectHeader] = []
  let budget : HeaderBudget = { remaining: max_work, }
  for stage_index in 0..<program.stages.length() {
    let stage = program.stages[stage_index]
    if stage.effects.length() > max_members - members.length() ||
      stage.effects.length() > budget.remaining {
      return Err({ kind: BudgetExceeded, source: stage.body, })
    }
    let stage_body = @wire.open_object(stage.body).unwrap()
    let effects = @wire.lookup(stage_body, "effects")
    let effect_view = effects.map(cursor => @wire.open_object(cursor).unwrap())
    for effect_id in stage.effects {
      header_spend(budget, 1, stage.body) catch {
        EffectHeaderStop(issue) => return Err(issue)
      }
      let declaration = @wire.lookup(effect_view.unwrap(), effect_id).unwrap()
      let effect = header_member(
        stage_index, stage, effect_id, declaration, budget,
      ) catch {
        EffectHeaderStop(issue) => return Err(issue)
      }
      members.push(effect)
    }
  }
  Ok({ owner: program, members, work: max_work - budget.remaining, })
}
