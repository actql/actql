///|
priv enum NativeFileTargetAction {
  ReadFileGuard((String?) -> Unit)
  ReplaceFile(
    @row_file.NativeRelationFileReplacementAck?,
    (@row_file.NativeRelationFileReplacementAck) -> Unit raise,
  )
}

///|
fn NativeLocalSavedEffectFileRow::prepare_file_target(
  row : Self,
  action : NativeFileTargetAction,
  prepare_response : (Int32) -> Bool,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @row_file.NativeRelationFileTargetIO,
  NativeLocalSavedEffectFileWriteIssue,
] {
  let installation = row._retained_installation
  let operation = installation.write.operation
  match action {
    ReadFileGuard(_) =>
      installation
      .prepare_file_target_observation(
        row._retained_row_binding,
        row.identity,
        operation == "delete",
        operation == "upsert",
        prepare_response,
        root_primitives?,
      )
      .map_err(issue => Physical(issue))
    ReplaceFile(predecessor, _) => {
      let staging = "actql-" +
        operation +
        "-" +
        row._retained_member_index.to_string() +
        "-" +
        row._retained_row_ordinal.to_string()
      row.prepare_file_write(
        staging,
        prepare_response,
        predecessor,
        root_primitives?,
      )
    }
  }
}

///|
priv enum NativeFileTargetReturn {
  FileTargetReturned
  FileReplacementUnknownReturned
}

///|
/// Drive one selected child. A guard observation and a replacement borrow
/// the same scope, fence, transfer accounting and confirmed close. Only the
/// replacement can present a predecessor or retain a physical ACK.
fn NativeLocalSavedEffectFileRow::drive_file_target_in_original_scope(
  row : Self,
  root_primitives : @filesystem.LocalRootPrimitives?,
  in_business : (() -> Unit raise) -> Unit raise,
  reserve : () -> Unit raise,
  prepare : (@row_file.NativeRelationFileTargetIO, Int32) -> Bool,
  start : (@row_file.NativeRelationFileTargetIO) -> Unit raise,
  fence : () -> Unit raise,
  charge : (Int64, Int64, Bool) -> Unit raise,
  action : NativeFileTargetAction,
  closed : () -> Unit raise,
  retain : (NativeLocalSavedEffectApplicationIssue) -> Unit,
) -> NativeFileTargetReturn raise {
  let holder : Ref[@row_file.NativeRelationFileTargetIO?] = Ref(None)
  in_business(() => {
    reserve()
    let prepare_response = bytes => {
      holder.val is Some(child) && prepare(child, bytes)
    }
    let child = match
      row.prepare_file_target(action, prepare_response, root_primitives?) {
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
  let mut unresolved = None
  for _ in 0..<row._retained_row_binding.limits.max_work {
    fence()
    in_business(() => {
      let child = holder.val.unwrap()
      let result = child.advance()
      // Only an attempted mutation with no physical acknowledgment can
      // complete this turn as unresolved. Scope and accounting still have
      // to return normally before the Journal may record it.
      if result is Err(issue) {
        if action is ReplaceFile(_, _) && child.replacement_outcome_unresolved() {
          unresolved = Some(issue)
        } else {
          retain(Physical(issue))
        }
      }
      let (received, submitted) = child.byte_counts()
      charge(received, submitted, result is Err(_))
      match result {
        Ok(value) => complete = value
        Err(_) if unresolved is Some(_) => complete = true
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
    match (unresolved, action) {
      (Some(_), _) => ()
      (None, ReadFileGuard(keep)) =>
        // Only a completed optional read can prove absence. An unavailable
        // snapshot on its own is never a change of the signed target.
        if child.target_absent() {
          keep(None)
        } else {
          guard child.snapshot() is Some((_, version)) && !version.is_empty() else {
            stop_saved_effect_application_value(
              "LocalOriginalEffectObservationUnavailable",
            )
          }
          keep(Some(version))
        }
      (None, ReplaceFile(_, acknowledge)) => {
        let ack = child
          .replacement_acknowledgment()
          .unwrap_or_else(() => {
            stop_saved_effect_application_value(
              "LocalOriginalEffectReplacementUnacknowledged",
            )
          })
        acknowledge(ack)
      }
    }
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
  match unresolved {
    Some(_) => FileReplacementUnknownReturned
    None => FileTargetReturned
  }
}
