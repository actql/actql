///|
test "Whole Model suffix consumes the admitted Compute row domain" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    nonterminal=true,
    authored=Some(whole_model_filter_document()),
  )
  let (_, selected, has_query) = reserve_request_model_file_source_inputs(
    f.parent,
    f.input,
    f.request,
    requirement_for=(_, _) => Some(CompleteInput),
  )
  guard !has_query && selected is [@sourceviews.WholeInputRoute(acquisition)] else {
    fail("expected the checked Whole input")
  }
  let source = prepare_installed_whole_source_capacity(
    f.prepared,
    acquisition,
    f.declaration.unwrap(),
    f.contracts,
    installed_row_input_policy(101, 4096, 1000, 20, 101),
    None,
    input_only=true,
  ).unwrap()
  let (prefix, suffix) = lower_request_model_component(
    f.prepared,
    f.request,
    f.graph,
    f.contracts,
    None,
    whole_sources=[source],
  )
  let (_, _, infer) = @publication_host.client_infer_occurrence_coordinates(
    f.occurrence,
  )
  let prefix_layout = @execution.generated_sequence_requirements(prefix, 100).unwrap()
  let source_filter = @lower.sequence_requirements_fragment_for_step(
    prefix_layout, 0,
  ).unwrap()
  assert_eq(source_filter.logical.max_input_rows, 101L)
  let suffix_layout = @execution.generated_sequence_requirements(
    suffix.unwrap(),
    100,
  ).unwrap()
  let outcome_filter = @lower.sequence_requirements_fragment_for_step(
    suffix_layout,
    infer + 1,
  ).unwrap()
  assert_eq(Int64::min(outcome_filter.logical.max_input_rows, 101L), 101L)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}
