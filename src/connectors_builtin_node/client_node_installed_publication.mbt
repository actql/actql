///|
#external
pub type NodeInstalledPublicationValue

///|
extern "js" fn node_installed_publication_missing(
  value : NodeInstalledPublicationValue,
) -> Bool = "value => value === undefined"

///|
extern "js" fn no_node_installed_publication_value() -> NodeInstalledPublicationValue = "() => undefined"

///|
extern "js" fn empty_node_result_observation() -> NodeInstalledPublicationValue = "() => ({})"

///|
extern "js" fn node_result_observation_ports(
  capture_run : (NodeInstalledPublicationValue) -> NodeInstalledPublicationValue,
  capture_operation : () -> NodeInstalledPublicationValue,
) -> NodeInstalledPublicationValue = "(captureResultObservation, captureResultOperation) => ({captureResultObservation, captureResultOperation})"

///|
extern "js" fn node_result_can_measure(
  observation : NodeInstalledPublicationValue,
) -> Bool = "observation => observation.canMeasureResources()"

///|
extern "js" fn node_capture_current_result_operation(
  observation : NodeInstalledPublicationValue,
) -> NodeInstalledPublicationValue = "observation => observation.captureCurrentOperation()"

///|
#export_name("clientBindNodeResultObservation")
pub fn client_bind_node_result_observation(
  observation : NodeInstalledPublicationValue,
  read_usage : (NodeInstalledPublicationValue) -> NodeInstalledPublicationValue,
  capture : (NodeInstalledPublicationValue, NodeInstalledPublicationValue) -> NodeInstalledPublicationValue,
) -> NodeInstalledPublicationValue {
  if node_installed_publication_missing(observation) {
    return empty_node_result_observation()
  }
  node_result_observation_ports(
    run_ref => {
      if !node_result_can_measure(observation) {
        return no_node_installed_publication_value()
      }
      let usage = read_usage(run_ref)
      if node_installed_publication_missing(usage) {
        no_node_installed_publication_value()
      } else {
        capture(run_ref, usage)
      }
    },
    () => node_capture_current_result_operation(observation),
  )
}

///|
extern "js" fn node_original_values_close(
  journal : NodeInstalledPublicationValue,
) -> NodeInstalledPublicationValue = "journal => journal.closeValuesJournal?.bind(journal)"

///|
extern "js" fn node_run_original_values_close(
  close : NodeInstalledPublicationValue,
) -> @js_async.Promise[NodeInstalledPublicationValue] = "close => close()"

///|
extern "js" fn node_values_close_pending(
  reply : NodeInstalledPublicationValue,
) -> Bool = "reply => reply.pending"

///|
#export_name("clientBindNodeValuesJournalClose")
pub fn client_bind_node_values_journal_close(
  journal : NodeInstalledPublicationValue,
  mock_key : () -> Bytes?,
) -> () -> @js_async.Promise[Unit] {
  let close = node_original_values_close(journal)
  if node_installed_publication_missing(close) {
    @node_journal.abort_write(
      @node_journal.coded_error("HostJournalPreparationUnavailable"),
    )
  }
  () => {
    finish_node_lifecycle(() => {
      let pending = @node_journal.coded_error(
        "InstalledHostJournalCleanupPending",
      )
      match
        @node_journal.await_value(
          () => node_run_original_values_close(close),
          cause => cause,
          pending,
        ) {
        Err(cause) => Err(cause)
        Ok(reply) if node_values_close_pending(reply) => Err(pending)
        Ok(_) => {
          if mock_key() is Some(key) {
            node_retire_content_key(key)
          }
          Ok(())
        }
      }
    })
  }
}

///|
#export_name("clientSelectNodeEffectResultPolicy")
pub fn client_select_node_effect_result_policy(
  prepared : @publication_host.PreparedClientEffectComputation,
  model_selected : () -> Bool,
  policy : NodeInstalledPublicationValue,
) -> NodeInstalledPublicationValue {
  if client_program_effect_acquisition_count(prepared) != 0 ||
    (
      !model_selected() &&
      client_program_effect_serialization_occurrences(prepared).is_empty()
    ) {
    return no_node_installed_publication_value()
  }
  if node_installed_publication_missing(policy) {
    @node_journal.abort_write(
      @node_journal.type_error("MissingHostResultDataPolicyOriginal"),
    )
  }
  policy
}

///|
extern "js" fn node_effect_publication_preparation(
  original : NodeInstalledPublicationValue,
  capacity : NodeInstalledPublicationValue,
) -> NodeInstalledPublicationValue = "(original, publicationCapacity) => ({original, publicationCapacity})"

///|
#export_name("clientPrepareNodeEffectPublication")
pub fn client_prepare_node_effect_publication(
  reserve : () -> NodeInstalledPublicationValue,
  select : () -> NodeInstalledPublicationValue,
  assert_prepared : (NodeInstalledPublicationValue) -> Unit,
  prepare : (NodeInstalledPublicationValue) -> NodeInstalledPublicationValue,
  retain : () -> Unit,
) -> NodeInstalledPublicationValue {
  let capacity = reserve()
  let selected = select()
  assert_prepared(selected)
  let original = prepare(selected)
  retain()
  node_effect_publication_preparation(original, capacity)
}
