///|
pub(all) struct InstalledHttpListObservation {
  request : InstalledHttpSourceRequest
  observe : (@list.PageInput) -> Result[Unit, InstalledHttpSourceCodecIssue]
}

///|
pub(all) enum InstalledHttpListVerification {
  AfterFinalPage(InstalledHttpListObservation)
  AfterEveryPage(InstalledHttpListObservation)
}

///|
pub(all) enum InstalledHttpListBinding {
  ProjectResponse(
    (InstalledHttpSourceAcceptedReply, @source.ParseLimits) -> Result[
      @list.ListSpec[Unit],
      InstalledHttpSourceCodecIssue,
    ],
  )
  AdoptedColumns(
    @list.ListSpec[Unit],
    (@list.PageInput) -> Result[Unit, InstalledHttpSourceCodecIssue],
  )
}

///|
/// The same Reader binds the list after accepting its preparation reply.
pub(all) struct InstalledHttpListPreparation {
  observations : Array[InstalledHttpListObservation]
  verification : InstalledHttpListVerification?
  /// Supplying query arguments keeps the cursor opaque on the original path.
  page_query : ((Int32, String?) -> Array[(String, String)])?
  request : InstalledHttpSourceRequest
  binding : InstalledHttpListBinding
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
  original_route~ : InstalledHttpListOriginalRoute? = None,
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_source_with_layout(
    adoption,
    definition,
    (selection, read, max_cursor_utf16_units) => {
      setup(selection).bind(preparation => {
        let layout = match preparation.binding {
          ProjectResponse(_) => None
          AdoptedColumns(list, _) =>
            match installed_projected_list_column_capacity(list.columns) {
              Some(capacity) => Some(capacity)
              None => return Err(ResponseCapacity)
            }
        }
        Ok(
          (
            prepared_http_list_codec(read, preparation, max_cursor_utf16_units~),
            layout,
          ),
        )
      })
    },
    original_route~,
  )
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
  max_cursor_utf16_units~ : Int32? = None,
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
    consume: (_, reply, remaining) => {
      match state.val {
        Observing(index) =>
          preparation.observations[index]
          .accept(reply, bounds)
          .map(_ => {
            let next = index + 1
            state.val = if next == preparation.observations.length() {
              Preparing
            } else {
              Observing(next)
            }
            Observation
          })
        Preparing =>
          preparation.binding
          .admit(reply, bounds)
          .map(original => {
            state.val = Reading(original)
            Observation
          })
        Reading(original) =>
          read
          .declared_query_page(
            original,
            reply,
            max_cursor_utf16_units~,
            remaining=if preparation.page_query is Some(_) {
              Some(remaining)
            } else {
              None
            },
          )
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
          observation
          .accept(reply, bounds)
          .map(_ => {
            state.val = Reading(original)
            Verified
          })
        Retired => Err(InvalidResponse)
      }
    },
  }
}

///|
fn InstalledHttpListBinding::admit(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  bounds : @source.ParseLimits,
) -> Result[@list.ListSpec[Unit], InstalledHttpSourceCodecIssue] {
  match self {
    ProjectResponse(project) => project(reply, bounds)
    AdoptedColumns(list, observe) =>
      admit_prepared_http_list_observation(reply, bounds, observe).map(_ => list)
  }
}

///|
fn InstalledHttpListObservation::accept(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  bounds : @source.ParseLimits,
) -> Result[Unit, InstalledHttpSourceCodecIssue] {
  admit_prepared_http_list_observation(reply, bounds, self.observe)
}

///|
fn admit_prepared_http_list_observation(
  reply : InstalledHttpSourceAcceptedReply,
  bounds : @source.ParseLimits,
  observe : (@list.PageInput) -> Result[Unit, InstalledHttpSourceCodecIssue],
) -> Result[Unit, InstalledHttpSourceCodecIssue] {
  @list.admit_response(
    reply.body(),
    bounds.max_input_bytes,
    bounds.max_nodes,
    bounds.max_depth,
  )
  .map_err(declared_http_list_issue)
  .bind(observe)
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
  max_cursor_utf16_units~ : Int32?,
  remaining~ : Int64?,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  let limits = if remaining is Some(rows) {
    // The previous page accepted the row count; cap the remaining page before decoding.
    {
      ..self.limits,
      page_rows: Int64::min(self.limits.page_rows.to_int64(), rows)
      .max(1L)
      .to_int(),
    }
  } else {
    self.limits
  }
  installed_declared_http_list_page(
    list,
    (),
    limits,
    self.columns,
    reply.body(),
    max_cursor_utf16_units~,
  )
}
