///|
priv enum SourceReceiptOwner {
  Native(@duckdb_host.NativeHostRun, @duckdb_host.NativeHostLimits)
  Broad(@duckdb_host.BroadHostRun, @duckdb.TransportColumnLimits)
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
let source_receipt_order : FixedArray[@duckdb_host.NativeSourceStatementKind] = [
  Metadata,
  Rows,
]

///|
/// Select the statement lazily. The row command depends on the metadata
/// receipt having been consumed by the same original Host run.
fn SourceReceiptOwner::prepare(
  self : Self,
  kind : @duckdb_host.NativeSourceStatementKind,
) -> Result[
  (@duckdb_host.NativeSourceStatement, SourceReceiver),
  SourceReceiptIssue,
] {
  let (statement, transport) = match self {
    Native(run, limits) =>
      match @duckdb_host.native_host_source_statement(run, kind, limits) {
        Ok(value) => (value, limits.transport)
        Err(issue) => return Err(NativeRead(Host(issue)))
      }
    Broad(run, limits) =>
      match @duckdb_host.broad_host_source_statement(run, kind) {
        Ok(value) => (value, limits)
        Err(issue) => return Err(BroadRead(issue))
      }
  }
  Ok(
    (
      statement,
      { run: self, kind, transport, fields: None, metadata_consumed: false, },
    ),
  )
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
      Native(run, _) =>
        @duckdb_host.begin_native_host_receipt(run, fields).map_err(issue => {
          NativeRead(Host(issue))
        })
      Broad(run, _) =>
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
        Native(run, _) =>
          @duckdb_host.native_host_metadata(run, rows, fields, columns).map_err(issue => {
              NativeRead(Host(issue))
            },
          )
        Broad(run, _) =>
          @duckdb_host.broad_host_metadata(run, rows, fields, columns).map_err(issue => {
            SourceReceiptIssue::BroadRead(issue)
          })
      }
    }
    Rows =>
      match self.run {
        Native(run, _) =>
          @duckdb_host.accept_native_host_chunk(run, rows, columns).map_err(issue => {
            NativeRead(Host(issue))
          })
        Broad(run, _) =>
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
        Native(run, _) =>
          @duckdb_host.finish_native_host_receipt(run).map_err(issue => {
            NativeRead(Host(issue))
          })
        Broad(run, _) =>
          @duckdb_host.finish_broad_host_receipt(run).map_err(issue => {
            SourceReceiptIssue::BroadRead(issue)
          })
      }
  }
}
