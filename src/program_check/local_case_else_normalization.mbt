///|
/// The implicit annotation points to the original CASE body, which owns the
/// missing ELSE and its resolved nullable contract.
fn local_case_else_normalization_entry(
  root : @decode.Cursor,
  expression : @typing.TypedExpression,
  node : Int32,
  budget : LocalCommonAuditBudget,
) -> LocalCommonNormalizationEntry raise LocalCommonAuditFailure {
  guard @typing.node_at(expression, node) is Some(annotation) &&
    annotation.role is ImplicitElse &&
    @contract.contract_nullable(annotation.contract) &&
    @expression_syntax.origin(@typing.expression(expression), annotation.source)
    is Some(origin) &&
    @decode.tree_index(root, origin.source) is Some(_) else {
    raise LocalCommonAuditFailure(ForeignOriginal)
  }
  let (_, traversed) = @decode.observe_cursor_path_depth(origin.source)
  if traversed > budget.remaining.to_int64() {
    raise LocalCommonAuditFailure(BudgetExceeded)
  }
  local_common_charge(budget, traversed.to_int())
  let original_path = @decode.cursor_path(origin.source)
  let path = StringBuilder()
  path.write_string("$")
  let canonical = try {
    for segment in original_path {
      match segment {
        Key(key) => {
          guard @encode.quoted_string_construction_extent(key)
            is Some((bytes, _)) &&
            bytes <= budget.remaining.to_int64() else {
            raise LocalCommonAuditFailure(BudgetExceeded)
          }
          local_common_charge(budget, bytes.to_int())
          let writer = @encode.writer(bytes.to_int(), 1, 1)
          @encode.string_value(writer, key)
          path.write_string("[")
          path.write_string(@encode.finish(writer))
          path.write_string("]")
        }
        Index(index) => {
          path.write_string("[")
          path.write_string(index.to_string())
          path.write_string("]")
        }
      }
    }
    let writer = @encode.writer(
      budget.remaining,
      budget.remaining,
      budget.remaining,
    )
    @encode.begin_object(writer)
    @encode.key(writer, "contract")
    @contract.emit_checked(annotation.contract, writer)
    @encode.key(writer, "value")
    @encode.null_value(writer)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => raise LocalCommonAuditFailure(BudgetExceeded)
  }
  let path = path.to_string()
  let authored = match origin.range {
    None => "null"
    Some(range) =>
      "{\"else\":null,\"range\":[" +
      range.start.to_string() +
      "," +
      range.end.to_string() +
      "]}"
  }
  guard local_sort_text_work(path, budget.remaining) is Some(left) &&
    local_sort_text_work(authored, left) is Some(left) &&
    local_sort_text_work(canonical, left) is Some(left) else {
    raise LocalCommonAuditFailure(BudgetExceeded)
  }
  budget.remaining = left
  {
    original: CaseElse(expression, node),
    rule: "expression.case_implicit_else",
    path,
    authored,
    canonical,
  }
}
