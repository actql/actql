///|
pub struct InstalledNativeWholeTransport {
  priv frame : @duckdb_input.TransportColumnLimits
  priv bounds : @physical.CooperativePhysicalBounds
  priv width : Int32
  priv max_value_bytes : Int32
}

///|
pub struct InstalledNativeWholeInputLimits {
  max_rows : Int32
  page : @row_source_host.RowPageLimits
  transfer_bytes : Int64
}

///|
pub fn RegisteredNativeComputeSettings::whole_input_limits(
  self : Self,
  ledger_transfer_bytes : Int64,
) -> InstalledNativeWholeInputLimits {
  let frame = self.dispatch.transport
  {
    max_rows: self.dispatch.native.physical.max_rows,
    page: {
      max_bytes: frame.max_bytes,
      max_nodes: frame.max_nodes,
      max_depth: @duckdb_input.transport_column_frame_depth(),
      max_rows: frame.max_rows,
    },
    transfer_bytes: Int64::min(self.transfer_bytes, ledger_transfer_bytes),
  }
}

///|
pub fn RegisteredNativeComputeSettings::whole_transport(
  self : Self,
  input_rows : Int32,
  transfer_bytes : Int64,
  width : Int32,
) -> InstalledNativeWholeTransport {
  let physical = self.dispatch.native.physical
  let max_rows = Int32::min(input_rows, physical.max_cells / width)
  {
    frame: self.dispatch.transport.for_width(width),
    max_value_bytes: self.dispatch.capacity.max_value_bytes,
    bounds: {
      result: { ..physical, max_rows, },
      max_parameters: 0,
      max_sql_bytes: self.imports.max_sql_bytes,
      transfer_bytes,
    },
    width,
  }
}

///|
pub struct InstalledNativeWholeTransportLimits {
  max_sql_bytes : Int32
  max_rows : Int32
  transfer_bytes : Int64
}

///|
pub fn InstalledNativeWholeTransport::limits(
  self : Self,
) -> InstalledNativeWholeTransportLimits {
  {
    max_sql_bytes: self.bounds.max_sql_bytes,
    max_rows: self.bounds.result.max_rows,
    transfer_bytes: self.bounds.transfer_bytes,
  }
}

///|
pub fn InstalledNativeWholeTransport::acquisition_label(
  _self : Self,
  occurrence : Int32,
) -> String {
  "duckdb-whole-" + occurrence.to_string()
}

///|
pub enum InstalledNativeWholeSelection {
  NoResponseSelected
  WholeInput(InstalledNativeWholeFallback)
  OrderedInput(ClientDuckDBOrderedRead)
}

///|
pub enum InstalledNativeWholeFallback {
  NoOrderedCandidate
  OrderedFallback(
    ArrayView[@environment.SourcePushdownStepDecision],
    @local.InstalledSourceOrderStop,
  )
}

///|
pub struct InstalledNativeWholeRead {
  returned : Bool
  failure : @source.ResidentSourceComputeIssue?
  selected : InstalledNativeWholeSelection
  priv transfer_bytes : Int64
}

///|
async fn receive_installed_duckdb_columns(
  command : @physical.CooperativeSourceCommand,
  statement : @physical.NativeSourceStatement,
  responses : @local.InstalledWholeSourceResponses,
  width : Int32,
  receive : (@row_source_host.RowPageCharge, String, String, Int32) -> Bool,
) -> Bool noraise {
  let mut fields = None
  let accept = (columns : String, rows : Int32) => {
    guard fields is Some(header) else { return false }
    responses.accept(ticket => {
      if receive(ticket, header, columns, rows) {
        Ok(())
      } else {
        Err(@row_source_host.InvalidSpecification)
      }
    })
    is Ok(_)
  }
  if !command(
      statement,
      header => {
        fields = Some(header)
        true
      },
      (rows, columns) => accept(columns, rows),
    ) {
    return false
  }
  if responses.has_charge() {
    // A field-only response still owes schema admission.
    let empty_columns = Json::array(Array::make(width, Json::array([]))).stringify()
    accept(empty_columns, 0)
  } else {
    fields is Some(_)
  }
}

///|
/// Use one physical transaction for the ordinary input or the validated
/// ordered slice. The full-input branch never submits an ordered statement.
pub async fn InstalledNativeWholeTransport::read(
  self : Self,
  source : @source.ResidentSourceConfiguration,
  sql : String,
  run : @row_source_host.RowRun,
  responses : @local.InstalledWholeSourceResponses,
  current : () -> Bool,
  stopped : Ref[() -> Bool],
  source_read~ : @local.ClientInstalledSourceRead,
  capacity~ : @local.ClientInstalledWholeSourceCapacity,
) -> InstalledNativeWholeRead noraise {
  let order = match @local.installed_whole_source_read_decision(source_read) {
    Ok(decision) =>
      client_duckdb_order_candidate(
        capacity,
        decision,
        source.database_schema,
        source.table,
        self.bounds.max_sql_bytes,
      ).map_err(issue => {
        @driver.CooperativeSourceFailure::OrderPlanningRefused(issue)
      })
    Err(_) => Err(@driver.CooperativeSourceFailure::Capture)
  }
  let order = match order {
    Ok(value) => value
    Err(issue) => {
      // Preserve a concurrent loss of the original Read before any command.
      let failure : @driver.CooperativeSourceFailure = if current() {
        issue
      } else {
        SourceNotCurrent
      }
      stopped.val = () => true
      return {
        returned: true,
        failure: Some(CooperativeAcquisition(failure)),
        transfer_bytes: 0L,
        selected: NoResponseSelected,
      }
    }
  }
  let acquisition = @local.installed_whole_source_acquisition(capacity)
  let physical = match source.physical {
    Native(operations) => operations.cooperative_read()
    Cooperative(read) => @driver.cooperative_source_with_failures(read)
  }
  let used = Ref(0L)
  let refusal = Ref(None)
  let selection = Ref(NoResponseSelected)
  stopped.val = () => false
  let transport = physical(
    source.database_path,
    source.memory_bytes,
    // A validation statement has three columns even for a one-column Take.
    // Each receiver checks its own exact physical schema.
    self.frame.frame_budget().for_width(Int32::max(self.width, 3)),
    self.bounds,
    async fn(command) noraise {
      let remaining = Ref(self.bounds.result)
      match
        self.validated_query(
          command, run, order, responses, current, used, remaining,
        ) {
        Err(issue) => {
          refusal.val = Some(issue)
          false
        }
        Ok(WholeInput(_) as whole) => {
          selection.val = whole
          let total = Ref(0)
          receive_installed_duckdb_columns(
            command,
            { sql, parameters: [], max_rows: remaining.val.max_rows, },
            responses,
            self.width,
            (ticket, fields, columns, rows) => {
              if rows > remaining.val.max_rows - total.val {
                refusal.val = Some(
                  CooperativeAcquisition(
                    TransportFailure(Observed(Some("Rows"))),
                  ),
                )
                return false
              }
              guard (total.val + rows).to_int64() * self.width.to_int64() <=
                remaining.val.max_cells.to_int64() &&
                accept_installed_duckdb_whole_source_page(
                  run, acquisition, ticket, fields, columns, rows,
                )
                is Ok(_) else {
                return false
              }
              total.val += rows
              true
            },
          ) &&
          current()
        }
        Ok(OrderedInput(companion)) => {
          selection.val = OrderedInput(companion)
          receive_installed_duckdb_columns(
            command,
            {
              sql: installed_duckdb_ordered_statement(companion),
              parameters: [],
              max_rows: remaining.val.max_rows,
            },
            responses,
            self.width,
            (ticket, fields, columns, rows) => {
              accept_installed_duckdb_ordered_page(
                companion, ticket, fields, columns, rows,
              )
              is Ok(_)
            },
          )
        }
        Ok(NoResponseSelected) => false
      }
    },
    current,
    {
      start: () => responses.start() is Ok(_),
      charge: bytes => {
        guard responses.meter(bytes) is Ok(_) else { return false }
        used.val += bytes
        true
      },
    },
  )
  stopped.val = transport.closed
  let returned = (transport.closed)()
  let failure = finish_installed_duckdb_read(
    transport,
    refusal.val,
    current,
    returned,
  )
  { returned, failure, transfer_bytes: used.val, selected: selection.val, }
}

///|
fn finish_installed_duckdb_read(
  transport : @physical.CooperativeSourceSettlement[
    @driver.CooperativeSourceFailure,
  ],
  refusal : @source.ResidentSourceComputeIssue?,
  current : () -> Bool,
  returned : Bool,
) -> @source.ResidentSourceComputeIssue? {
  match
    @driver.finish_cooperative_source_read(transport, None, current, returned~) {
    Ok(_) => None
    Err((Transport, _)) if refusal is Some(_) && returned && current() =>
      refusal
    Err((issue, _)) => Some(CooperativeAcquisition(issue))
  }
}
