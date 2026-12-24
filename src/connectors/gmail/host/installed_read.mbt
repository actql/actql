///|
pub fn admit_gmail_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let target = match gmail_source_target(adoption.profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (list, resource_kind, max_page_size, followup) = if target.threads {
    (
      @catalog.gmail_thread_list_definition(target.mailbox),
      "gmail_threads",
      Some(@catalog.gmail_thread_list_page_limit()),
      Some(@catalog.gmail_thread_followup()),
    )
  } else {
    (
      @catalog.gmail_label_list_definition(target.mailbox),
      "gmail_labels",
      None,
      None,
    )
  }
  @local.admit_installed_declared_http_list(
    adoption,
    {
      registration: "gmail",
      revision: "gmail/0.1",
      resource_kind,
      authentication: @http.rest_bearer_auth(),
      list,
      max_page_size,
      request_headers: [("accept", "application/json")],
      response_headers: [],
    },
    (),
    configuration_fields=["mailbox", "resource"],
    followup~,
  )
}
