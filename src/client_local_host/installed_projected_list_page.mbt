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
pub(all) enum InstalledHttpListJsonField {
  Text(String)
  Texts(Array[String])
}

///|
pub(all) enum InstalledHttpListPagination {
  DeclaredTarget
  OrderedJsonBody(
    (String?, Int32) -> Result[
      Array[(String, InstalledHttpListJsonField)],
      InstalledHttpSourceCodecIssue,
    ],
    (String, String) -> Bool,
    key_path~ : Array[String],
    value_depth~ : Int32,
  )
}

///|
/// The same Reader binds the list after accepting its preparation reply.
pub(all) struct InstalledHttpListPreparation {
  observations : Array[InstalledHttpListObservation]
  verification : InstalledHttpListVerification?
  request : InstalledHttpSourceRequest
  binding : InstalledHttpListBinding
  pagination : InstalledHttpListPagination
  keys : @list.ResponseKeys
  wire_limits : @list.ListWireProjectionLimits?
}

///|
pub fn prepare_installed_http_list(
  request : InstalledHttpSourceRequest,
  binding : InstalledHttpListBinding,
  observations~ : Array[InstalledHttpListObservation] = [],
  verification~ : InstalledHttpListVerification? = None,
  pagination~ : InstalledHttpListPagination = DeclaredTarget,
  keys~ : @list.ResponseKeys = NormalizeKeys,
  wire_limits~ : @list.ListWireProjectionLimits? = None,
) -> InstalledHttpListPreparation {
  {
    request,
    binding,
    observations,
    verification,
    pagination,
    keys,
    wire_limits,
  }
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
  metadata_limit_fields~ : Array[String] = [],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_source_with_layout(
    adoption,
    definition,
    (selection, read) => {
      setup(selection).bind(preparation => {
        let layout = match preparation.binding {
          ProjectResponse(_) => None
          AdoptedColumns(list, _) =>
            match installed_projected_list_column_capacity(list.columns) {
              Some(capacity) => Some(capacity)
              None => return Err(ResponseCapacity)
            }
        }
        Ok((prepared_http_list_codec(read, preparation), layout))
      })
    },
    metadata_limit_fields~,
  )
}

///|
priv enum PreparedHttpListState {
  Observing(Int32, InstalledHttpListBinding)
  Preparing(InstalledHttpListBinding)
  Reading(@list.ListSpec[Unit], String?)
  Verifying(@list.ListSpec[Unit], String?, InstalledHttpListObservation)
  Retired
}

///|
fn prepared_http_list_codec(
  read : InstalledProjectedHttpRead,
  preparation : InstalledHttpListPreparation,
) -> InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue] {
  let {
    observations,
    verification,
    request,
    binding,
    pagination,
    keys,
    wire_limits,
  } = preparation
  let state : Ref[PreparedHttpListState] = Ref(
    if observations.is_empty() {
      Preparing(binding)
    } else {
      Observing(0, binding)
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
        Observing(index, _) => Ok(Some(observations[index].request))
        Preparing(_) => Ok(Some(request))
        Reading(original, _) =>
          read
          .prepared_list_request(
            original.request,
            pagination,
            locator,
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
      (match state.val {
        Observing(index, binding) =>
          observations[index]
          .accept(reply, bounds, keys)
          .map(_ => {
            let next = index + 1
            state.val = if next == observations.length() {
              Preparing(binding)
            } else {
              Observing(next, binding)
            }
            InstalledHttpSourceProjection::Observation
          })
        Preparing(binding) =>
          binding
          .admit(reply, bounds, keys)
          .bind(list => {
            bind_installed_declared_http_list(
              list,
              read.columns[:],
              read.column_contract,
              read.limits.value_nodes,
            )
          })
          .map(original => {
            state.val = Reading(original, None)
            InstalledHttpSourceProjection::Observation
          })
        Reading(original, prior) => {
          let (seek, value_depth) : (@list.OrderedSeek?, Int32?) = match
            pagination {
            DeclaredTarget => (None, None)
            OrderedJsonBody(_, strictly_after, key_path~, value_depth~) =>
              (
                Some({
                  prior,
                  strictly_after,
                  key_path,
                  page_size: read.limits.page_rows,
                }),
                Some(value_depth),
              )
          }
          read
          .declared_query_page(
            original,
            reply,
            remaining=if seek is None && original.request.size_arg is Some(_) {
              Some(remaining)
            } else {
              None
            },
            keys~,
            seek~,
            value_depth~,
            wire_limits~,
          )
          .map(page => {
            let next = match page.position {
              Cursor(cursor) if seek is Some(_) => Some(cursor)
              _ => prior
            }
            match (page.position, verification) {
              (
                Done as position,
                Some(AfterFinalPage(observation) | AfterEveryPage(observation)),
              )
              | (Cursor(_) as position, Some(AfterEveryPage(observation))) => {
                state.val = Verifying(original, next, observation)
                TypedRows({
                  ..page,
                  position: position.verify_after_page(observation.request),
                })
              }
              _ => {
                state.val = Reading(original, next)
                TypedRows(page)
              }
            }
          })
        }
        Verifying(original, prior, observation) =>
          observation
          .accept(reply, bounds, keys)
          .map(_ => {
            state.val = Reading(original, prior)
            Verified
          })
        Retired => Err(InvalidResponse)
      }).map(installed_http_source_consumed)
    },
  }
}

///|
fn InstalledHttpListBinding::admit(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  bounds : @source.ParseLimits,
  keys : @list.ResponseKeys,
) -> Result[@list.ListSpec[Unit], InstalledHttpSourceCodecIssue] {
  match self {
    ProjectResponse(project) => project(reply, bounds)
    AdoptedColumns(list, observe) =>
      admit_prepared_http_list_observation(reply, bounds, keys, observe).map(_ =>
        list)
  }
}

///|
fn InstalledHttpListObservation::accept(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  bounds : @source.ParseLimits,
  keys : @list.ResponseKeys,
) -> Result[Unit, InstalledHttpSourceCodecIssue] {
  admit_prepared_http_list_observation(reply, bounds, keys, self.observe)
}

///|
fn admit_prepared_http_list_observation(
  reply : InstalledHttpSourceAcceptedReply,
  bounds : @source.ParseLimits,
  keys : @list.ResponseKeys,
  observe : (@list.PageInput) -> Result[Unit, InstalledHttpSourceCodecIssue],
) -> Result[Unit, InstalledHttpSourceCodecIssue] {
  @list.admit_response(
    reply.body(),
    bounds.max_input_bytes,
    bounds.max_nodes,
    bounds.max_depth,
    keys~,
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
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  if request.size_arg is Some(_) || request.cursor_arg is Some(_) {
    return installed_declared_http_list_query_target(
      request,
      self.limits,
      locator,
      remaining,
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
  remaining~ : Int64?,
  keys~ : @list.ResponseKeys,
  seek~ : @list.OrderedSeek?,
  value_depth~ : Int32?,
  wire_limits~ : @list.ListWireProjectionLimits?,
) -> Result[InstalledHttpSourceTypedPage, InstalledHttpSourceCodecIssue] {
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
    keys~,
    seek~,
    value_depth~,
    wire_limits~,
    provider_page_limit=seek.map(original => original.page_size),
  )
}
