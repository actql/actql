///|
fn[T] LocalCommandBusinessPreparation::stop_mock_model_effect_review(
  self : Self,
  issue : Error,
) -> T raise ClientStop {
  match issue {
    @local_host.NativeLocalFileEffectModelIssue::Retention(issue) =>
      stop(local_host_issue(issue))
    @local_host.NativeLocalEffectPreviewIssue::_ as issue =>
      project_local_file_effect_preview(() => raise issue)
    @local_host.NativeLocalEffectComputationIssue::ResultUnavailable =>
      stop("LocalOriginalEffectComputationResultUnavailable")
    issue => self.stop_mock_file_effect(issue)
  }
}
