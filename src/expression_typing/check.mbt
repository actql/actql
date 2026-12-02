///|
fn check_impl(
  expression : @syntax.Expression,
  environment : Environment,
  limits : Limits,
  argument_domain~ : ArgumentDomain? = None,
  root_null_context~ : @contract.Contract? = None,
) -> TypedExpression raise Stop {
  let source = @syntax.tree(expression)
  if limits.max_nodes < 0 ||
    limits.max_depth < 0 ||
    limits.max_work < 0 ||
    limits.max_text_bytes < 0 {
    fail(source, InvalidLimits)
  }
  let budget : Budget = {
    work: limits.max_work,
    text: limits.max_text_bytes,
    limits,
  }
  let t : Types = { entries: [], budget, }
  let env = scopes(t, environment, source)
  let nodes = flatten(expression, budget)
  let pending : Array[Obligation] = []
  let profiles : Map[String, Bool] = Map([])
  let work = [(0, false)]
  while work.pop() is Some((i, visited)) {
    spend(budget, nodes[i].source)
    if visited {
      nodes[i].inferred = infer(t, nodes, i, env, pending, profiles)
    } else {
      work.push((i, true))
      let children = nodes[i].children
      for j = children.length() - 1; j >= 0; j = j - 1 {
        work.push((children[j], false))
      }
    }
  }
  if argument_domain is Some(domain) {
    let expected = match domain {
      NumberArgument => "number"
      BooleanArgument => "boolean"
      StringArgument => "string"
    }
    ignore(require_type(t, nodes, 0, expected))
  }
  if root_null_context is Some(context) && immediate_null(nodes[0]) {
    let root = nodes[0]
    provide(t, root.inferred, import_type(t, context, root.source), root.source)
  }
  let annotations : Array[TypedNode] = []
  let safe : Map[Int32, Bool] = Map([])
  let mut requires_query_time = false
  for node in nodes {
    requires_query_time = requires_query_time ||
      node.tag == "current_timestamp" ||
      node.tag == "current_date"
    let contract = resolve_type(t, node.inferred, node.source)
    if ["array", "empty_array", "object"].contains(node.tag) &&
      !constructor_safe(t, node.inferred, safe, node.source) {
      fail(node.source, ForbiddenConstructorValue)
    }
    annotations.push({ source: node.source, contract, role: node.role, })
  }
  pending.sort_by((a, b) => a.node_index.compare(b.node_index))
  let names = profiles.keys().to_array()
  names.sort_by(@canonical.compare_utf16)
  {
    expression,
    environment,
    annotations,
    layout: nodes,
    profiles: names,
    pending,
    requires_query_time,
    usage: {
      work: limits.max_work - budget.work,
      text_bytes: limits.max_text_bytes - budget.text,
      nodes: nodes.length(),
    },
  }
}

///|
/// Unique immediate argument domains, not an expected result type or a cast.
#derive(Eq, Debug)
pub(all) enum ArgumentDomain {
  NumberArgument
  BooleanArgument
  StringArgument
}

///|
/// Check an immediate argument of a fixed signature. Only a root literal NULL
/// receives domain evidence; unresolved descendants are never repaired.
pub fn check_argument(
  expression : @syntax.Expression,
  environment : Environment,
  domain : ArgumentDomain,
  limits : Limits,
) -> Result[TypedExpression, Issue] {
  Ok(check_impl(expression, environment, limits, argument_domain=Some(domain))) catch {
    Stop(source, kind) =>
      Err({
        source,
        kind,
        location: @syntax.origin(expression, source).unwrap(),
      })
  }
}

///|
/// A type proof, not a checked Plan or permission to execute. Every branch is
/// visited. Pending validations must be discharged by subsequent admission.
/// A root NULL context resolves only that literal against an existing value
/// contract. Other values and unresolved descendants keep their own types.
pub fn check(
  expression : @syntax.Expression,
  environment : Environment,
  limits : Limits,
  root_null_context~ : @contract.Contract? = None,
) -> Result[TypedExpression, Issue] {
  Ok(check_impl(expression, environment, limits, root_null_context~)) catch {
    Stop(source, kind) =>
      Err({
        source,
        kind,
        location: @syntax.origin(expression, source).unwrap(),
      })
  }
}
