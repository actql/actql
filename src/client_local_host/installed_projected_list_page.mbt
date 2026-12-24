///|
pub(all) struct InstalledHttpListObservation {
  request : InstalledHttpSourceRequest
  observe : (InstalledHttpSourceAcceptedReply, @source.ParseLimits) -> Result[
    Unit,
    InstalledHttpSourceCodecIssue,
  ]
}

///|
pub(all) enum InstalledHttpListVerification {
  AfterFinalPage(InstalledHttpListObservation)
  AfterEveryPage(InstalledHttpListObservation)
}

///|
/// The preparation codec receives an accepted original response and the same
/// body parser limits the projected reader reserves for each response.
pub(all) struct InstalledHttpListPreparation {
  observations : Array[InstalledHttpListObservation]
  verification : InstalledHttpListVerification?
  /// Supplying query arguments keeps the cursor opaque on the original path.
  page_query : ((Int32, String?) -> Array[(String, String)])?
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
priv enum PreparedHttpListState {
  Observing(Int32)
  Preparing
  Reading(@list.ListSpec[Unit])
  Verifying(@list.ListSpec[Unit], InstalledHttpListObservation)
  Retired
}

///|
fn prepared_http_list_codec(
  read : InstalledProjectedHttpRead,
  preparation : InstalledHttpListPreparation,
) -> InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue] {
  let state : Ref[PreparedHttpListState] = Ref(
    if preparation.observations.is_empty() {
      Preparing
    } else {
      Observing(0)
    },
  )
  let bounds : @source.ParseLimits = {
    max_input_bytes: read.bounds.max_bytes,
    max_nodes: read.bounds.max_nodes,
    max_depth: read.bounds.max_depth,
  }
  {
    request: (locator, remaining) => {
      match state.val {
        Observing(index) => Ok(Some(preparation.observations[index].request))
        Preparing => Ok(Some(preparation.request))
        Reading(original) =>
          read
          .declared_query_request(
            original.request,
            locator,
            page_query=preparation.page_query,
            remaining,
          )
          .map(request => Some(request))
        Verifying(_) | Retired => Err(InvalidResponse)
      }
    },
    retire: Some(() => {
      state.val = Retired
      true
    }),
    quota_refusal: None,
    response_capacity: None,
    consume: (_, reply, _) => {
      match state.val {
        Observing(index) =>
          (preparation.observations[index].observe)(reply, bounds).map(_ => {
            let next = index + 1
            state.val = if next == preparation.observations.length() {
              Preparing
            } else {
              Observing(next)
            }
            Observation
          })
        Preparing =>
          (preparation.prepare)(reply, bounds).map(original => {
            state.val = Reading(original)
            Observation
          })
        Reading(original) =>
          read
          .declared_query_page(original, reply)
          .map(projection => {
            match (projection, preparation.verification) {
              (
                Rows({ position: Done, .. } as rows),
                Some(AfterFinalPage(observation) | AfterEveryPage(observation)),
              ) => {
                state.val = Verifying(original, observation)
                Rows({
                  ..rows,
                  position: Verify(observation.request, FinishAfterVerification),
                })
              }
              (
                Rows({ position: Cursor(cursor), .. } as rows),
                Some(AfterEveryPage(observation)),
              ) => {
                state.val = Verifying(original, observation)
                Rows({
                  ..rows,
                  position: Verify(
                    observation.request,
                    NextAfterVerification(Some(cursor)),
                  ),
                })
              }
              _ => projection
            }
          })
        Verifying(original, observation) =>
          (observation.observe)(reply, bounds).map(_ => {
            state.val = Reading(original)
            Verified
          })
        Retired => Err(InvalidResponse)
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
  remaining : Int64,
  page_query~ : ((Int32, String?) -> Array[(String, String)])?,
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  if page_query is Some(arguments) {
    return installed_declared_http_list_query_target(
      request,
      self.limits,
      locator,
      remaining,
      arguments,
    )
  }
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
