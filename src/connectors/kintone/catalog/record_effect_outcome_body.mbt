///|
priv enum RecordEffectOutcomeOperation {
  CreatedRecord
  UpdatedRecord
  UpsertCreatedRecord
  UpsertUpdatedRecord
}

///|
fn encode_record_effect_outcome(
  id : String,
  revision : String,
  operation : RecordEffectOutcomeOperation,
  limits : RecordMutationLimits,
) -> Result[@encode.EncodedDocument, RecordMutationIssue] {
  if id.length() > limits.max_identity_bytes ||
    revision.length() > limits.max_identity_bytes - id.length() {
    return Err(BudgetExceeded)
  }
  let writer = @encode.writer(
    limits.max_output_bytes,
    limits.max_output_nodes,
    limits.max_output_depth,
  ) catch {
    _ => return Err(BudgetExceeded)
  }
  try {
    @encode.begin_ordered_object(writer)
    match operation {
      UpsertCreatedRecord => {
        @encode.ordered_key(writer, "action")
        @encode.string_value(writer, "created")
      }
      UpsertUpdatedRecord => {
        @encode.ordered_key(writer, "action")
        @encode.string_value(writer, "updated")
      }
      CreatedRecord | UpdatedRecord => ()
    }
    @encode.ordered_key(writer, "result")
    @encode.begin_ordered_object(writer)
    match operation {
      CreatedRecord | UpsertCreatedRecord => {
        @encode.ordered_key(writer, "created")
        @encode.bool_value(writer, true)
      }
      UpdatedRecord | UpsertUpdatedRecord => ()
    }
    @encode.ordered_key(writer, "record_id")
    @encode.string_value(writer, id)
    @encode.ordered_key(writer, "revision")
    @encode.string_value(writer, revision)
    @encode.end_object(writer)
    @encode.ordered_key(writer, "state")
    @encode.string_value(writer, "applied")
    @encode.end_object(writer)
    Ok(@encode.finish_document(writer))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(BudgetExceeded)
    }
  }
}
