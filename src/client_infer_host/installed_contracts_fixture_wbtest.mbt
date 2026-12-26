///|
// One original immutable installed DATA closure, never a Run or provider grant.
// Existing foreign/reentry tests still pass their original distinct run owners.
let infer_fixture_installed_contracts_result : Result[
  @input.ClientInstalledSequenceContracts,
  @input.ClientInstalledManagedRunIssue,
] = @input.prepare_installed_sequence_contracts(
  infer_fixture_registry,
  infer_fixture_values,
  None,
  None,
)

///|
fn infer_fixture_installed_contracts() -> @input.ClientInstalledSequenceContracts {
  infer_fixture_installed_contracts_result.unwrap()
}

///|
test "Infer installed fixture admits exact originals and rejects malformed contracts" {
  let another = @input.prepare_installed_sequence_contracts(
    infer_fixture_registry,
    infer_fixture_values,
    None,
    None,
  ).unwrap()
  assert_false(physical_equal(infer_fixture_installed_contracts(), another))
  assert_true(
    @input.prepare_installed_sequence_contracts(
      "{}",
      infer_fixture_values,
      None,
      None,
    )
    is Err(@input.Unsupported),
  )
}

///|
test "Infer selects the original Values prefix from a full Local installation" {
  let prepared = fixture_prepared()
  let assets = @publication_host.client_local_product_assets()
  let installed = @input.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let limits = standard_limits()
  let start = values => {
    @input.start_client_infer_input(
      prepared,
      0,
      2,
      installed,
      values,
      limits.input,
      limits.measurement,
      limits.mapping,
    )
  }
  assert_true(start("{}") is Err(UnsupportedProgram))
  let input = start(assets.values).unwrap()
  let mut completed = false
  for work = 0; work < 100000; work = work + 256 {
    match @input.advance_client_infer_input(input, 256).unwrap() {
      @input.Complete(_, ..) => {
        completed = true
        break
      }
      @input.Continue(_) => ()
      _ => break
    }
  }
  assert_true(completed)
  assert_true(@input.client_infer_completed_input(input) is Some(_))
  assert_true(@input.cleanup_client_infer_input(input).unwrap())
  assert_true(@input.client_infer_completed_input(input) is None)
}
