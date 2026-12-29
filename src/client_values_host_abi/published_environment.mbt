///|
fn client_values_host_published_catalog(
  prepared : @source_publication.PreparedPublishedQueryEnvironment?,
  environment : @checked.CheckEnvironment,
) -> Result[
  @checked.PreparedSourceCatalog?,
  @source_publication.PreparedPublicationIssue,
] {
  match prepared {
    None => Ok(None)
    Some(value) =>
      @source_publication.prepared_published_query_catalog(value, environment).map(catalog => {
          Some(catalog)
        },
      )
  }
}

///|
fn client_values_host_published_effect_parts(
  prepared : @source_publication.PreparedPublishedQueryEnvironment?,
  environment : @checked.CheckEnvironment,
) -> Result[
  (
    @query.UpdateTargetPublication?,
    @query.StoreTargetPublication?,
    @query.CommandTargetPublication?,
    @checked.PreparedSourceCatalog?,
  ),
  @source_publication.PreparedPublicationIssue,
] {
  match prepared {
    None => Ok((None, None, None, None))
    Some(value) =>
      @source_publication.prepared_published_effect_parts(value, environment).map(parts => {
          (parts.0, parts.1, parts.2, Some(parts.3))
        },
      )
  }
}
