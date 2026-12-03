///|
pub(all) struct ResultDeliveryRowAdmission {
  units : Double
  window : Double
}

///|
pub suberror ResultDeliveryRowsIssue {
  InvalidDeliveryWorkspace
}

///|
pub(all) struct ResultDeliveryRowIO {
  read : async (async (String) -> Unit, (async (Int32) -> Double)?) -> Unit
  write : async (Bytes) -> Unit
  begin : () -> Bytes raise
  row : (String) -> Bytes raise
  end : () -> Bytes raise
  current : () -> Unit raise
}

///|
pub(all) struct ResultDeliveryRowWorkspace {
  window : Double
  grow : (Int32) -> ResultDeliveryRowAdmission raise
  retain : async (String) -> ResultDeliveryRowAdmission
}

///|
/// The same emission order applies to funded and individually written rows.
/// Growth returns any staged output before adding to the workspace holding.
pub async fn drive_result_delivery_rows(
  io : ResultDeliveryRowIO,
  workspace : ResultDeliveryRowWorkspace?,
  limit : Double,
) -> Unit {
  if workspace is Some(funding) &&
    !(funding.window >= 1.0 && funding.window <= limit) {
    raise InvalidDeliveryWorkspace
  }
  (io.write)((io.begin)())
  match workspace {
    None => (io.read)(row => (io.write)((io.row)(row)), None)
    Some(funding) => {
      let mut window = funding.window
      let mut units = 0.0
      let mut bytes = 0
      let mut parts : Array[Bytes] = []
      defer {
        parts = []
        bytes = 0
      }
      fn retain(
        value : ResultDeliveryRowAdmission,
        needed : Int32,
      ) -> Double raise {
        if !(value.units >= needed.to_double() &&
          value.window >= 1.0 &&
          value.window <= window) {
          raise InvalidDeliveryWorkspace
        }
        units = value.units
        window = value.window
        units
      }
      async fn flush() {
        if bytes == 0 {
          return
        }
        let chunk = @publication.join_result_delivery_chunks(parts[:], bytes)
        parts = []
        bytes = 0
        (io.write)(chunk)
      }
      (io.read)(
        row => {
          (io.current)()
          if row.length().to_double() > units {
            flush()
            retain((funding.grow)(row.length()), row.length()) |> ignore
          }
          retain((funding.retain)(row), row.length()) |> ignore
          let chunk = (io.row)(row)
          let count = chunk.length()
          if count.to_double() > window {
            flush()
            (io.write)(chunk)
            return
          }
          if count.to_double() > window - bytes.to_double() {
            flush()
          }
          parts.push(chunk)
          bytes += count
        },
        Some(needed => {
          flush()
          retain((funding.grow)(needed), needed)
        }),
      )
      flush()
    }
  }
  (io.write)((io.end)())
}
