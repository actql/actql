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
pub struct InstalledNativeWholeRead {
  returned : Bool
  failure : @driver.CooperativeSourceFailure?
  priv transfer_bytes : Int64
  priv ordered : ClientDuckDBOrderedRead?
}

///|
pub fn InstalledNativeWholeRead::finish_capture(
  self : Self,
  capture : @row_source_host.RowSourceCapture,
) -> Result[Unit, @row_source_host.RowHostIssue] {
  match self.ordered {
    Some(companion) => finish_installed_duckdb_ordered_read(companion, capture)
    None => Ok(())
  }
}

///|
async fn receive_installed_duckdb_columns(
  command : @physical.CooperativeSourceCommand,
  statement : @physical.NativeSourceStatement,
  responses : @local.InstalledWholeSourceResponses,
  width : Int32,
  header_received : () -> Unit,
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
        header_received()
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
/// Read the whole input and, when its admitted extent leaves capacity, the
/// exact ordered slice in the same physical transaction.
pub async fn InstalledNativeWholeTransport::read(
  self : Self,
  source : @source.ResidentSourceConfiguration,
  sql : String,
  run : @row_source_host.RowRun,
  responses : @local.InstalledWholeSourceResponses,
  current : () -> Bool,
  stopped : Ref[() -> Bool],
  prepared~ : @publication.PreparedClientProgram,
  capacity~ : @local.ClientInstalledWholeSourceCapacity,
) -> InstalledNativeWholeRead noraise {
  let acquisition = @local.installed_whole_source_acquisition(capacity)
  let physical = match source.physical {
    Native(operations) => operations.cooperative_read()
    Cooperative(read) => @driver.cooperative_source_with_failures(read)
  }
  let used = Ref(0L)
  let refusal = Ref(None)
  let charge = Ref(0L)
  let ordered = Ref(None)
  stopped.val = () => false
  let transport = physical(
    source.database_path,
    source.memory_bytes,
    // A validation statement has three columns even for a one-column Take.
    // Each receiver checks its own exact physical schema.
    self.frame.frame_budget().for_width(Int32::max(self.width, 3)),
    self.bounds,
    async fn(command) noraise {
      let header = Ref(0L)
      let total = Ref(0)
      let widest_frame = Ref(0L)
      let remaining = Ref(self.bounds.result)
      let order = if @local.installed_ordered_source_shape(prepared) {
        client_duckdb_order_candidate(
          capacity,
          source.database_schema,
          source.table,
          self.bounds.max_sql_bytes,
        )
      } else {
        None
      }
      let candidate = match
        self.validated_query(
          command, run, order, responses, current, used, refusal, remaining,
        ) {
        Err(_) => return false
        Ok(Some(value)) => Ok(Some(value))
        Ok(None) => {
          if !receive_installed_duckdb_columns(
              command,
              { sql, parameters: [], max_rows: remaining.val.max_rows, },
              responses,
              self.width,
              () => header.val = charge.val,
              (ticket, fields, columns, rows) => {
                if rows > remaining.val.max_rows - total.val {
                  refusal.val = Some(TransportFailure(Observed(Some("Rows"))))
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
                if rows > 0 {
                  total.val += rows
                  widest_frame.val = Int64::max(widest_frame.val, charge.val)
                }
                true
              },
            ) ||
            !current() {
            return false
          }
          prepare_installed_duckdb_ordered_read(
            run,
            order,
            total.val,
            total.val.to_int64() * self.width.to_int64(),
            used.val,
            remaining.val.max_rows,
            remaining.val.max_cells.to_int64(),
            self.bounds.transfer_bytes,
            header.val,
            widest_frame.val,
          )
        }
      }
      match candidate {
        Ok(None) => true
        Err(_) => false
        Ok(Some(companion)) => {
          ordered.val = Some(companion)
          receive_installed_duckdb_columns(
            command,
            {
              sql: installed_duckdb_ordered_statement(companion),
              parameters: [],
              max_rows: remaining.val.max_rows - total.val,
            },
            responses,
            self.width,
            () => (),
            (ticket, fields, columns, rows) => {
              accept_installed_duckdb_ordered_page(
                companion, ticket, fields, columns, rows,
              )
              is Ok(_)
            },
          )
        }
      }
    },
    current,
    {
      start: () => responses.start() is Ok(_),
      charge: bytes => {
        guard responses.meter(bytes) is Ok(_) else { return false }
        charge.val = bytes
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
  { returned, failure, transfer_bytes: used.val, ordered: ordered.val, }
}

///|
fn finish_installed_duckdb_read(
  transport : @physical.CooperativeSourceSettlement[
    @driver.CooperativeSourceFailure,
  ],
  refusal : @driver.CooperativeSourceFailure?,
  current : () -> Bool,
  returned : Bool,
) -> @driver.CooperativeSourceFailure? {
  match
    @driver.finish_cooperative_source_read(transport, None, current, returned~) {
    Ok(_) => None
    Err((Transport, _)) if refusal is Some(_) && returned && current() =>
      refusal
    Err((issue, _)) => Some(issue)
  }
}
