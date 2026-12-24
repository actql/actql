///|
/// The preparation codec receives an accepted original response and the same
/// body parser limits the projected reader reserves for each response.
pub(all) struct InstalledHttpListPreparation {
  request : InstalledHttpSourceRequest
  prepare : (InstalledHttpSourceAcceptedReply, @source.ParseLimits) -> Result[
    @list.ListSpec[Unit],
    InstalledHttpSourceCodecIssue,
  ]
}

///|
/// The preparation reply is an observation on the same Reader. Only query
/// replies admit rows or advance the page position.
pub fn admit_installed_prepared_http_list(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  setup : (InstalledHttpSourceReadSelection) -> Result[
    InstalledHttpListPreparation,
    InstalledHttpSourceCodecIssue,
  ],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_source(adoption, definition, (selection, read) => {
    setup(selection).map(preparation => {
      prepared_http_list_codec(read, preparation)
    })
  })
}

///|
fn prepared_http_list_codec(
  read : InstalledProjectedHttpRead,
  preparation : InstalledHttpListPreparation,
) -> InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue] {
  let list : Ref[@list.ListSpec[Unit]?] = Ref(None)
  {
    request: (locator, _) => {
      match list.val {
        None => Ok(Some(preparation.request))
        Some(original) =>
          read
          .declared_query_request(original.request, locator)
          .map(request => Some(request))
      }
    },
    retire: Some(() => {
      list.val = None
      true
    }),
    quota_refusal: None,
    response_capacity: None,
    consume: (_, reply, _) => {
      match list.val {
        None =>
          (preparation.prepare)(reply, {
            max_input_bytes: read.bounds.max_bytes,
            max_nodes: read.bounds.max_nodes,
            max_depth: read.bounds.max_depth,
          }).map(original => {
            list.val = Some(original)
            Observation
          })
        Some(original) => read.declared_query_page(original, reply)
      }
    },
  }
}

///|
/// Use the original target for a provider locator. The installed operation
/// checks both the initial and continuation targets against its adopted route.
fn InstalledProjectedHttpRead::declared_query_request(
  self : Self,
  request : @list.RequestSpec,
  locator : String?,
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  match locator {
    None =>
      installed_declared_http_list_target(
        request.operation,
        request.path,
        request.fixed[:],
        self.limits.target_bytes,
      )
    Some(path) =>
      installed_declared_http_list_target(
        request.operation,
        path,
        [],
        self.limits.target_bytes,
      )
  }
}

///|
fn InstalledProjectedHttpRead::declared_query_page(
  self : Self,
  list : @list.ListSpec[Unit],
  reply : InstalledHttpSourceAcceptedReply,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  installed_declared_http_list_page(
    list,
    (),
    self.limits,
    self.columns,
    reply.body(),
  )
}
