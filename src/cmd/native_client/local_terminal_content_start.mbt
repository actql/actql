///|
fn[T] local_terminal_content_stop(
  issue : @local_host.NativeTerminalContentIssue,
) -> T raise ClientStop {
  match issue {
    TerminalContentInput(RowLimit)
    | TerminalContentEncoding(ContentRowLimit)
    | TerminalContentInput(Encoding(ContentRowLimit)) =>
      stop("LocalContentRowLimit")
    TerminalContentEncoding(ContentByteLimit)
    | TerminalContentInput(Encoding(ContentByteLimit)) =>
      stop("LocalContentByteLimit")
    TerminalContentCurrent => stop("LocalContentAuthorityUnavailable")
    TerminalContentWorkLimit => stop("LocalContentWorkLimit")
    TerminalContentFirstStart(Start(NeedsOriginalReconciliation)) =>
      stop("LocalRunNeedsOriginalReconciliation")
    TerminalContentFirstStart(_) => stop("LocalContentFirstStartUnavailable")
    TerminalContentPublisher(original) => {
      local_report_publisher_binding_issue(original)
      stop("LocalPublisherAuthorityUnavailable")
    }
    TerminalContentService(_) => stop("LocalPublicationAuthorityUnavailable")
    TerminalContentPlan(_) => stop("LocalSerializationPlanUnavailable")
    TerminalContentCompute(_) => stop("LocalContentPrefixUnavailable")
    TerminalContentWorkspaceRefusal(original) => {
      local_values_command_diagnostic(Execution(Driver(original)))
      stop(
        local_driver_capacity_message("LocalContentPrefixUnavailable", original),
      )
    }
    TerminalContentInput(_) => stop("LocalContentInputUnavailable")
    TerminalContentEncoding(_) => stop("LocalContentEncodingFailed")
    TerminalContentIdentity(_) | TerminalContentEvidence(_) =>
      stop("LocalContentInputEvidenceUnavailable")
    TerminalContentStore(_) | TerminalContentCapacity =>
      stop("LocalContentStoreUnavailable")
    TerminalContentReference(_) | TerminalContentGeneration(_) =>
      stop("LocalContentReferenceUnavailable")
    TerminalContentPublication(original) => {
      local_captured_publication_command_diagnostic(original)
      stop(
        local_captured_publication_failure_message(
          "LocalResultPublicationNotReady", original,
        ),
      )
    }
    TerminalContentOriginal => stop("LocalBusinessOriginalUnavailable")
  }
}
