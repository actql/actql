///|
// DISTINCT retains evaluated static input paths. They may appear as complete
// subtrees inside ORDER expressions; binding one does not restore its object
// receiver or a different unselected member. Ordinary evaluation stays common.
fn append_distinct_order_member_expression(
  construction : Construction,
  expression : @query.Expression,
  selected_expressions : Array[(@query.Expression, String)],
  input_scope : JoinChainScope,
  aliases : Array[(String, String)],
  resolve : (Array[@query.NamePart]) -> String?,
  active_fields : Array[String],
  max_work : Int32,
) -> @builder.Node raise Abort {
  let paths = selected_expressions.filter(pair => {
    active_fields.contains(pair.1) &&
    group_reference_parts(pair.0, @query.expression_root(pair.0)) is Some(_)
  })
  let resolve_input = fn(path : Array[@query.NamePart]) -> String? {
    scope_expression_slot(path, input_scope)
  }
  let resolve_order_input = fn(path : Array[@query.NamePart]) -> String? {
    // An evaluated output owns its receiver before an old range can resolve
    // a longer path. Preserve that boundary when proving selected-key reuse.
    if path.length() > 1 && order_output_slot([path[0]], aliases) is Some(_) {
      return None
    }
    match order_output_slot(path, aliases) {
      Some(slot) => Some(slot)
      None => resolve_input(path)
    }
  }
  append_grouped_expression_resolved(
    construction, expression, paths, resolve_input, resolve_order_input, resolve,
    active_fields, max_work,
  ) catch {
    Abort(issue) => {
      if issue is Expression({ issue: @expression.UnknownReference, .. }) {
        raise Abort(InvalidQuery)
      }
      raise Abort(issue)
    }
  }
}
