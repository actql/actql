///|
/// Drive the same selected child for direct and delegated writes. Only the
/// caller can reserve its original operation, recheck its dispatch fence and
/// keep the returned ACK across a failed close or journal append.
fn NativeLocalSavedEffectFileRow::replace_file_in_original_scope(
  row : Self,
  predecessor : @row_file.NativeRelationFileReplacementAck?,
  root_primitives : @filesystem.LocalRootPrimitives?,
  in_business : (() -> Unit raise) -> Unit raise,
  reserve : () -> Unit raise,
  prepare : (@row_file.NativeRelationFileTargetIO, Int32) -> Bool,
  start : (@row_file.NativeRelationFileTargetIO) -> Unit raise,
  fence : () -> Unit raise,
  charge : (Int64, Int64, Bool) -> Unit raise,
  acknowledge : (@row_file.NativeRelationFileReplacementAck) -> Unit raise,
  closed : () -> Unit raise,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> Unit raise {
  let holder : Ref[@row_file.NativeRelationFileTargetIO?] = Ref(None)
  in_business(() => {
    reserve()
    let member_index = row._retained_member_index
    let ordinal = row._retained_row_ordinal
    let operation = row._retained_installation.write.operation
    let staging = "actql-" +
      operation +
      "-" +
      member_index.to_string() +
      "-" +
      ordinal.to_string()
    let prepare_response = bytes => {
      holder.val is Some(child) && prepare(child, bytes)
    }
    let child = match
      row.prepare_file_write(
        staging,
        prepare_response,
        predecessor,
        root_primitives?,
      ) {
      Ok(value) => value
      Err(TargetUnavailable) =>
        stop_saved_effect_application_value(
          "LocalOriginalEffectTargetUnavailable",
        )
      Err(Physical(issue)) => {
        retain(Physical(issue))
        stop_saved_effect_application_value(
          "LocalOriginalEffectTargetUnavailable",
        )
      }
    }
    holder.val = Some(child)
    start(child)
  })
  let mut complete = false
  for _ in 0..<row._retained_row_binding.limits.max_work {
    fence()
    in_business(() => {
      let child = holder.val.unwrap()
      let result = child.advance()
      // Preserve actual physical failure before any later accounting failure.
      if result is Err(issue) {
        retain(Physical(issue))
      }
      let (received, submitted) = child.byte_counts()
      charge(received, submitted, result is Err(_))
      match result {
        Ok(value) => complete = value
        Err(_) =>
          stop_saved_effect_application_value("LocalOriginalEffectTargetFailed")
      }
    })
    if complete {
      break
    }
  }
  if !complete {
    stop_saved_effect_application_value("LocalOriginalEffectTargetWorkLimit")
  }
  in_business(() => {
    let child = holder.val.unwrap()
    let ack = child
      .replacement_acknowledgment()
      .unwrap_or_else(() => {
        stop_saved_effect_application_value(
          "LocalOriginalEffectReplacementUnacknowledged",
        )
      })
    acknowledge(ack)
    match child.close() {
      Ok(true) => holder.val = None
      Ok(false) =>
        stop_saved_effect_application_value(
          "LocalOriginalEffectTargetCleanupPending",
        )
      Err(issue) => {
        retain(Physical(issue))
        stop_saved_effect_application_value(
          "LocalOriginalEffectTargetCleanupPending",
        )
      }
    }
    closed()
  })
}
