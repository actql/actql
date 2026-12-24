///|
pub let github_source_profile_version : String = "actql-installed-github-source/0.1"

///|
fn github_profile_binding(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[(String, String), @local.InstalledHttpSourceInstallationIssue] {
  guard profile.fields(["connectorId", "publicationPath"]) is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @local.installed_http_source_absolute_path(fields, "publicationPath")
    is Some(path) else {
    return Err(Profile)
  }
  Ok((connector_id, path))
}

///|
pub fn github_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  github_profile_binding(profile).map(binding => [binding.1])
}

///|
pub fn admit_github_source_definition(
  adoption : @local.InstalledHttpSourceAdoption,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let (connector_id, path) = match github_profile_binding(adoption.profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard adoption.site_fields
    .get("owner")
    .bind(value => @decode.text(value).to_option())
    is Some(owner) &&
    adoption.site_fields
    .get("repo")
    .bind(value => @decode.text(value).to_option())
    is Some(repo) &&
    @catalog.repository_access_valid(owner, repo) else {
    return Err(Site)
  }
  guard adoption.files.get(path) is Some(selected) &&
    @catalog.read_installed_repository_publication(
      selected.cursor,
      adoption.origin,
      owner,
      repo,
      connector_id,
    )
    is Ok(publication) else {
    return Err(Profile)
  }
  let repository : @catalog.GraphqlRepository = {
    node_id: publication.node_id,
    database_id: publication.database_id,
    name_with_owner: owner + "/" + repo,
  }
  @local.admit_installed_projected_http_source(
    adoption,
    {
      catalog: RestoredRelation(
        connector_id~,
        registration="github",
        revision="github/0.1",
        wire=@catalog.installed_read_view_document(),
        original_catalog_cid=publication.catalog_cid,
      ),
      authentication: @http.rest_bearer_auth(),
      quota_refusal: Some({
        remaining_header: @catalog.quota_remaining_header,
        retry_after_header: @catalog.quota_retry_after_header,
      }),
      operations: [
        {
          name: @github.graphql_read_operation,
          route: FixedPath(@github.graphql_read_target, ExactPath),
          verb: JsonPost,
          metadata: false,
          request_headers: @catalog.request_headers(),
          response_headers: @catalog.response_headers,
        },
      ],
      max_page_size: 100,
    },
    (selection, projection) => {
      github_installed_codec(repository, selection, projection)
    },
  )
}

///|
fn github_installed_codec(
  repository : @catalog.GraphqlRepository,
  selection : @local.InstalledHttpSourceReadSelection,
  projection : @local.InstalledProjectedHttpRead,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let resource : @github.Resource = match selection.target_resource() {
    Some("issues") => Issues({ state: "all", labels: [], since: None, })
    Some("pull_requests") => PullRequests({ state: "all", labels: [], })
    Some("issue_comments") => Comments
    _ => return Err(InvalidResponse)
  }
  let bounds = projection.decode_limits()
  let reader = @github.GitHubRead::new(repository, resource, {
    page_size: bounds.max_rows,
    max_requests: projection.max_requests,
    max_rows: projection.max_rows,
    max_bytes: bounds.max_bytes,
    max_nodes: bounds.max_nodes,
    max_depth: bounds.max_depth,
    max_request_bytes: projection.max_request_bytes,
  })
  let identity = if resource is Comments { "id" } else { "number" }
  Ok({
    request: (after, _) => {
      reader
      .request_body(after)
      .map_err(github_codec_issue)
      .map(body => {
        body.map(body => {
          operation: @github.graphql_read_operation,
          path: @github.graphql_read_target,
          body,
        })
      })
    },
    retire: Some(() => reader.retire()),
    quota_refusal: None,
    response_capacity: None,
    consume: (_, response, remaining) => {
      guard response.receipt.response.status == 200 else {
        return Err(InvalidResponse)
      }
      reader
      .accept(response.receipt, response.remaining_requests)
      .map_err(github_codec_issue)
      .bind(page => projection.project_page(page, identity, remaining))
    },
  })
}

///|
fn github_codec_issue(
  issue : @github.Issue,
) -> @local.InstalledHttpSourceCodecIssue {
  match issue {
    Decode(RateLimited) => ProviderQuotaExhausted
    Decode(BudgetExceeded) => ResponseCapacity
    _ => InvalidResponse
  }
}
