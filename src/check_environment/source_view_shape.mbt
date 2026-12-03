///|
priv enum SourceViewRule {
  SVObject(Array[(String, Bool, SourceViewRule)])
  SVArray(Int32, Bool, SourceViewRule)
  SVText(Int32, Array[String], Bool)
  SVBoolean(Bool?)
  SVPositiveInteger
}

///|
pub(all) struct SourceViewShapeLimits {
  max_work : Int32
  max_views : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum SourceViewShapeIssueKind {
  InvalidLimits
  WorkLimit
  ViewLimit
  InvalidShape
  MissingField(String)
  UnknownField(String)
  DuplicateItem(String)
}

///|
pub(all) struct SourceViewShapeIssue {
  kind : SourceViewShapeIssueKind
  source : @decode.Cursor?
}

///|
struct SourceViewShapes {
  values : ProtocolValueContracts
  views : Array[Member]
  work : Int32
}

///|
priv suberror ViewShapeStop {
  ViewShapeStop(SourceViewShapeIssue)
}

///|
priv struct ViewShapeBudget {
  mut left : Int32
}

///|
fn[T] sv_fail(
  kind : SourceViewShapeIssueKind,
  source : @decode.Cursor,
) -> T raise ViewShapeStop {
  raise ViewShapeStop({ kind, source: Some(source), })
}

///|
fn sv_charge(
  b : ViewShapeBudget,
  n : Int32,
  c : @decode.Cursor,
) -> Unit raise ViewShapeStop {
  if n > b.left {
    sv_fail(WorkLimit, c)
  }
  b.left -= n
}

///|
priv enum ViewShapeFrame {
  SVVisit(@decode.Cursor, SourceViewRule)
  SVNext(@decode.Cursor, Int32, Int32, SourceViewRule, Map[String, Bool]?)
}

///|
fn validate_view_shape(
  root : @decode.Cursor,
  rule : SourceViewRule,
  budget : ViewShapeBudget,
) -> Unit raise ViewShapeStop {
  let stack = [SVVisit(root, rule)]
  while stack.pop() is Some(frame) {
    match frame {
      SVNext(c, i, count, child, seen) =>
        if i < count {
          sv_charge(budget, 1, c)
          let item = @decode.element_at(c, i).unwrap()
          if seen is Some(names) {
            let text = match @decode.text(item) {
              Ok(v) => v
              Err(_) => sv_fail(InvalidShape, item)
            }
            sv_charge(budget, text.length(), item)
            if names.contains(text) {
              sv_fail(DuplicateItem(text), item)
            }
            names[text] = true
          }
          stack.push(SVNext(c, i + 1, count, child, seen))
          stack.push(SVVisit(item, child))
        }
      SVVisit(c, node) => {
        sv_charge(budget, 1, c)
        match node {
          SVText(minimum, choices, is_cid) => {
            let text = match @decode.text(c) {
              Ok(v) => v
              Err(_) => sv_fail(InvalidShape, c)
            }
            sv_charge(budget, text.length(), c)
            if text.length() < minimum ||
              (!choices.is_empty() && !choices.contains(text)) {
              sv_fail(InvalidShape, c)
            }
            if is_cid {
              if text.length() != 71 || !text.has_prefix("sha256:") {
                sv_fail(InvalidShape, c)
              }
              for i in 7..<71 {
                let u = text.code_unit_at(i).to_int()
                if !((u >= 48 && u <= 57) || (u >= 97 && u <= 102)) {
                  sv_fail(InvalidShape, c)
                }
              }
            }
          }
          SVBoolean(expected) => {
            let value = match @decode.boolean(c) {
              Ok(v) => v
              Err(_) => sv_fail(InvalidShape, c)
            }
            if expected is Some(wanted) && value != wanted {
              sv_fail(InvalidShape, c)
            }
          }
          SVPositiveInteger => {
            let value = match @decode.finite_number(c) {
              Ok(v) => v
              Err(_) => sv_fail(InvalidShape, c)
            }
            if value < 1.0 || value % 1.0 != 0.0 {
              sv_fail(InvalidShape, c)
            }
          }
          SVArray(minimum, unique, child) => {
            let count = match @decode.array_length(c) {
              Some(v) => v
              None => sv_fail(InvalidShape, c)
            }
            if count < minimum {
              sv_fail(InvalidShape, c)
            }
            if count > budget.left {
              sv_fail(WorkLimit, c)
            }
            let seen = if unique { Some(Map([])) } else { None }
            stack.push(SVNext(c, 0, count, child, seen))
          }
          SVObject(fields) => {
            let count = match @decode.object_length(c) {
              Some(v) => v
              None => sv_fail(InvalidShape, c)
            }
            sv_charge(budget, count, c)
            let seen : Map[String, Bool] = Map([])
            for i in 0..<count {
              let (name, value) = @decode.field_at(c, i).unwrap()
              sv_charge(budget, name.length(), c)
              let mut child = None
              for (key, _, rule) in fields {
                if name == key {
                  child = Some(rule)
                  break
                }
              }
              match child {
                Some(rule) => {
                  seen[name] = true
                  stack.push(SVVisit(value, rule))
                }
                None => sv_fail(UnknownField(name), value)
              }
            }
            for (name, required, _) in fields {
              if required && !seen.contains(name) {
                sv_fail(MissingField(name), c)
              }
            }
          }
        }
      }
    }
  }
}

///|
/// Shape only: role contracts are retained, but mode coherence, correlation,
/// output Carrier compatibility and publisher authority remain separate.
pub fn check_source_view_acquisition_shape(
  source : @decode.Cursor,
  max_work : Int32,
) -> Result[Int32, SourceViewShapeIssue] {
  if max_work < 0 {
    return Err({ kind: InvalidLimits, source: None, })
  }
  // Reuse the actual generated SourceView acquisition rule. A declaration
  // builder cannot install a second, weaker grammar for keyed fetches.
  guard source_view_shape_rule() is SVObject(fields) else {
    abort("generated SourceView root")
  }
  let budget = { left: max_work, }
  try {
    for (name, _, rule) in fields {
      if name == "acquisition" {
        validate_view_shape(source, rule, budget)
        return Ok(max_work - budget.left)
      }
    }
    abort("generated SourceView acquisition rule")
  } catch {
    ViewShapeStop(issue) => Err(issue)
  }
}

///|
/// Reuse the generated static Resource identity shape at declaration intake.
/// Schema field association and current reference authority remain separate.
pub fn check_source_view_resource_identity_shape(
  source : @decode.Cursor,
  max_work : Int32,
) -> Result[Int32, SourceViewShapeIssue] {
  if max_work < 0 {
    return Err({ kind: InvalidLimits, source: None, })
  }
  guard source_view_shape_rule() is SVObject(fields) else {
    abort("generated SourceView root")
  }
  let budget = { left: max_work, }
  try {
    for (name, _, rule) in fields {
      if name == "resource_identity" {
        validate_view_shape(source, rule, budget)
        return Ok(max_work - budget.left)
      }
    }
    abort("generated SourceView resource identity rule")
  } catch {
    ViewShapeStop(issue) => Err(issue)
  }
}

///|
/// Shape only: role contracts are retained, but mode coherence, correlation,
/// output Carrier compatibility and publisher authority remain separate.
pub fn check_source_view_shapes(
  values : ProtocolValueContracts,
  limits : SourceViewShapeLimits,
) -> Result[SourceViewShapes, SourceViewShapeIssue] {
  if limits.max_work < 0 || limits.max_views < 0 {
    return Err({ kind: InvalidLimits, source: None, })
  }
  read_source_view_shapes(values, limits, { left: limits.max_work, })
}

///|
/// Same original interpreter/budget, including partial typed failure.
pub fn observe_source_view_shapes(
  values : ProtocolValueContracts,
  limits : SourceViewShapeLimits,
) -> (Result[SourceViewShapes, SourceViewShapeIssue], Int32) {
  if limits.max_work < 0 || limits.max_views < 0 {
    return (Err({ kind: InvalidLimits, source: None, }), 0)
  }
  let budget = ViewShapeBudget::{ left: limits.max_work, }
  let result = read_source_view_shapes(values, limits, budget)
  (result, limits.max_work - budget.left)
}

///|
fn read_source_view_shapes(
  values : ProtocolValueContracts,
  limits : SourceViewShapeLimits,
  budget : ViewShapeBudget,
) -> Result[SourceViewShapes, SourceViewShapeIssue] {
  let views = []
  let rule = source_view_shape_rule()
  try {
    for catalog in values.policies.references.contents.entries {
      sv_charge(budget, 1, member_body(catalog.item))
      for item in catalog.views {
        if views.length() >= limits.max_views {
          sv_fail(ViewLimit, member_body(item))
        }
        validate_view_shape(member_body(item), rule, budget)
        views.push(item)
      }
    }
    Ok({ values, views, work: limits.max_work - budget.left, })
  } catch {
    ViewShapeStop(e) => Err(e)
  }
}

///|
pub fn source_view_shape_values(v : SourceViewShapes) -> ProtocolValueContracts {
  v.values
}

///|
pub fn source_view_shape_at(v : SourceViewShapes, i : Int32) -> Member? {
  v.views.get(i)
}

///|
pub fn source_view_shape_usage(v : SourceViewShapes) -> (Int32, Int32) {
  (v.work, v.views.length())
}
