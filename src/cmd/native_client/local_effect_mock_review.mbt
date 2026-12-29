///|
fn[T] LocalCommandPreparationOriginal::stop_mock_model_effect_review(
  self : Self,
  issue : Error,
) -> T raise ClientStop {
  match issue {
    @local_host.NativeLocalEffectPreviewIssue::_ as issue =>
      project_local_file_effect_preview(() => raise issue)
    issue => self.stop_mock_file_effect(issue)
  }
}
