///|
fn local_byte_limit_message(
  message : String,
  dimension : String,
  requested : Int64,
  available : Int64,
  limit : Int64,
) -> String {
  "\{message}: \{dimension} limit (requested \{requested} additional bytes, \{available} bytes available, limit \{limit} bytes)"
}

///|
fn local_publication_byte_message(
  message : String,
  issue : @local_values.ClientClosedValuesPreparationIssue,
) -> String {
  guard issue is PublicationCapacityExceeded(refusal) else { return message }
  let dimension = match refusal.dimension {
    RetentionLimit => "retained_bytes"
    ExecutionLimit => "execution_bytes"
    _ => return message
  }
  local_byte_limit_message(
    message,
    dimension,
    refusal.requested,
    refusal.available,
    refusal.limit,
  )
}

///|
fn local_confirmed_publication_capacity_message() -> String {
  command_preparation_diagnostic.val = RuntimeExecutionByteLimit
  "Result publication exceeded the Store capacity."
}

///|
fn local_captured_publication_primary(
  issue : @local_publication.NativeCapturedRunPublicationPreparationIssue,
) -> @local_publication.NativeCapturedRunPublicationPrimaryIssue {
  match issue {
    Prepare(original) | PrepareCleanup(original, _) => original
  }
}

///|
fn local_captured_publication_command_diagnostic(
  issue : @local_publication.NativeCapturedRunPublicationPreparationIssue,
) -> Unit {
  if local_captured_publication_primary(issue) is Output(_, ResultByteLimit(_)) {
    command_preparation_diagnostic.val = RuntimeExecutionByteLimit
  }
}

///|
fn local_captured_publication_failure_message(
  message : String,
  issue : @local_publication.NativeCapturedRunPublicationPreparationIssue,
) -> String {
  match local_captured_publication_primary(issue) {
    Output(_, ResultByteLimit(refusal)) =>
      local_byte_limit_message(
        message,
        "result_wire_bytes",
        refusal.requested.to_int64(),
        refusal.available.to_int64(),
        refusal.limit.to_int64(),
      )
    TerminalInvocation(issue)
    | Output(_, Preparation(issue))
    | Assembly(Preparation(issue))
    | Publication(Preparation(Owner(issue))) =>
      local_publication_byte_message(message, issue)
    _ => message
  }
}

///|
fn local_values_publication_failure_message(
  issue : @local_host.NativeClientValuesPublicationIssue,
) -> String {
  let message = "LocalResultPublicationNotReady"
  match issue {
    Preparation(original) => local_publication_byte_message(message, original)
    Publication(original) =>
      local_captured_publication_failure_message(message, original)
    Work(original) => local_values_capacity_message(message, original)
    _ => message
  }
}

///|
fn local_file_result_publication_failure_message(
  issue : @local_host.NativeClientSourcePublicationIssue,
) -> String {
  let message = "LocalResultPublicationNotReady"
  match issue {
    Work(Preparation(original)) =>
      local_publication_byte_message(message, original)
    CapturedPublication(original) =>
      local_captured_publication_failure_message(message, original)
    _ => message
  }
}

///|
// Closed existing publication error kinds. Messages, result identities, Store
// paths and cleanup capabilities remain solely with the original failed owner.
fn local_publication_export_tag(
  issue : @run_host.PublicationOutputExportIssue,
) -> Int64 {
  match issue {
    InvalidState => 1L
    UnknownResult => 2L
    Retain(_) => 3L
    Output(_) => 4L
    Evidence(_) => 5L
    Artifact(_) => 6L
    DurableBinding(_) => 7L
    Capture(_) => 8L
    Source(_) => 9L
  }
}

///|
fn local_publication_store_tag(
  issue : @local_store.NativePublicationStoreIssue,
  emit : (Int32, Int64) -> Unit,
) -> Int64 {
  match issue {
    Database(original) | OperationRouting(_, original) => {
      emit(15, local_submission_sql_tag(original))
      1L
    }
    InvalidConfiguration => 2L
    Protocol(_) => 3L
    Filesystem(_) => 4L
    StateCollision => 5L
    RecoveryRequired => 6L
    DigestMismatch => 7L
    DeliveryLimit => 8L
    DeliveryIncomplete => 9L
    CleanupPending | OperationCleanup(_, _) => 10L
    Closed => 11L
    _ => 99L
  }
}

///|
fn local_publication_primary_tags(
  issue : @local_publication.NativeCapturedRunPublicationPrimaryIssue,
  emit : (Int32, Int64) -> Unit,
) -> Int64 {
  match issue {
    InvalidCapturedRun => 1L
    TerminalInvocation(_) => 6L
    TerminalResult(_) => 7L
    TerminalWorkLimit => 8L
    Export(original) => {
      emit(13, local_publication_export_tag(original))
      2L
    }
    Publication(_) => 3L
    Output(_, original) => {
      emit(
        13,
        match original {
          InvalidOutputConfiguration => 1L
          ResultByteLimit(_) => 8L
          TerminalWorkLimit => 6L
          SaveCancelled => 7L
          SaveCancellationObservation(cause) =>
            800L + local_publication_store_tag(cause, emit)
          SaveCancellationCleanup(_, cause) =>
            900L + local_publication_store_tag(cause, emit)
          TerminalWorkCleanup(cause) =>
            700L + local_publication_store_tag(cause, emit)
          Preparation(_) => 4L
          Snapshot(_) | SnapshotCleanup(_, _) => 5L
          Output(cause) | OutputCleanup(cause, _) =>
            100L + local_persisted_export_issue_tag(cause)
          Payload(_) => 2L
          Store(cause) | StoreCleanup(cause, _) =>
            200L + local_publication_store_tag(cause, emit)
          Binding(_) | BindingCleanup(_, _) => 3L
        },
      )
      4L
    }
    Assembly(original) => {
      emit(
        13,
        match original {
          InvalidAssembly => 1L
          Preparation(_) => 5L
          Manifest(_) => 2L
          Receipt(_) => 3L
          Capture(_) => 4L
        },
      )
      5L
    }
  }
}

///|
fn local_publication_failure_tags(
  issue : @local_host.NativeClientValuesPublicationIssue,
  emit : (Int32, Int64) -> Unit,
) -> Unit {
  let family = match issue {
    Work(original) => {
      // The existing C recorder accumulates amounts. Emit the outer family
      // once; a nested Work must not add its different family into that slot.
      local_values_failure_tags(original, (tag, value) => {
        if tag != 10 {
          emit(tag, value)
        }
      })
      1L
    }
    Policy(_) => 2L
    BindingMismatch => 3L
    Invocation(_) => 4L
    Preparation(_) => 7L
    Service(_) => 5L
    Publication(original) => {
      let cause = match original {
        Prepare(primary) => local_publication_primary_tags(primary, emit)
        PrepareCleanup(primary, _) =>
          1000L + local_publication_primary_tags(primary, emit)
      }
      emit(12, cause)
      6L
    }
  }
  emit(10, 10L)
  if family != 1L {
    emit(11, 8000L + family)
  }
}

///|
fn local_completed_export_issue_tag(
  issue : @execution.CompletedExportIssue,
) -> Int64 {
  match issue {
    Unavailable => 1L
    NotCellRepresentation => 2L
    InvalidTarget => 3L
    NotFinished => 4L
    Closed => 5L
    ForeignMaterial => 6L
    Admission(_) => 7L
    Wire(original) =>
      match original {
        InvalidLimits => 201L
        OrderLimit => 202L
        InvalidLayout => 203L
        Encoding(cause) =>
          match cause {
            @encode.InvalidStructure => 2041L
            @encode.InvalidUnicode => 2042L
            @encode.InvalidNumber => 2043L
            @encode.OutputLimit => 2044L
            @encode.ClosedWriter => 2045L
          }
      }
    Schema(original) =>
      match original {
        InvalidLimits => 301L
        FieldLimit => 302L
        Encoding(_) => 303L
        Closed => 304L
        NotFinished => 305L
      }
    ResultView(original) =>
      match original {
        InvalidLimits => 401L
        Unavailable => 402L
        ForeignOccurrence => 403L
        InvalidProjection => 404L
        Limit => 405L
        Comparison(_) => 406L
      }
    CanonicalRow => 11L
  }
}

///|
// Pack two CLOSED discriminants in one slot; the amount recorder accumulates
// writes, so a nested kind must not be emitted independently into that slot.
fn local_persisted_export_issue_tag(
  issue : @run_host.PublicationOutputExportIssue,
) -> Int64 {
  let outer = local_publication_export_tag(issue)
  match issue {
    @run_host.Output(original) =>
      outer + 1000L * local_completed_export_issue_tag(original)
    _ => outer
  }
}
