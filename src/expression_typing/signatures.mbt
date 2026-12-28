///|
fn type_name(c : @contract.Contract) -> String {
  @contract.contract_type_name(c)
}

///|
fn scalar_kind(name : String) -> @contract.Primitive? {
  match name {
    "string" => Some(StringType)
    "number" => Some(NumberType)
    "int64" => Some(Signed64Type)
    "boolean" => Some(BooleanType)
    "date" => Some(DateType)
    "timestamp" => Some(TimestampType)
    _ => None
  }
}

///|
fn typed(
  t : Types,
  c : @contract.Contract,
  source : @decode.Cursor,
) -> Int32 raise Stop {
  import_type(t, c, source)
}

///|
fn require_type(
  t : Types,
  nodes : Array[Node],
  id : Int32,
  expected : String,
) -> @contract.Contract raise Stop {
  let node = nodes[id]
  if node.tag == "literal" &&
    @decode.is_null(node.body) &&
    scalar_kind(expected) is Some(kind) {
    let hint = primitive(t, kind, false, node.source)
    provide(t, node.inferred, hint, node.source)
  }
  let c = resolve_type(t, node.inferred, node.source)
  if type_name(c) != expected {
    fail(node.source, TypeMismatch(expected))
  }
  c
}

///|
fn operand(
  t : Types,
  nodes : Array[Node],
  node : Node,
  index : Int32,
) -> @contract.Contract raise Stop {
  let child = nodes[node.children[index]]
  resolve_type(t, child.inferred, child.source)
}

///|
fn arguments(
  t : Types,
  nodes : Array[Node],
  node : Node,
  expected : String,
) -> Bool raise Stop {
  let mut nullable = false
  for id in node.children {
    nullable = require_type(t, nodes, id, expected).nullable || nullable
  }
  nullable
}

///|
fn immediate_null(node : Node) -> Bool {
  node.tag == "#null" || (node.tag == "literal" && @decode.is_null(node.body))
}

///|
fn immediate_number(node : Node) -> Bool {
  node.tag == "literal" && @decode.view(node.body) is NumberValue(_)
}

///|
// Only an independently typed peer supplies this comparison context. Source
// Number values remain intact; no raw numeric spelling is recovered here.
fn int64_comparison_context(
  t : Types,
  nodes : Array[Node],
  ids : Array[Int32],
) -> Unit raise Stop {
  let mut has_int64_peer = false
  for id in ids {
    spend(t.budget, nodes[id].source)
    let child = nodes[id]
    if !immediate_null(child) &&
      !immediate_number(child) &&
      resolve_type(t, child.inferred, child.source).shape is @contract.Signed64 {
      has_int64_peer = true
    }
  }
  if has_int64_peer {
    for id in ids {
      admit_int64_comparison_literal(t, nodes[id])
    }
  }
}

///|
fn admit_int64_comparison_literal(t : Types, child : Node) -> Unit raise Stop {
  spend(t.budget, child.source)
  if child.tag == "literal" && @decode.view(child.body) is NumberValue(number) {
    if @value.signed64_comparison_literal_value(number) is None {
      fail(child.source, TypeMismatch("lossless signed64 comparison literal"))
    }
    child.inferred = primitive(t, Signed64Type, false, child.source)
  }
}

///|
fn comparable_operands(
  t : Types,
  nodes : Array[Node],
  node : Node,
  ordered : Bool,
) -> Array[@contract.Contract] raise Stop {
  comparable_children(t, nodes, node.children, node.source, ordered, false)
}

///|
fn comparable_children(
  t : Types,
  nodes : Array[Node],
  ids : Array[Int32],
  source : @decode.Cursor,
  ordered : Bool,
  all_null : Bool,
) -> Array[@contract.Contract] raise Stop {
  let mut evidence : Int32? = None
  for id in ids {
    if !immediate_null(nodes[id]) {
      ignore(resolve_type(t, nodes[id].inferred, nodes[id].source))
      evidence = Some(nodes[id].inferred)
      break
    }
  }
  let hint = match evidence {
    Some(id) => id
    // An all-NULL simple CASE never matches. Its comparison-only type
    // has no bearing on the result contract.
    None =>
      if all_null {
        primitive(t, BooleanType, true, source)
      } else {
        fail(source, NullTypeUnresolved)
      }
  }
  let values : Array[@contract.Contract] = []
  for id in ids {
    let child = nodes[id]
    if immediate_null(child) {
      provide(t, child.inferred, hint, child.source)
    }
    let c = resolve_type(t, child.inferred, child.source)
    if ordered &&
      !["string", "number", "int64", "decimal", "boolean", "date", "timestamp"].contains(
        type_name(c),
      ) {
      fail(child.source, TypeMismatch("author-orderable scalar"))
    }
    if !values.is_empty() && !@contract.key_comparable(values[0], c) {
      fail(child.source, TypeMismatch("key-comparable operands"))
    }
    values.push(c)
  }
  values
}

///|
fn decimal_target(node : Node) -> @contract.Contract raise Stop {
  let p = decoded(
    @decode.safe_integer(part(node.body, "precision")),
    node.source,
  ).to_int()
  let s = decoded(@decode.safe_integer(part(node.body, "scale")), node.source).to_int()
  match @contract.decimal_contract(p, s, nullable=false) {
    Some(c) => c
    None => fail(node.source, InvalidStaticOption("decimal precision/scale"))
  }
}

///|
fn cast_target(body : @decode.Cursor) -> @contract.Contract raise Stop {
  let name = string(part(body, "type"))
  if name == "decimal" {
    let p = decoded(@decode.safe_integer(part(body, "precision")), body).to_int()
    let s = decoded(@decode.safe_integer(part(body, "scale")), body).to_int()
    match @contract.decimal_contract(p, s, nullable=false) {
      Some(c) => c
      None => fail(body, InvalidStaticOption("decimal target"))
    }
  } else {
    match scalar_kind(name) {
      Some(kind) => @contract.primitive(kind, nullable=false)
      None => fail(body, InvalidStaticOption("cast target"))
    }
  }
}

///|
priv enum SqlJsonTypeVisit {
  InspectJsonType(@contract.Contract, Int32)
  InspectJsonFields(@contract.Fields, Int32, Int32)
}

///|
fn check_sql_json_type(
  t : Types,
  contract : @contract.Contract,
  source : @decode.Cursor,
) -> Unit raise Stop {
  let pending = [InspectJsonType(contract, 0)]
  while pending.pop() is Some(task) {
    spend(t.budget, source)
    match task {
      InspectJsonType(current, depth) => {
        if depth > t.budget.limits.max_depth {
          fail(source, BudgetExceeded)
        }
        match current.shape {
          ResourceRef(..) | ContentRef(..) =>
            fail(source, TypeMismatch("JSON-serializable Value"))
          Array(item, ..) => pending.push(InspectJsonType(item, depth + 1))
          Object(fields) => pending.push(InspectJsonFields(fields, 0, depth))
          _ => ()
        }
      }
      InspectJsonFields(fields, index, depth) =>
        if @contract.field_at(fields, index) is Some(field) {
          pending.push(InspectJsonFields(fields, index + 1, depth))
          pending.push(InspectJsonType(field.contract, depth + 1))
        }
    }
  }
}

///|
fn text_time(tag : String) -> Bool {
  [
    "split_part", "utf8_truncate", "try_number", "parse_timestamp", "try_timestamp",
    "format_timestamp", "regex_match", "regex_extract", "regex_replace", "nfkc",
    "case_fold",
  ].contains(tag)
}

///|
fn regex_static_argument(tag : String, option : Node) -> Unit raise Stop {
  // Bound values and pattern-dependent checks remain PatternValidation work.
  if option.tag == "$param" {
    return
  }
  let valid = if option.tag == "literal" {
    match @decode.view(option.body) {
      NumberValue(n) =>
        tag == "regex_extract" &&
        n >= 0 &&
        @scalar.read_integer_number(n) is Some(_)
      TextValue(_) => tag == "regex_replace"
      _ => false
    }
  } else {
    false
  }
  if !valid {
    fail(
      option.source,
      InvalidStaticOption(
        if tag == "regex_extract" {
          "regex capture"
        } else {
          "regex replacement"
        },
      ),
    )
  }
}

///|
fn infer(
  t : Types,
  nodes : Array[Node],
  index : Int32,
  env : Scopes,
  pending : Array[Obligation],
  profiles : Map[String, Bool],
) -> Int32 raise Stop {
  let node = nodes[index]
  let source = node.source
  let tag = node.tag
  spend(t.budget, source)
  let values = node.children.map(id => nodes[id].inferred)
  // A logical Number already passed finite Number admission. This identity
  // keeps the authored operation, but has no String parser or text envelope.
  if tag == "try_number" {
    let (base, _) = head(t, values[0], source)
    if t.entries[base].kind is Leaf(c) && c.shape is @contract.Number {
      return primitive(t, @contract.NumberType, true, source)
    }
  }
  if tag == "try_timestamp" && node.children.length() == 1 {
    let child = nodes[node.children[0]]
    let target = @contract.primitive(@contract.TimestampType, nullable=true)
    if immediate_null(child) {
      provide(t, child.inferred, typed(t, target, source), source)
    }
    let actual = operand(t, nodes, node, 0)
    if !["string", "timestamp"].contains(type_name(actual)) {
      fail(source, TypeMismatch("timestamp conversion input"))
    }
    return typed(t, target, source)
  }
  if text_time(tag) {
    if tag == "regex_extract" || tag == "regex_replace" {
      if node.children.get(2) is Some(option) {
        regex_static_argument(tag, nodes[option])
      }
    }
    profiles["actql-text-time/0.1"] = true
    pending.push({
      node_index: index,
      kind: ProfileAdmission("actql-text-time/0.1"),
    })
    pending.push({ node_index: index, kind: HostEnvelope, })
    let mut nullable = false
    for i in 0..<node.children.length() {
      let expected = if i == 0 {
        if tag == "format_timestamp" {
          "timestamp"
        } else {
          "string"
        }
      } else if (tag == "split_part" && i == 2) ||
        tag == "utf8_truncate" ||
        (tag == "regex_extract" && i == 2) {
        "number"
      } else {
        "string"
      }
      nullable = require_type(t, nodes, node.children[i], expected).nullable ||
        nullable
    }
    if [
        "parse_timestamp", "try_timestamp", "format_timestamp", "regex_match", "regex_extract",
        "regex_replace",
      ].contains(tag) {
      pending.push({ node_index: index, kind: PatternValidation(tag), })
    }
    if tag.has_prefix("regex_") {
      let obj = decoded(@decode.open_object(node.body), source)
      if @decode.lookup(obj, "flags") is Some(flags) {
        let flags = string(flags)
        charge(t.budget, source, flags)
        let mut m = false
        let mut s = false
        for ch in flags {
          if ch == 'm' && !m {
            m = true
          } else if ch == 's' && !s {
            s = true
          } else {
            fail(source, InvalidStaticOption("regex flags"))
          }
        }
      }
    }
    let result = match tag {
      "try_number" => @contract.NumberType
      "parse_timestamp" | "try_timestamp" => TimestampType
      "regex_match" => BooleanType
      _ => StringType
    }
    return primitive(
      t,
      result,
      nullable || ["try_number", "try_timestamp", "regex_extract"].contains(tag),
      source,
    )
  }
  match tag {
    "sha256" => {
      let input = nodes[node.children[0]]
      if immediate_null(input) {
        let hint = primitive(t, StringType, false, input.source)
        provide(t, input.inferred, hint, input.source)
      }
      let contract = resolve_type(t, input.inferred, input.source)
      match contract.shape {
        Text(_) | Bytes => ()
        _ => fail(input.source, TypeMismatch("String or Bytes"))
      }
      primitive(t, BytesType, contract.nullable, source)
    }
    "farm_fingerprint" => {
      let nullable = arguments(t, nodes, node, "string")
      primitive(t, Signed64Type, nullable, source)
    }
    "make_date" => {
      let nullable = arguments(t, nodes, node, "int64")
      primitive(t, DateType, nullable, source)
    }
    "json_value" => {
      let input = nodes[node.children[0]]
      if immediate_null(input) {
        let hint = primitive(t, StringType, false, input.source)
        provide(t, input.inferred, hint, input.source)
      }
      match resolve_type(t, input.inferred, input.source).shape {
        Json | Text(_) => ()
        _ => fail(input.source, TypeMismatch("String or Json"))
      }
      if node.children.get(1) is Some(path) {
        ignore(require_type(t, nodes, path, "string"))
      }
      primitive(t, StringType, true, source)
    }
    "to_json_string" => {
      let input = nodes[node.children[0]]
      if immediate_null(input) {
        let hint = primitive(t, JsonType, false, input.source)
        provide(t, input.inferred, hint, input.source)
      }
      check_sql_json_type(
        t,
        resolve_type(t, input.inferred, input.source),
        input.source,
      )
      let nullable = match node.children.get(1) {
        Some(pretty) => require_type(t, nodes, pretty, "boolean").nullable
        None => false
      }
      primitive(t, StringType, nullable, source)
    }
    "format_strings" => {
      let nullable = arguments(t, nodes, node, "string")
      primitive(t, StringType, nullable, source)
    }
    "array_to_string" => {
      let item = primitive(t, StringType, false, source)
      let hint = put(t, Sequence(item, None), false, source)
      provide(t, values[0], hint, source)
      let (base, nullable) = head(t, values[0], source)
      guard t.entries[base].kind is Sequence(actual_item, _) &&
        type_name(resolve_type(t, actual_item, source)) == "string" else {
        fail(source, TypeMismatch("array of strings"))
      }
      let mut result_nullable = nullable
      for i in 1..<node.children.length() {
        let checked = require_type(t, nodes, node.children[i], "string")
        result_nullable = result_nullable || checked.nullable
      }
      primitive(t, StringType, result_nullable, source)
    }
    "array_concat" => {
      let mut maximum = Some(0L)
      for value in values {
        let (base, _) = head(t, value, source)
        match t.entries[base].kind {
          Hole => ()
          Sequence(_, maximum_operand) =>
            maximum = match (maximum, maximum_operand) {
              (Some(left), Some(right)) if left <= 9007199254740991L - right =>
                Some(left + right)
              _ => None
            }
          _ => fail(source, TypeMismatch("typed array operand"))
        }
      }
      let (base, nullable) = head(t, peers(t, values, source), source)
      guard t.entries[base].kind is Sequence(item, _) else {
        fail(source, TypeMismatch("typed array operand"))
      }
      put(t, Sequence(item, maximum), nullable, source)
    }
    "generate_array" => {
      let nullable = arguments(t, nodes, node, "int64")
      fn literal_argument(id : Int32) -> Int64? raise Stop {
        let child = nodes[id]
        if child.tag == "typed_literal" {
          let spelling = string(part(child.body, "value"))
          spend(t.budget, child.source, amount=spelling.length())
          @scalar.read_decimal_int64(spelling).to_option()
        } else {
          None
        }
      }
      let maximum = match
        (
          literal_argument(node.children[0]),
          literal_argument(node.children[1]),
          match node.children.get(2) {
            Some(step) => literal_argument(step)
            None => Some(1L)
          },
        ) {
        (Some(start), Some(end), Some(step)) =>
          @value.signed64_progression_count(start, end, step)
        _ => None
      }
      let item = @contract.primitive(Signed64Type, nullable=false)
      let max_items = maximum.map(count => count.to_int64())
      typed(
        t,
        @contract.array_contract(item, nullable~, max_items~).unwrap(),
        source,
      )
    }
    "split" => {
      let input = require_type(t, nodes, node.children[0], "string")
      let mut nullable = input.nullable
      if node.children.get(1) is Some(delimiter) {
        nullable = require_type(t, nodes, delimiter, "string").nullable ||
          nullable
      }
      guard input.shape is @contract.Text(limits) else {
        fail(source, TypeMismatch("string"))
      }
      // Parts are contiguous scalar sequences of the input and may be empty.
      // Even an empty input has one part. A nonempty delimiter can add a final
      // empty part; never carry an input minimum into an element contract.
      let maximum = match (limits.max_codepoints, limits.max_utf8_bytes) {
        (Some(a), Some(b)) => Some(a.min(b))
        (Some(a), None) | (None, Some(a)) => Some(a)
        (None, None) => None
      }
      let max_items = match maximum {
        Some(n) if n < 9007199254740991L => Some(n + 1L)
        _ => None
      }
      let item = @contract.string_contract(
        nullable=false,
        max_codepoints=limits.max_codepoints,
        max_utf8_bytes=limits.max_utf8_bytes,
      ).unwrap()
      typed(
        t,
        @contract.array_contract(item, nullable~, max_items~).unwrap(),
        source,
      )
    }
    "substring" | "left" | "right" => {
      let input = require_type(t, nodes, node.children[0], "string")
      let mut nullable = input.nullable
      for i in 1..<node.children.length() {
        nullable = require_type(t, nodes, node.children[i], "number").nullable ||
          nullable
      }
      guard input.shape is @contract.Text(limits) else {
        fail(source, TypeMismatch("string"))
      }
      // A slice cannot exceed either input ceiling, but may be empty. Length
      // expressions are never evaluated or rejected during type derivation.
      typed(
        t,
        @contract.string_contract(
          nullable~,
          max_codepoints=limits.max_codepoints,
          max_utf8_bytes=limits.max_utf8_bytes,
        ).unwrap(),
        source,
      )
    }
    "reverse" => {
      let input = require_type(t, nodes, node.children[0], "string")
      guard input.shape is @contract.Text(limits) else {
        fail(source, TypeMismatch("string"))
      }
      // Reordering preserves length bounds, but not an original enumeration.
      typed(
        t,
        @contract.string_contract(
          nullable=input.nullable,
          min_length=limits.min_length,
          max_codepoints=limits.max_codepoints,
          max_utf8_bytes=limits.max_utf8_bytes,
        ).unwrap(),
        source,
      )
    }
    "translate" => {
      let input = require_type(t, nodes, node.children[0], "string")
      let source_set = require_type(t, nodes, node.children[1], "string")
      let target_set = require_type(t, nodes, node.children[2], "string")
      guard input.shape is @contract.Text(limits) else {
        fail(source, TypeMismatch("string"))
      }
      // One scalar maps to at most one scalar, but may expand UTF-8 bytes.
      // Deletion drops minima; no authored operand is evaluated during typing.
      typed(
        t,
        @contract.string_contract(
          nullable=input.nullable || source_set.nullable || target_set.nullable,
          max_codepoints=limits.max_codepoints,
        ).unwrap(),
        source,
      )
    }
    "instr" => {
      let mut nullable = false
      for i, child in node.children {
        nullable = require_type(
            t,
            nodes,
            child,
            if i < 2 {
              "string"
            } else {
              "number"
            },
          ).nullable ||
          nullable
      }
      primitive(t, NumberType, nullable, source)
    }
    "repeat" => {
      let input = require_type(t, nodes, node.children[0], "string")
      let count = require_type(t, nodes, node.children[1], "number")
      // A dynamic count can expand the value or make it empty. Do not infer
      // output limits by evaluating or duplicating the authored count child.
      primitive(t, StringType, input.nullable || count.nullable, source)
    }
    "lpad" | "rpad" => {
      let input = require_type(t, nodes, node.children[0], "string")
      let length = require_type(t, nodes, node.children[1], "number")
      let mut nullable = input.nullable || length.nullable
      if node.children.get(2) is Some(pattern) {
        nullable = require_type(t, nodes, pattern, "string").nullable ||
          nullable
      }
      // Runtime lengths may exceed every input bound. Do not evaluate authored
      // children, preserve a false input ceiling or invent a padding ceiling.
      primitive(t, StringType, nullable, source)
    }
    "#null" => put(t, Hole, true, source)
    "current_timestamp" => primitive(t, TimestampType, false, source)
    "current_date" => primitive(t, DateType, false, source)
    "date_literal" => {
      let text = string(node.body)
      charge(t.budget, source, text)
      let contract = @contract.primitive(DateType, nullable=false)
      guard !text.has_prefix("0000-") &&
        @value.checked_date_value(text, contract) is Some(_) else {
        fail(source, InvalidStaticOption("Gregorian DATE literal"))
      }
      typed(t, contract, source)
    }
    "typed_literal" => {
      if string(part(node.body, "type")) == "int64" {
        let contract = @contract.primitive(Signed64Type, nullable=false)
        let value = part(node.body, "value")
        let text = string(value)
        charge(t.budget, source, text)
        guard @value.admit(contract, value, {
            max_nodes: 1,
            max_depth: 1,
            max_text_bytes: t.budget.limits.max_text_bytes,
          })
          is Ok(_) else {
          fail(source, InvalidStaticOption("canonical signed64 literal"))
        }
        return typed(t, contract, source)
      }
      let text = string(part(node.body, "value"))
      let (value, nodes, _) = match
        @value.admit_json_literal(text, {
          max_nodes: t.budget.limits.max_nodes,
          max_depth: t.budget.limits.max_depth,
          max_text_bytes: t.budget.text,
        }) {
        Ok(value) => value
        Err(issue) => fail(source, InvalidJsonLiteral(issue))
      }
      charge(t.budget, source, text)
      spend(t.budget, source, amount=nodes)
      typed(t, value.contract, source)
    }
    "literal" =>
      match @decode.view(node.body) {
        NullValue => put(t, Hole, true, source)
        BoolValue(_) => primitive(t, BooleanType, false, source)
        NumberValue(_) => primitive(t, NumberType, false, source)
        TextValue(text) => {
          let bytes = t.budget.text
          charge(t.budget, source, text)
          let size = (bytes - t.budget.text).to_int64()
          typed(
            t,
            @contract.string_contract(nullable=false, max_utf8_bytes=Some(size)).unwrap(),
            source,
          )
        }
        _ => primitive(t, JsonType, false, source)
      }
    "field" | "$param" | "join_field" => {
      let (map, name) = if tag == "field" {
        (env.fields, string(node.body))
      } else if tag == "$param" {
        (env.parameters, string(node.body))
      } else {
        let side = string(part(node.body, "side"))
        let map = if side == "left" { env.left } else { env.right }
        match map {
          Some(map) => (map, string(part(node.body, "name")))
          None => fail(source, MissingJoinScope(side))
        }
      }
      charge(t.budget, source, name)
      match map.get(name) {
        Some(id) => id
        None =>
          fail(
            source,
            if tag == "$param" {
              UnknownParameter(name)
            } else {
              UnknownField(name)
            },
          )
      }
    }
    "template" => {
      let text = string(node.body)
      charge(t.budget, source, text)
      let units = text.to_array()
      let mut i = 0
      let mut nullable = false
      while i < units.length() {
        if (units[i] == '{' || units[i] == '}') &&
          i + 1 < units.length() &&
          units[i] == units[i + 1] {
          i += 2
          continue
        }
        if units[i] != '{' {
          i += 1
          continue
        }
        i += 1
        let name : Array[Char] = []
        while i < units.length() && units[i] != '}' {
          name.push(units[i])
          i += 1
        }
        i += 1
        let name = String::from_array(name)
        spend(t.budget, source)
        let id = match
          (if name.has_prefix("left.") || name.has_prefix("right.") {
            let parts = name.split(".").to_array()
            let scope = if parts[0] == "left" { env.left } else { env.right }
            match scope {
              Some(scope) => scope.get(parts[1].to_owned())
              None => fail(source, MissingJoinScope(parts[0].to_owned()))
            }
          } else {
            env.fields.get(name)
          }) {
          Some(id) => id
          None => fail(source, UnknownField(name))
        }
        let c = resolve_type(t, id, source)
        if !["string", "number", "decimal", "boolean", "date", "timestamp"].contains(
            type_name(c),
          ) {
          fail(source, TypeMismatch("printable template field"))
        }
        nullable = nullable || c.nullable
      }
      primitive(t, StringType, nullable, source)
    }
    "array" | "#in_list" => {
      if tag == "#in_list" {
        let ids = node.children.copy()
        if node.parent is Some(parent) {
          // Traversal has already checked the left operand before this list.
          ids.push(nodes[parent].children[0])
        }
        int64_comparison_context(t, nodes, ids)
      }
      put(
        t,
        Sequence(
          peers(t, node.children.map(id => nodes[id].inferred), source),
          Some(values.length().to_int64()),
        ),
        false,
        source,
      )
    }
    "empty_array" => {
      let cursor = part(node.body, "items")
      let c = item_contract(t, cursor)
      put(t, Sequence(import_type(t, c, source), Some(0L)), false, source)
    }
    "object" => {
      let fields : Array[(String, Int32)] = []
      for i in 0..<values.length() {
        fields.push((node.names[i], values[i]))
      }
      fields.sort_by((a, b) => @canonical.compare_utf16(a.0, b.0))
      put(t, Product(fields), false, source)
    }
    "if" | "case" | "coalesce" => {
      let branches : Array[Int32] = []
      if tag == "if" {
        ignore(require_type(t, nodes, node.children[0], "boolean"))
        branches.push(values[1])
        branches.push(values[2])
      } else if tag == "case" {
        let body = decoded(@decode.open_object(node.body), node.body)
        let simple = @decode.lookup(body, "operand") is Some(_)
        if simple {
          let matches = [node.children[0]]
          for i = 1; i + 1 < values.length(); i = i + 2 {
            spend(t.budget, source)
            matches.push(node.children[i])
            branches.push(values[i + 1])
          }
          int64_comparison_context(t, nodes, matches)
          ignore(comparable_children(t, nodes, matches, source, false, true))
        } else {
          for i = 0; i + 1 < values.length(); i = i + 2 {
            ignore(require_type(t, nodes, node.children[i], "boolean"))
            branches.push(values[i + 1])
          }
        }
        branches.push(values[values.length() - 1])
      } else {
        for value in values {
          branches.push(value)
        }
      }
      let common = peers(t, branches, source)
      if tag == "coalesce" {
        let mut nullable = true
        for value in branches {
          nullable = nullability(t, value, source) && nullable
        }
        refine(t, common, nullable, source)
      } else {
        common
      }
    }
    "cast" => {
      let target = cast_target(part(node.body, "target"))
      let child = nodes[node.children[0]]
      if immediate_null(child) {
        provide(t, child.inferred, typed(t, target, source), source)
      }
      let actual = operand(t, nodes, node, 0)
      let allowed = match type_name(target) {
        "string" =>
          ["string", "number", "decimal", "boolean", "date", "timestamp"]
        "number" => ["string", "number"]
        "int64" => ["string", "number", "int64", "decimal", "boolean"]
        "boolean" => ["string", "boolean"]
        "timestamp" => ["string", "timestamp"]
        "decimal" => ["string", "number", "decimal"]
        _ => []
      }
      if !allowed.contains(type_name(actual)) {
        let reason = match (actual.shape, target.shape) {
          (@contract.Signed64, @contract.Number) =>
            "INT64 cannot be cast to Number"
          (@contract.Signed64, @contract.Decimal(..)) =>
            "INT64 cannot be cast to Decimal"
          _ => "cast input"
        }
        fail(source, TypeMismatch(reason))
      }
      typed(t, @contract.with_nullability(target, actual.nullable), source)
    }
    "property" => {
      let receiver = operand(t, nodes, node, 0)
      let name = string(part(node.body, "name"))
      charge(t.budget, source, name)
      let (base, _) = head(t, values[0], source)
      match t.entries[base].kind {
        Product(fields) => {
          // Canonical sorted names permit logarithmic lookup, with no new map.
          let mut lo = 0
          let mut hi = fields.length()
          while lo < hi {
            spend(t.budget, source)
            let mid = lo + (hi - lo) / 2
            let order = @canonical.compare_utf16(fields[mid].0, name)
            if order < 0 {
              lo = mid + 1
            } else {
              hi = mid
            }
          }
          if lo == fields.length() || fields[lo].0 != name {
            fail(source, UnknownField(name))
          }
          let id = fields[lo].1
          refine(t, id, receiver.nullable || nullability(t, id, source), source)
        }
        _ => fail(source, TypeMismatch("closed object receiver"))
      }
    }
    "subscript" | "array_offset" | "array_safe_offset" => {
      ignore(operand(t, nodes, node, 0))
      ignore(require_type(t, nodes, node.children[1], "number"))
      let (base, _) = head(t, values[0], source)
      match t.entries[base].kind {
        Sequence(item, _) => refine(t, item, true, source)
        _ => fail(source, TypeMismatch("typed array receiver"))
      }
    }
    "array_length" => {
      let child = nodes[node.children[0]]
      if immediate_null(child) {
        let item = primitive(t, Signed64Type, false, child.source)
        let hint = put(t, Sequence(item, None), false, child.source)
        provide(t, child.inferred, hint, child.source)
      }
      let (base, nullable) = head(t, child.inferred, child.source)
      guard t.entries[base].kind is Sequence(item, _) else {
        fail(child.source, TypeMismatch("typed array receiver"))
      }
      let (item_base, _) = head(t, item, child.source)
      if t.entries[item_base].kind is Hole {
        // No element is read. Supply the default integer domain only for an
        // otherwise untyped empty or all-NULL array constructor.
        let hint = primitive(t, Signed64Type, false, child.source)
        provide(t, item, hint, child.source)
      }
      primitive(t, Signed64Type, nullable, source)
    }
    "unix_seconds" => {
      let value = require_type(t, nodes, node.children[0], "timestamp")
      primitive(t, Signed64Type, value.nullable, source)
    }
    "is_null" | "not_null" => {
      let child = nodes[node.children[0]]
      if immediate_null(child) {
        // Null predicates need no non-null domain; Boolean supplies only the
        // typed-null annotation required by the common execution owner.
        let hint = primitive(t, BooleanType, false, child.source)
        provide(t, child.inferred, hint, child.source)
      }
      ignore(operand(t, nodes, node, 0))
      primitive(t, BooleanType, false, source)
    }
    "not" | "and" | "or" | "is_true" | "is_false" | "is_unknown" => {
      let nullable = arguments(t, nodes, node, "boolean")
      primitive(
        t,
        BooleanType,
        nullable && ["not", "and", "or"].contains(tag),
        source,
      )
    }
    "lower"
    | "upper"
    | "trim"
    | "ltrim"
    | "rtrim"
    | "len"
    | "byte_length"
    | "unicode"
    | "concat"
    | "concat_strict"
    | "replace"
    | "contains"
    | "strpos"
    | "starts_with"
    | "ends_with"
    | "like" => {
      let nullable = arguments(t, nodes, node, "string")
      if tag == "like" {
        pending.push({ node_index: index, kind: PatternValidation("like"), })
      }
      primitive(
        t,
        if ["len", "byte_length", "unicode", "strpos"].contains(tag) {
          NumberType
        } else if ["contains", "like", "starts_with", "ends_with"].contains(tag) {
          BooleanType
        } else {
          StringType
        },
        nullable && tag != "concat",
        source,
      )
    }
    "chr" => {
      let nullable = arguments(t, nodes, node, "number")
      typed(
        t,
        @contract.string_contract(
          nullable~,
          max_codepoints=Some(1L),
          max_utf8_bytes=Some(4L),
        ).unwrap(),
        source,
      )
    }
    "sqrt"
    | "cbrt"
    | "sin"
    | "cos"
    | "tan"
    | "asin"
    | "acos"
    | "atan"
    | "sinh"
    | "cosh"
    | "tanh"
    | "asinh"
    | "acosh"
    | "atanh"
    | "pow"
    | "atan2"
    | "exp"
    | "ln"
    | "log"
    | "log10"
    | "floor"
    | "abs"
    | "sign"
    | "round"
    | "trunc"
    | "greatest"
    | "least"
    | "safe_negate"
    | "safe_div"
    | "safe_divide"
    | "safe_add"
    | "safe_subtract"
    | "safe_multiply" => {
      let nullable = arguments(t, nodes, node, "number")
      primitive(
        t,
        NumberType,
        nullable ||
        [
          "safe_div", "safe_divide", "safe_add", "safe_subtract", "safe_multiply",
        ].contains(tag),
        source,
      )
    }
    "eq"
    | "neq"
    | "lt"
    | "lte"
    | "gt"
    | "gte"
    | "between"
    | "is_distinct_from"
    | "nullif" => {
      if tag != "nullif" {
        int64_comparison_context(t, nodes, node.children)
      }
      let cs = comparable_operands(
        t,
        nodes,
        node,
        ["lt", "lte", "gt", "gte", "between"].contains(tag),
      )
      if tag == "nullif" {
        refine(t, values[0], true, source)
      } else {
        primitive(
          t,
          BooleanType,
          tag != "is_distinct_from" && cs.any(c => c.nullable),
          source,
        )
      }
    }
    "in" | "not_in" => {
      let (base, _) = head(t, values[1], source)
      let (item, max_items) = match t.entries[base].kind {
        Sequence(item, max_items) => (item, max_items)
        _ => fail(source, TypeMismatch("membership array"))
      }
      // A typed array item also supplies context to an immediate left Number.
      // Empty unresolved lists do not supply a domain of their own.
      let left = nodes[node.children[0]]
      if !immediate_null(left) {
        let (item_head, _) = head(t, item, source)
        if t.entries[item_head].kind is Leaf(c) && c.shape is @contract.Signed64 {
          admit_int64_comparison_literal(t, left)
        }
      }
      // The independently known left operand can resolve NULL list items.
      if immediate_null(left) {
        provide(t, left.inferred, item, source)
      } else {
        provide(t, item, left.inferred, source)
      }
      let lc = operand(t, nodes, node, 0)
      let ic = resolve_type(t, item, source)
      if ![
          "string", "number", "int64", "decimal", "boolean", "date", "timestamp",
        ].contains(type_name(lc)) ||
        !@contract.key_comparable(lc, ic) {
        fail(source, TypeMismatch("membership element domain"))
      }
      primitive(
        t,
        BooleanType,
        // A NULL array denotes the empty set, not an unknown comparison.
        // A proven empty set cannot produce NULL even for a nullable left.
        max_items != Some(0L) && (lc.nullable || ic.nullable),
        source,
      )
    }
    "negate" => {
      let c = operand(t, nodes, node, 0)
      if !["number", "decimal"].contains(type_name(c)) {
        fail(source, TypeMismatch("number or decimal"))
      }
      values[0]
    }
    "exact_modulo" | "integer_divide" => {
      // Only original checked exact domains participate. A Double with an
      // integral observation supplies no integer-literal provenance.
      let mut nullable = false
      let mut decimal = false
      let mut scale = 0
      for id in node.children {
        if immediate_null(nodes[id]) {
          ignore(require_type(t, nodes, id, "int64"))
        }
        let c = resolve_type(t, nodes[id].inferred, nodes[id].source)
        nullable = nullable || c.nullable
        match c.shape {
          @contract.Signed64 => ()
          @contract.Decimal(scale=s, ..) => {
            decimal = true
            scale = Int32::max(scale, s)
          }
          _ => fail(source, TypeMismatch("int64 or decimal"))
        }
      }
      if decimal {
        typed(
          t,
          @contract.decimal_contract(
            38,
            if tag == "integer_divide" {
              0
            } else {
              scale
            },
            nullable~,
          ).unwrap(),
          source,
        )
      } else {
        primitive(t, Signed64Type, nullable, source)
      }
    }
    "divide" | "modulo" => {
      let nullable = arguments(t, nodes, node, "number")
      primitive(t, NumberType, nullable, source)
    }
    "add" | "subtract" | "multiply" => {
      let cs = comparable_operands(t, nodes, node, false)
      let nullable = cs[0].nullable || cs[1].nullable
      match (cs[0].shape, cs[1].shape) {
        (@contract.Number, @contract.Number) =>
          primitive(t, NumberType, nullable, source)
        (
          @contract.Decimal(precision=p, scale=s),
          @contract.Decimal(precision=q, scale=r),
        ) => {
          let scale = if tag == "multiply" {
            s + r
          } else if s > r {
            s
          } else {
            r
          }
          let p = if tag == "multiply" {
            p + q
          } else {
            (if p - s > q - r { p - s } else { q - r }) + scale + 1
          }
          match
            @contract.decimal_contract(
              if p > 38 {
                38
              } else {
                p
              },
              scale,
              nullable~,
            ) {
            Some(c) => typed(t, c, source)
            None =>
              fail(source, TypeMismatch("representable decimal result scale"))
          }
        }
        _ => fail(source, TypeMismatch("matching numeric domains"))
      }
    }
    "try_decimal" | "quantize" | "decimal_divide" => {
      let target = decimal_target(node)
      let child = nodes[node.children[0]]
      if (tag == "try_decimal" || tag == "quantize" || tag == "decimal_divide") &&
        immediate_null(child) {
        provide(t, child.inferred, typed(t, target, source), source)
      }
      let first = operand(t, nodes, node, 0)
      if !(if tag == "try_decimal" {
          ["string", "number", "decimal"].contains(type_name(first))
        } else {
          type_name(first) == "decimal"
        }) {
        fail(source, TypeMismatch("decimal function input"))
      }
      let mut nullable = first.nullable || tag == "try_decimal"
      if tag == "decimal_divide" {
        let divisor_node = nodes[node.children[1]]
        if immediate_null(divisor_node) {
          provide(t, divisor_node.inferred, typed(t, first, source), source)
        }
        let divisor = operand(t, nodes, node, 1)
        if !["number", "decimal"].contains(type_name(divisor)) {
          fail(source, TypeMismatch("decimal or number divisor"))
        }
        nullable = nullable || divisor.nullable
      }
      typed(t, @contract.with_nullability(target, nullable), source)
    }
    "timestamp_add" | "timestamp_sub" | "date_interval_add" => {
      let date = tag == "date_interval_add"
      let value = require_type(
        t,
        nodes,
        node.children[0],
        if date {
          "date"
        } else {
          "timestamp"
        },
      )
      let amount = nodes[node.children[1]]
      // The interval's immediate canonical integer atom receives only this
      // consumer's exact int64 context. Text fields/expressions do not promote.
      if amount.tag == "literal" && @decode.view(amount.body) is TextValue(_) {
        let contract = @contract.primitive(Signed64Type, nullable=false)
        match
          @value.admit(contract, amount.body, {
            max_nodes: t.budget.limits.max_nodes,
            max_depth: t.budget.limits.max_depth,
            max_text_bytes: t.budget.text,
          }) {
          Ok(_) => amount.inferred = typed(t, contract, amount.source)
          Err(_) =>
            fail(
              amount.source,
              TypeMismatch("canonical signed64 interval integer"),
            )
        }
      }
      let amount = require_type(t, nodes, node.children[1], "int64")
      ignore(require_type(t, nodes, node.children[2], "string"))
      primitive(
        t,
        if date {
          DateType
        } else {
          TimestampType
        },
        value.nullable || amount.nullable,
        source,
      )
    }
    "date_boundary_diff" => {
      let end = require_type(t, nodes, node.children[0], "date")
      let start = require_type(t, nodes, node.children[1], "date")
      ignore(require_type(t, nodes, node.children[2], "string"))
      primitive(t, Signed64Type, end.nullable || start.nullable, source)
    }
    "date_boundary_trunc" => {
      let date = require_type(t, nodes, node.children[0], "date")
      ignore(require_type(t, nodes, node.children[1], "string"))
      primitive(t, DateType, date.nullable, source)
    }
    "extract_timestamp" => {
      let value = require_type(t, nodes, node.children[0], "timestamp")
      ignore(require_type(t, nodes, node.children[1], "string"))
      primitive(t, Signed64Type, value.nullable, source)
    }
    "timestamp_trunc" => {
      let value = require_type(t, nodes, node.children[0], "timestamp")
      ignore(require_type(t, nodes, node.children[1], "string"))
      primitive(t, TimestampType, value.nullable, source)
    }
    "timestamp_diff" => {
      let end = require_type(t, nodes, node.children[0], "timestamp")
      let start = require_type(t, nodes, node.children[1], "timestamp")
      ignore(require_type(t, nodes, node.children[2], "string"))
      primitive(t, Signed64Type, end.nullable || start.nullable, source)
    }
    "date_trunc" | "date_add" | "date_diff" => {
      let vi = if tag == "date_trunc" { 1 } else { 0 }
      let ui = if tag == "date_trunc" { 0 } else { 2 }
      if tag == "date_diff" &&
        immediate_null(nodes[node.children[0]]) &&
        !immediate_null(nodes[node.children[1]]) {
        let peer = operand(t, nodes, node, 1)
        if !["date", "timestamp"].contains(type_name(peer)) {
          fail(source, TypeMismatch("temporal peer"))
        }
        provide(t, values[0], values[1], source)
      }
      let value = operand(t, nodes, node, vi)
      let domain = type_name(value)
      if domain != "date" && domain != "timestamp" {
        fail(source, TypeMismatch("date or timestamp"))
      }
      ignore(require_type(t, nodes, node.children[ui], "string"))
      let unit = string(nodes[node.children[ui]].body)
      if domain == "date" && unit != "d" {
        fail(source, InvalidStaticOption("date unit must be d"))
      }
      if tag == "date_trunc" {
        values[vi]
      } else {
        let other = require_type(
          t,
          nodes,
          node.children[1],
          if tag == "date_add" {
            "number"
          } else {
            domain
          },
        )
        let nullable = value.nullable || other.nullable
        if tag == "date_diff" {
          primitive(t, NumberType, nullable, source)
        } else {
          refine(t, values[0], nullable, source)
        }
      }
    }
    "vector_score" | "vector_concat" => {
      profiles["actql-veca/0.1"] = true
      pending.push({
        node_index: index,
        kind: ProfileAdmission("actql-veca/0.1"),
      })
      let mut nullable = false
      let mut dimensions = 0.0
      let mut dimension_sum = @bigint.BigInt::from_int(0)
      if tag == "vector_score" {
        for i in 0..<2 {
          if immediate_null(nodes[node.children[i]]) &&
            !immediate_null(nodes[node.children[1 - i]]) {
            let peer = operand(t, nodes, node, 1 - i)
            if type_name(peer) != "vector" {
              fail(source, TypeMismatch("vector peer"))
            }
            provide(t, values[i], values[1 - i], source)
          }
        }
      }
      for i in 0..<values.length() {
        let c = operand(t, nodes, node, i)
        nullable = nullable || c.nullable
        let d = match c.shape {
          @contract.Vector(dimensions~) => dimensions
          _ => fail(source, TypeMismatch("typed vector"))
        }
        if tag == "vector_score" {
          if i > 0 && d != dimensions {
            fail(source, TypeMismatch("equal vector dimensions"))
          }
          dimensions = d
        } else {
          dimension_sum = dimension_sum + exact_dimension(d)
        }
      }
      if tag == "vector_score" {
        primitive(t, NumberType, nullable, source)
      } else {
        let width = dimension_sum.bit_length()
        if width > 1024 || (width > 53 && dimension_sum.ctz() < width - 53) {
          fail(source, TypeMismatch("exact representable dimension sum"))
        }
        // Construct the final binary64 only after exact integer accumulation.
        // Prefix sums need not be representable, so argument order is irrelevant.
        let significand = if width > 53 {
          (dimension_sum >> (width - 53)).to_uint64()
        } else {
          dimension_sum.to_uint64() << (53 - width)
        }
        dimensions = (((width + 1022).to_uint64() << 52) |
        (significand & 0x000fffffffffffffUL)).reinterpret_as_double()
        typed(
          t,
          @contract.vector_contract(dimensions, nullable~).unwrap(),
          source,
        )
      }
    }
    _ => fail(source, TypeMismatch("known admitted expression"))
  }
}

///|
// The admitted dimension is a positive finite integer. Decode its significand
// and exponent without decimal conversion or any floating-point addition.
// Each input has at most 1024 bits; the sum grows only logarithmically with
// the already-budgeted number of operands.
fn exact_dimension(value : Double) -> @bigint.BigInt {
  let bits = value.reinterpret_as_uint64()
  let shift = ((bits >> 52) & 0x7ffUL).to_int() - 1023 - 52
  let significand = @bigint.BigInt::from_uint64(
    (bits & 0x000fffffffffffffUL) | 0x0010000000000000UL,
  )
  if shift >= 0 {
    significand << shift
  } else {
    significand >> -shift
  }
}

///|
// Account for both the preflight scan and the existing author reader. JSON
// node/key counts conservatively dominate contract-reader node/text work.
fn item_contract(
  t : Types,
  source : @decode.Cursor,
) -> @contract.Contract raise Stop {
  let before_work = t.budget.work
  let before_text = t.budget.text
  let work = [source]
  while work.pop() is Some(cursor) {
    spend(t.budget, cursor)
    match @decode.view(cursor) {
      TextValue(text) => charge(t.budget, cursor, text)
      ArrayValue(values) => {
        spend(t.budget, cursor, amount=values.length())
        for value in values {
          work.push(value)
        }
      }
      ObjectValue(obj) => {
        let names = decoded(@decode.object_field_names(cursor), cursor)
        spend(t.budget, cursor, amount=names.length())
        for name in names {
          charge(t.budget, cursor, name)
          work.push(@decode.lookup(obj, name).unwrap())
        }
      }
      _ => ()
    }
  }
  let nodes = before_work - t.budget.work
  let bytes = before_text - t.budget.text
  spend(t.budget, source, amount=nodes)
  if bytes > t.budget.text {
    fail(source, BudgetExceeded)
  }
  t.budget.text -= bytes
  match
    @contract.read_author(source, {
      max_nodes: nodes,
      max_depth: t.budget.limits.max_depth,
      max_text_bytes: bytes,
    }) {
    Ok(c) => c
    Err(_) => fail(source, BudgetExceeded)
  }
}
