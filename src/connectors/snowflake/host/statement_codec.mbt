///|
pub let snowflake_sql_read_operation : String = "snowflake:sql:read"

///|
fn statement_phase(
  phase : @http.AsyncQueryPhase[String],
) -> Result[@http.AsyncQueryPhase[Int32], @local.InstalledHttpSourceCodecIssue] {
  match phase {
    SubmitQuery => Ok(SubmitQuery)
    PollQuery => Ok(PollQuery)
    ReadQueryPage(cursor) => {
      guard @scalar.read_decimal_int64(cursor) is Ok(ordinal) &&
        ordinal > 0L &&
        ordinal <= 2147483647L &&
        ordinal.to_string() == cursor else {
        return Err(InvalidResponse)
      }
      Ok(ReadQueryPage(ordinal.to_int()))
    }
  }
}

///|
fn statement_codec_issue(
  issue : @read.ReadIssue,
) -> @local.InstalledHttpSourceCodecIssue {
  match issue {
    Response(RowLimit) => RowBound
    Response(BudgetExceeded) => ResponseCapacity
    WrongStatement => IdentityMismatch
    _ => InvalidResponse
  }
}

///|
fn statement_page(
  original : @catalog.ResultSet,
  ordinal : Int32,
  columns : Array[String],
  rows : Array[Array[@admitted.CheckedValue]],
) -> @local.InstalledHttpAsyncQueryProjection {
  let next = ordinal + 1
  let (cursor, position) = match
    @catalog.result_set_partition_rows(original, next) {
    None => (None, @local.InstalledHttpSourcePosition::Done)
    Some(count) => {
      let cursor = next.to_string()
      (
        Some(cursor),
        if count == 0L {
          EmptyTail(cursor)
        } else {
          Cursor(cursor)
        },
      )
    }
  }
  {
    handle: @catalog.result_set_handle(original),
    progress: PageAccepted(cursor),
    response: {
      projection: TypedRows({ columns, rows, row_keys: None, position, }),
      observed_rows: rows.length(),
    },
  }
}

///|
/// Preserve provider metadata for later partitions. The adopted HTTP reader
/// owns the accepted handle, receipt, request progression and RowRun.
pub fn snowflake_statement_codec(
  material : @read.StatementRequestMaterial,
  contracts : Array[(String, @contract.Contract)],
  limits : @catalog.ResponseLimits,
  max_contract_pairs : Int32,
  poll_delay : Int64,
  ordered~ : @local.InstalledHttpOrderedQuery? = None,
) -> @local.InstalledHttpAsyncQueryCodec[@local.InstalledHttpSourceCodecIssue] {
  let columns = contracts.map(column => column.0)
  let original : Ref[@catalog.ResultSet?] = Ref(None)
  {
    ordered,
    request: (selected, handle, _) => {
      statement_phase(selected).bind(phase => {
        @read.statement_request_material(material, phase, handle)
        .map_err(_ => @local.InstalledHttpSourceCodecIssue::InvalidResponse)
        .map(value => {
          let (path, body) = match value {
            Submit(path, body) => (path, @utf8.encode(body))
            Observe(path) => (path, b"")
          }
          { operation: snowflake_sql_read_operation, path, body, }
        })
      })
    },
    consume: (selected, handle, response, _) => {
      let phase = match statement_phase(selected) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let body = response.body()
      match
        @read.project_statement_reply(
          phase,
          response.receipt.response.status,
          body,
          limits,
          handle,
        ) {
        Ok(Running(observed)) =>
          Ok(
            Projected({
              handle: observed,
              progress: JobRunning,
              response: @local.installed_http_source_consumed(
                if poll_delay == 0L {
                  Observation
                } else {
                  ObservationAfter(poll_delay)
                },
              ),
            }),
          )
        Ok(Results) =>
          match phase {
            SubmitQuery | PollQuery =>
              match
                @read.project_completed_statement_first_result(
                  body,
                  limits,
                  contracts,
                  max_contract_pairs,
                  handle,
                  ordered_envelope=ordered is Some(_),
                ) {
                Ok((metadata, rows)) => {
                  original.val = Some(metadata)
                  Ok(Projected(statement_page(metadata, 0, columns, rows)))
                }
                Err((Some(observed), issue)) =>
                  Ok(CompletedRefusal(observed, statement_codec_issue(issue)))
                Err((None, issue)) => Err(statement_codec_issue(issue))
              }
            ReadQueryPage(ordinal) => {
              guard original.val is Some(metadata) &&
                handle == Some(@catalog.result_set_handle(metadata)) else {
                return Ok(OriginalMismatch)
              }
              match
                @read.project_statement_partition(
                  body, metadata, ordinal, limits,
                ) {
                Ok(rows) =>
                  Ok(
                    Projected(statement_page(metadata, ordinal, columns, rows)),
                  )
                Err(Response(ForeignResultSet)) => Ok(OriginalMismatch)
                Err(issue) => Err(statement_codec_issue(issue))
              }
            }
          }
        Err(ForeignHandle) => Ok(OriginalMismatch)
        Err(Read(Response(BudgetExceeded))) => Err(ResponseCapacity)
        Err(_) => Err(InvalidResponse)
      }
    },
  }
}
