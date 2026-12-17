///|
priv enum SourceReceiptOwner {
  Native(@duckdb_host.NativeHostRun)
  Broad(@duckdb_host.BroadHostRun)
}

///|
priv enum SourceReceiptIssue {
  NativeRead(NativeAcquisitionExecutionIssue)
  BroadRead(@duckdb_host.BroadHostIssue)
}

///|
fn source_receipt_native_failure(
  issue : SourceReceiptIssue,
) -> NativeAcquisitionExecutionIssue {
  match issue {
    NativeRead(issue) => issue
    BroadRead(_) => RuntimeState
  }
}

///|
/// Both physical transports deliver the same field descriptor and column
/// frames before the existing Host can issue a receipt.
priv struct SourceReceiver {
  run : SourceReceiptOwner
  kind : @duckdb_host.NativeSourceStatementKind
  transport : @duckdb.TransportColumnLimits
  mut fields : Array[(String, @duckdb.PhysicalType)]?
  mut metadata_consumed : Bool
}

///|
fn prepare_source_receiver(
  run : SourceReceiptOwner,
  kind : @duckdb_host.NativeSourceStatementKind,
  transport : @duckdb.TransportColumnLimits,
) -> SourceReceiver {
  { run, kind, transport, fields: None, metadata_consumed: false, }
}

///|
fn SourceReceiver::begin(
  self : SourceReceiver,
  text : String,
) -> Result[Unit, SourceReceiptIssue] {
  if self.fields is Some(_) {
    return Err(NativeRead(MetadataShape))
  }
  let fields = match @duckdb.decode_physical_fields(text, self.transport) {
    Ok(value) => value
    Err(issue) => return Err(NativeRead(Fields(issue)))
  }
  self.fields = Some(fields)
  if self.kind is Rows {
    match self.run {
      Native(run) =>
        @duckdb_host.begin_native_host_receipt(run, fields).map_err(issue => {
          NativeRead(Host(issue))
        })
      Broad(run) =>
        @duckdb_host.begin_broad_host_receipt(run, fields).map_err(issue => {
          SourceReceiptIssue::BroadRead(issue)
        })
    }
  } else {
    Ok(())
  }
}

///|
fn SourceReceiver::accept(
  self : SourceReceiver,
  rows : Int32,
  text : String,
) -> Result[Unit, SourceReceiptIssue] {
  guard self.fields is Some(fields) else {
    return Err(NativeRead(MetadataShape))
  }
  if self.kind is Metadata && self.metadata_consumed {
    return Err(NativeRead(MetadataShape))
  }
  let columns = match @duckdb.decode_transport_columns(text, self.transport) {
    Ok(value) => value
    Err(issue) => return Err(NativeRead(Columns(issue)))
  }
  match self.kind {
    Metadata => {
      self.metadata_consumed = true
      match self.run {
        Native(run) =>
          @duckdb_host.native_host_metadata(run, rows, fields, columns).map_err(issue => {
              NativeRead(Host(issue))
            },
          )
        Broad(run) =>
          @duckdb_host.broad_host_metadata(run, rows, fields, columns).map_err(issue => {
            SourceReceiptIssue::BroadRead(issue)
          })
      }
    }
    Rows =>
      match self.run {
        Native(run) =>
          @duckdb_host.accept_native_host_chunk(run, rows, columns).map_err(issue => {
            NativeRead(Host(issue))
          })
        Broad(run) =>
          @duckdb_host.accept_broad_host_chunk(run, rows, columns).map_err(issue => {
            SourceReceiptIssue::BroadRead(issue)
          })
      }
  }
}

///|
fn SourceReceiver::finish(
  self : SourceReceiver,
) -> Result[Unit, SourceReceiptIssue] {
  match self.kind {
    Metadata =>
      if self.metadata_consumed {
        Ok(())
      } else {
        Err(NativeRead(MetadataShape))
      }
    Rows =>
      match self.run {
        Native(run) =>
          @duckdb_host.finish_native_host_receipt(run).map_err(issue => {
            NativeRead(Host(issue))
          })
        Broad(run) =>
          @duckdb_host.finish_broad_host_receipt(run).map_err(issue => {
            SourceReceiptIssue::BroadRead(issue)
          })
      }
  }
}
