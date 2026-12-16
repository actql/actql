///|
/// The native primitive comparison compiler admits the filter for this checked
/// schema. The receiving boundary validates the rows returned by the query.
/// A different expression cannot reuse that proof.
fn native_filter_select_capability(
  declaration : @environment.SourcePushdown?,
  schema : @schema.Schema,
  comparison : @lower.Expression,
) -> @planning.SourcePushdownCapability {
  let source = @lower.expression_source(comparison)
  let index = @decode.tree_index(source, source)
  let assess = fn(
    requirement : @planning.PushdownRequirement,
  ) -> @environment.PushdownDecision {
    match requirement {
      FilterExpression(expression) if @decode.tree_index(
          source,
          @lower.expression_source(expression),
        ) ==
        index => Exact
      FilterExpression(_) => Residual(SemanticMismatch)
      ProjectColumns(columns) => {
        for column in columns {
          guard column is @schema.Unqualified(name) else {
            return Residual(
              ColumnCapabilityUnsupported(@schema.reference_name(column)),
            )
          }
          if @schema.lookup(schema, column) is None {
            return Residual(ColumnCapabilityUnknown(name))
          }
        }
        Exact
      }
      OrderKeys(_) | LimitRows(..) => Residual(ImplementationUnavailable)
    }
  }
  { declaration, assess, }
}
