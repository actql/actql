///|
/// The RelA-only package cannot select an SGA capability or provider.
fn selected_sga_supported() -> Bool {
  false
}

///|
fn selected_graph_supported() -> Bool {
  false
}

///|
fn installed_client_family_providers(
  _capacity : @execution.ExecutionCapacity,
) -> Array[@local.ManagedProvider] {
  []
}

///|
fn installed_client_family_provider_count() -> Int32 {
  0
}

///|
fn selected_client_sga_providers(
  _generated : Array[@execution.GeneratedSequence],
  _execution : @execution.SequenceExecutionLimits,
  _measurement : @execution.FixedInputGuardMeasureLimits,
) -> Array[@local.ManagedProvider]? {
  Some([])
}
