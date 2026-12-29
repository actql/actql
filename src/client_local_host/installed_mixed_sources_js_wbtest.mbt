///|
/// Both copies refer to the same declared resource. Only the original stage
/// chooses which input owns a Query and which must supply a Whole port.
#cfg(target="js")
fn one_filtered_input(document : String, query : Int32) -> String {
  let filter =
    #|{"filter":"id > 0"},
  let parts = document.split(filter).to_array()
  guard parts.length() == 3 else { abort("expected two filtered inputs") }
  parts[0].to_owned() +
  (if query == 0 { filter } else { "" }) +
  parts[1].to_owned() +
  (if query == 1 { filter } else { "" }) +
  parts[2].to_owned()
}

///|
#cfg(target="js")
test "Direct mixed inputs keep the original occurrence through Query funding in either order" {
  for query in 0..<2 {
    let text = one_filtered_input(installed_query_tasks_document, query)
    let (parent, input, prepared, request) = request_whole_source_fixture(text~)
    guard prepare_request_native_file_source_inputs(
        parent,
        input,
        request,
        None,
      )
      is Ok(WholeSourceInputs(direct, [original])) else {
      fail("expected one supplied port")
    }
    assert_eq(
      @publication_host.client_direct_acquisition_occurrence_count(direct),
      2,
    )
    assert_true(
      @publication_host.client_source_acquisition_matches_program(
        prepared,
        1 - query,
        0,
        original,
      ),
    )
    assert_eq(
      @publication_host.client_direct_acquisition_binding_at(direct, query),
      Some(@publication_host.CaptureTask(query)),
    )
    assert_true(
      request_query_acquisition_constructor_capacity(
        prepared, direct, original_row_query_contract_fixture, original_row_evidence_contract_fixture,
      )
      is Some(_),
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}
