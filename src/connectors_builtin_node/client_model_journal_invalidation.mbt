///|
#external
type OriginalModelJournalReference

///|
#export_name("clientProgramBeginInferOriginalModelInvalidation")
pub fn client_program_begin_infer_original_model_invalidation(
  active : @infer_host.Execution,
  scope : @publication_host.ClientModelReadScope,
  park : @publication_host.ClientModelResourcePark,
) -> Result[
  @publication_host.ClientModelResourceInvalidationRequest,
  @infer_host.Issue,
] {
  @infer_host.begin_original_model_resource_invalidation(active, scope, park)
}

///|
#export_name("clientProgramInferOriginalModelInvalidationCurrent")
pub fn client_program_infer_original_model_invalidation_current(
  active : @infer_host.Execution,
  scope : @publication_host.ClientModelReadScope,
  park : @publication_host.ClientModelResourcePark,
  request : @publication_host.ClientModelResourceInvalidationRequest,
) -> @publication_host.ClientModelResourceInvalidationRequest? {
  @infer_host.original_model_resource_invalidation_current(
    active, scope, park, request,
  )
}

///|
// The retired standalone journal was the only issuer of these ports.
// Preserve the refusal without loading its SQLite implementation.
#export_name("clientProgramCompleteInferOriginalJournalInvalidation")
pub fn client_program_complete_infer_original_journal_invalidation(
  _active : @infer_host.Execution,
  _scope : @publication_host.ClientModelReadScope,
  _port : OriginalModelJournalReference,
  _receipt : OriginalModelJournalReference,
  _reference : OriginalModelJournalReference,
  _park : @publication_host.ClientModelResourcePark,
  _request : @publication_host.ClientModelResourceInvalidationRequest,
) -> Result[Unit, @infer_host.Issue] {
  @node_journal.abort_write(
    @node_journal.coded_error("ForeignModelOriginalJournalPort"),
  )
  panic()
}
