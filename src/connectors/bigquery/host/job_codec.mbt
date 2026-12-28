///|
pub let bigquery_sql_read_operation : String = "bigquery:sql:read"

///|
/// BigQuery's first results request has no token. Nonempty provider tokens
/// remain opaque and the common reader owns their forward progression.
fn bigquery_provider_phase(
  phase : @http.AsyncQueryPhase[String],
) -> @http.AsyncQueryPhase[String?] {
  match phase {
    SubmitQuery => SubmitQuery
    PollQuery => PollQuery
    ReadQueryPage("") => ReadQueryPage(None)
    ReadQueryPage(token) => ReadQueryPage(Some(token))
  }
}

///|
fn bigquery_query_codec_issue(
  issue : @catalog.QueryIssue,
) -> @local.InstalledHttpSourceCodecIssue {
  match issue {
    RowLimit => RowBound
    QueryLimit => ResponseCapacity
    ForeignQueryJob => IdentityMismatch
    _ => InvalidResponse
  }
}

///|
/// The codec owns BigQuery's job/total identities and response projection.
/// It borrows the common phase, receipt, transfer reservation and credential.
pub fn bigquery_installed_job_codec(
  transport : @read.JobTransport,
  projection : @catalog.ReadProjection,
  job : @catalog.QueryJob,
  column_contracts : Array[@contract.Contract],
  limits : @catalog.QueryLimits,
  delay : Int64,
  ordered~ : @local.InstalledHttpOrderedQuery? = None,
) -> @local.InstalledHttpAsyncQueryCodec[@local.InstalledHttpSourceCodecIssue] {
  let (_, handle, _) = @catalog.query_job_reference(job)
  let columns = @catalog.read_projection_fields(projection)
  let total = Ref(None)
  let received = Ref(0L)
  let observation = (phase : @http.AsyncQueryPhase[String]) => {
    @local.installed_http_source_consumed(
      if phase is SubmitQuery || delay <= 0L {
        Observation
      } else {
        ObservationAfter(delay)
      },
    )
  }
  {
    ordered,
    request: (phase, original_handle, _) => {
      guard phase is SubmitQuery || original_handle == Some(handle) else {
        return Err(IdentityMismatch)
      }
      transport
      .request(bigquery_provider_phase(phase))
      .map_err(_ => @local.InstalledHttpSourceCodecIssue::InvalidResponse)
      .map(material => {
        let (_, path, body) = material
        {
          operation: bigquery_sql_read_operation,
          path,
          body: body.map(value => @utf8.encode(value)).unwrap_or(b""),
        }
      })
    },
    consume: (phase, original_handle, response, _) => {
      guard phase is SubmitQuery || original_handle == Some(handle) else {
        return Ok(OriginalMismatch)
      }
      guard response.receipt.response.status == 200 else {
        return Err(InvalidResponse)
      }
      let body = response.body()
      match phase {
        SubmitQuery | PollQuery => {
          let (done, failed) = match transport.observation(body, limits) {
            Ok(result) => result
            Err(Read(Page(issue))) =>
              return Err(bigquery_query_codec_issue(issue))
            Err(_) => return Err(InvalidResponse)
          }
          Ok(
            Projected({
              handle,
              progress: if failed {
                JobFailed
              } else if done {
                FirstPageReady("")
              } else {
                JobRunning
              },
              response: observation(phase),
            }),
          )
        }
        ReadQueryPage(_) => {
          let projected = match
            @catalog.project_query_page(
              projection,
              job,
              body,
              limits,
              column_contracts~,
            ) {
            Ok(value) => value
            Err(QueryPending) =>
              return Ok(
                Projected({
                  handle,
                  progress: PagePending,
                  response: observation(phase),
                }),
              )
            Err(ForeignQueryJob) => return Ok(OriginalMismatch)
            Err(issue) => return Err(bigquery_query_codec_issue(issue))
          }
          let count = @catalog.query_page_row_count(projected)
          let advertised = @catalog.query_page_total_rows(projected)
          let next = @catalog.query_page_next_token(projected)
          guard total.val.map_or(true, value => value == advertised) &&
            advertised >= received.val &&
            count.to_int64() <= advertised - received.val else {
            return Err(InvalidResponse)
          }
          let accepted = received.val + count.to_int64()
          guard next is Some(_) || accepted == advertised else {
            return Err(InvalidResponse)
          }
          let rows : Array[Array[@admitted.CheckedValue]] = Array::makei(
            count,
            row => {
              Array::makei(columns.length(), column => {
                @catalog.query_page_cell(projected, row, column).unwrap()
              })
            },
          )
          total.val = Some(advertised)
          received.val = accepted
          Ok(
            Projected({
              handle,
              progress: PageAccepted(next),
              response: {
                projection: TypedRows({
                  columns,
                  rows,
                  row_keys: None,
                  position: next.map_or(Done, token => Cursor(token)),
                }),
                observed_rows: count,
              },
            }),
          )
        }
      }
    },
  }
}
