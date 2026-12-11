///|
priv enum NodeModelCutMatchPhase {
  Decoding(@infer_host.OriginalModelCurrentStateDecode)
  Comparing(
    @resources.OriginalCurrentStateDocument,
    @publication_host.ClientModelCurrentStateComparison,
  )
  Matched(
    @resources.OriginalCurrentStateDocument,
    @publication_host.ClientModelCurrentStateMatch,
  )
  Retired
}

///|
/// Keep the authenticated file, Resource park and comparison on one loan.
/// The host can advance it, but cannot substitute a document or a match.
pub struct ClientNodeModelCutMatch {
  priv active : @infer_host.Execution
  priv scope : @publication_host.ClientModelReadScope
  priv park : @publication_host.ClientModelResourcePark
  priv mut saved : ClientNodeOriginalModelStateSaved?
  priv comparison_work : Int32
  priv mut phase : NodeModelCutMatchPhase
}

///|
#export_name("clientStartNodeModelCutMatch")
pub fn client_start_node_model_cut_match(
  active : @infer_host.Execution,
  scope : @publication_host.ClientModelReadScope,
  park : @publication_host.ClientModelResourcePark,
  saved : ClientNodeOriginalModelStateSaved,
  parse_limits : @source.ParseLimits,
  tree_limits : @decode.Limits,
  decode_work : Int32,
  comparison_work : Int32,
) -> Result[ClientNodeModelCutMatch, @node_journal.HostError] {
  guard physical_equal(saved.selected.park, park) else {
    return Err(
      node_publication_coded_error("OriginalModelStateBindingMismatch"),
    )
  }
  let invalid = node_publication_coded_error(
    "ModelOriginalCurrentStateDecodeFailed",
  )
  let wire = @utf8.decode(saved.file.body) catch { _ => return Err(invalid) }
  @infer_host.start_original_model_current_state_decode(
    active, scope, park, wire, parse_limits, tree_limits, decode_work,
  )
  .map(decoder => {
    active,
    scope,
    park,
    saved: Some(saved),
    comparison_work,
    phase: Decoding(decoder),
  })
  .map_err(_ => invalid)
}

///|
#export_name("clientRetireNodeModelCutMatch")
pub fn client_retire_node_model_cut_match(
  value : ClientNodeModelCutMatch,
) -> Unit {
  match value.phase {
    Decoding(decoder) =>
      @infer_host.cancel_original_model_current_state_decode(decoder)
    Comparing(document, comparison) => {
      @publication_host.cancel_client_model_current_state_comparison(comparison)
      @resources.retire_original_current_state_document(document)
    }
    Matched(document, matched) => {
      @publication_host.retire_client_model_current_state_match(matched)
      @resources.retire_original_current_state_document(document)
    }
    Retired => ()
  }
  value.saved = None
  value.phase = Retired
}

///|
/// A completed poll stays bound to the same park and file until retired.
/// Each call spends at most the supplied quantum on the existing codecs.
#export_name("clientAdvanceNodeModelCutMatch")
pub fn client_advance_node_model_cut_match(
  value : ClientNodeModelCutMatch,
  quantum : Int32,
) -> Result[ClientNodeModelCutMatch?, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ModelOriginalCurrentCutUnavailable",
  )
  let { active, scope, park, .. } = value
  guard quantum > 0 else { return Err(unavailable) }
  let result = match value.phase {
    Decoding(decoder) =>
      match
        @infer_host.advance_original_model_current_state_decode(
          active, scope, park, decoder, quantum,
        ) {
        @infer_host.CurrentDecodeContinue(work~) if work > 0 => Ok(None)
        @infer_host.CurrentDecodeComplete(document, ..) =>
          match
            @infer_host.start_original_model_current_state_comparison(
              active,
              scope,
              park,
              document,
              value.comparison_work,
            ) {
            Ok(comparison) => {
              value.phase = Comparing(document, comparison)
              Ok(None)
            }
            Err(_) => {
              @resources.retire_original_current_state_document(document)
              Err(
                node_publication_coded_error(
                  "ModelOriginalCurrentStateComparisonFailed",
                ),
              )
            }
          }
        _ =>
          Err(
            node_publication_coded_error(
              "ModelOriginalCurrentStateDecodeFailed",
            ),
          )
      }
    Comparing(document, comparison) =>
      match
        @infer_host.advance_original_model_current_state_comparison_with_match(
          active, scope, park, comparison, quantum,
        ) {
        Ok(@resources.CurrentMatchContinue(work~)) if work > 0 => Ok(None)
        Ok(@resources.CurrentMatchComplete(matched, ..)) => {
          value.phase = Matched(document, matched)
          Ok(Some(value))
        }
        _ =>
          Err(
            node_publication_coded_error(
              "ModelOriginalCurrentStateComparisonFailed",
            ),
          )
      }
    Matched(_, _) =>
      if value.saved_current() is Some(_) {
        Ok(Some(value))
      } else {
        Err(unavailable)
      }
    Retired => Err(unavailable)
  }
  if result is Err(_) {
    client_retire_node_model_cut_match(value)
  }
  result
}

///|
fn ClientNodeModelCutMatch::saved_current(
  self : Self,
) -> ClientNodeOriginalModelStateSaved? {
  guard self.phase is Matched(_, matched) &&
    @infer_host.original_model_current_state_match_current(
      self.active,
      self.scope,
      self.park,
      matched,
    )
    is Some(_) else {
    return None
  }
  self.saved
}

///|
#module("node:crypto")
extern "js" fn node_model_cut_operation_id() -> String = "randomUUID"

///|
fn client_model_resource_cut_write_ack(
  result : @publication_host.ClientJournalCommitObservation[
    @publication_host.ClientJournalOriginalDataStamp,
    @node_journal.HostError,
    @node_journal.HostError,
    @node_journal.HostError,
  ],
  unknown_code : String,
) -> Result[Unit, @node_journal.HostError] {
  match result {
    Committed(Some(_)) => Ok(())
    Committed(None) | OutcomeUnknown(_, None) =>
      Err(node_publication_coded_error(unknown_code))
    OutcomeUnknown(_, Some(cause)) => Err(cause)
    Conflict(issue) | DefinitelyNotCommitted(issue) | Unavailable(issue) =>
      Err(issue)
  }
}

///|
/// Only an acknowledged phase may advance the same parked Resource. A
/// successor recovered after a lost COMMIT response carries no acknowledgement.
#export_name("clientFinishNodeModelResourceCut")
pub fn client_finish_node_model_resource_cut(
  value : ClientNodeModelCutMatch,
  run : ClientNodeModelJournalRun,
  prepared : @model.ModelPreparedCallSet,
  resumption : ClientNodeModelEntryResume?,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ModelOriginalCurrentCutUnavailable",
  )
  guard value.saved_current() is Some(saved) else { return Err(unavailable) }
  defer client_retire_node_model_cut_match(value)
  let { active, scope, park, .. } = value
  let selected = saved.selected
  let operation_id = node_model_cut_operation_id()
  let commit = (phase, claim) => {
    let write = {
      saved,
      transition: {
        phase,
        operation_id,
        linked_cut_wire: selected.cut.cut_wire,
        resource_state_cid: selected.resource_state_cid,
      },
    }
    client_model_resource_cut_write_ack(
      client_commit_node_model_resource_cut(
        selected.cut.journal,
        run,
        prepared,
        write,
        claim,
      ),
      "ModelOriginalCurrentCutOutcomeUnknown",
    )
  }
  if commit(@publication_host.CutLinked, resumption) is Err(issue) {
    return Err(issue)
  }
  guard value.saved_current() is Some(_) &&
    @infer_host.begin_original_model_resource_invalidation(active, scope, park)
    is Ok(request) else {
    return Err(unavailable)
  }
  for
    phase in [
      @publication_host.CutPrepared,
      @publication_host.CutAttempted,
      @publication_host.CutConfirmed,
    ] {
    guard value.saved_current() is Some(_) &&
      @infer_host.original_model_resource_invalidation_current(
        active, scope, park, request,
      )
      is Some(_) else {
      return Err(unavailable)
    }
    // The existing resumption lease gates the link. Later Writes still compare
    // that same saved Run and exact request, without starting a new lease.
    if commit(phase, None) is Err(issue) {
      return Err(issue)
    }
  }
  guard value.saved_current() is Some(_) else { return Err(unavailable) }
  @infer_host.consume_original_model_resource_invalidation(
    active, scope, park, request,
  ).map_err(_ => unavailable)
}
