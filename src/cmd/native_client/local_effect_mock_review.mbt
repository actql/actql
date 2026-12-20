///|
fn LocalCommandBusinessPreparation::finish_mock_model_effect(
  self : Self,
  installation : LocalRunInstallation,
  policy : @local_host.NativeLocalRunPolicyBinding,
) -> Unit raise ClientStop {
  guard self.original.business is Some(business) &&
    business.store is Some(store) &&
    business.effect_model is Some(state) &&
    business.request_run is Some(run) &&
    self.original.host is Some(arena) &&
    business.execution is Some(execution) &&
    self.original.project
    is Some(
      {
        mock_declarations: Some(
          { write_installations: Some(installations), .. },
        ),
        ..
      },
    ) else {
    stop("LocalOriginalEffectReviewUnavailable")
  }
  state.finish_model_effect_in_original_read(
    self.capture,
    run,
    policy,
    store,
    installation,
    business.model_work,
    installations,
    native_mock_effect_record_bytes(installation),
    self.file_effect_ports(
      state,
      run,
      installation,
      business,
      arena,
      execution,
      project_body_error=Some(issue => self.stop_mock_model_effect_review(issue)),
    ),
  ) catch {
    issue => self.stop_mock_model_effect_review(issue)
  }
}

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
