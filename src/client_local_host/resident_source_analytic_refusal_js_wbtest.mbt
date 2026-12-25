///|
test "resident Source analytic partition keeps its original type mismatch" {
  let wire =
    #|{"kind":"aql","input":{"format":"aql-text","text":"SELECT id, ROW_NUMBER() OVER (PARTITION BY amount + 'x' > 0 ORDER BY id) AS pos FROM records WHERE id > 0 ORDER BY id"},"parameters":null}
  let (environment, publication_wire, publication) = resident_source_regression_publication()
  let (_, access, initial, parent, input) = funded_request_source_parent(wire)
  prepare_request_source_input(parent, input, environment, publication_wire).unwrap()
  let (text, format, declarations, _) = request_source_input_parts(
    parent, input,
  ).unwrap()
  parse_request_query_syntax(parent, input, text, format) |> ignore
  lower_request_published_query(
    parent,
    input,
    publication,
    environment,
    declarations,
    public_primary=true,
  )
  |> ignore
  let original_check = Ok(
    prepare_request_original_computation_check(
      parent,
      input,
      environment,
      publication,
      [],
      @publication_host.client_standard_program_preparation_limits(),
      @publication_host.client_standard_effect_computation_limits(),
    ),
  ) catch {
    issue => Err(issue)
  }
  guard original_check is Err(CheckOutcome(Rejected(diagnostic))) else {
    fail("The original analytic partition must reach the common semantic Check")
  }
  assert_true(@checked.diagnostic_category(diagnostic) is InvalidInput)
  assert_true(
    @checked.diagnostic_cause(diagnostic)
    is Source(
      SourceView(
        Program(
          Program(
            Pipeline(_, { kind: Operation(Expression(TypeMismatch(_))), .. }),
          ),
        ),
      ),
    ),
  )
  close_funded_request_source(access, initial, parent, input)
}
