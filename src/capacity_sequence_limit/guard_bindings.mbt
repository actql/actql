///|
/// Same immutable pipeline and effective Parameter binding, not numeric equality.
pub fn application_guard_bindings_match(
  v : Applications,
  expected : @pipeline.BoundAuthorGuards,
) -> Bool {
  @pipeline.bound_author_guards_match(v.pipeline, v.guards, expected)
}
