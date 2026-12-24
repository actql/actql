///|
pub struct InstalledNativeWholeTransport {
  priv frame : @duckdb_input.TransportColumnLimits
  priv bounds : @physical.CooperativePhysicalBounds
  priv width : Int32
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
/// The Host supplies the original RowRun and keeps its return callback.
pub async fn InstalledNativeWholeTransport::read(
  self : Self,
  source : @source.ResidentSourceConfiguration,
  sql : String,
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  responses : @local.InstalledWholeSourceResponses,
  current : () -> Bool,
  stopped : Ref[() -> Bool],
) -> (Bool, @driver.CooperativeSourceFailure?) noraise {
  let physical = match source.physical {
    Native(operations) => operations.cooperative_read()
    Cooperative(read) => @driver.cooperative_source_with_failures(read)
  }
  stopped.val = () => false
  let transport = physical(
    source.database_path,
    source.memory_bytes,
    self.frame,
    self.bounds,
    async fn(command) noraise {
      let mut fields : String? = None
      let accept = (columns : String, rows : Int32) => {
        guard fields is Some(header) else { return false }
        responses.accept(ticket => {
          accept_installed_duckdb_whole_source_page(
            run, acquisition, ticket, header, columns, rows,
          )
        })
        is Ok(_)
      }
      let statement : @physical.NativeSourceStatement = {
        sql,
        parameters: [],
        max_rows: self.bounds.result.max_rows,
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
        // Empty streams still owe one schema validation on the charged header.
        let empty_columns = Json::array(
          Array::make(self.width, Json::array([])),
        ).stringify()
        return accept(empty_columns, 0)
      }
      fields is Some(_)
    },
    current,
    {
      start: () => responses.start() is Ok(_),
      charge: bytes => responses.meter(bytes) is Ok(_),
    },
  )
  stopped.val = transport.closed
  let returned = (transport.closed)()
  let failure = match
    @driver.finish_cooperative_source_read(transport, None, current, returned~) {
    Ok(_) => None
    Err((issue, _)) => Some(issue)
  }
  (returned, failure)
}
