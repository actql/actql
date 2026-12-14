///|
pub(all) enum ManagedHttpPhase {
  Form
  Page
}

///|
pub(all) enum ManagedHttpReadIssue[Issue] {
  AlreadyStarted
  Closed
  PageLimit
  Port(Issue)
}

///|
pub struct ManagedHttpRead[Capacity] {
  max_pages : Int32
  mut started : Bool
  mut retired : Bool
  mut phase : ManagedHttpPhase?
  mut capacity : Capacity?
}

///|
pub fn[Capacity] ManagedHttpRead::new(
  max_pages : Int32,
  capacity : Capacity,
) -> ManagedHttpRead[Capacity] {
  {
    max_pages,
    started: false,
    retired: false,
    phase: None,
    capacity: Some(capacity),
  }
}

///|
pub fn[Capacity] ManagedHttpRead::current(self : Self[Capacity]) -> Bool {
  !self.retired
}

///|
pub fn[Capacity] ManagedHttpRead::response(
  self : Self[Capacity],
) -> (ManagedHttpPhase, Capacity)? {
  match (self.phase, self.capacity) {
    (Some(phase), Some(capacity)) => Some((phase, capacity))
    _ => None
  }
}

///|
pub fn[Capacity] ManagedHttpRead::record_capacity(
  self : Self[Capacity],
  capacity : Capacity,
) -> Unit {
  if !self.retired {
    self.capacity = Some(capacity)
  }
}

///|
pub fn[Capacity] ManagedHttpRead::retire(self : Self[Capacity]) -> Bool {
  if self.retired {
    return false
  }
  self.retired = true
  self.phase = None
  self.capacity = None
  true
}

///|
pub(all) struct ManagedHttpReadPorts[Issue] {
  observe_form : async (() -> Unit) -> Result[Unit, Issue]
  consume_page : async (() -> Unit) -> Result[Unit, Issue]
  after_response : () -> Result[Unit, Issue]
  complete : () -> Result[Bool, Issue]
}

///|
async fn[Capacity, Issue] observe_managed_http_form(
  read : ManagedHttpRead[Capacity],
  ports : ManagedHttpReadPorts[Issue],
) -> Result[Unit, ManagedHttpReadIssue[Issue]] {
  match (ports.observe_form)(() => read.phase = Some(Form)) {
    Ok(_) => (ports.after_response)().map_err(error => Port(error))
    Err(error) => Err(Port(error))
  }
}

///|
/// Each page keeps its original child charge and typed projection, followed
/// by a new Form observation. Neither a failure nor a page cap replays I/O.
pub async fn[Capacity, Issue] drive_managed_http_read(
  read : ManagedHttpRead[Capacity],
  ports : ManagedHttpReadPorts[Issue],
) -> Result[Unit, ManagedHttpReadIssue[Issue]] {
  if read.started {
    return Err(AlreadyStarted)
  }
  if read.retired {
    return Err(Closed)
  }
  read.started = true
  match observe_managed_http_form(read, ports) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let completed = Ref(false)
  @io.drive_http_pages(
    index => {
      if completed.val {
        Ok(None)
      } else if index >= read.max_pages {
        Err(PageLimit)
      } else {
        Ok(Some(()))
      }
    },
    async fn(_, _) {
      match (ports.consume_page)(() => read.phase = Some(Page)) {
        Err(issue) => return Err(Port(issue))
        Ok(_) => ()
      }
      match (ports.after_response)() {
        Err(issue) => return Err(Port(issue))
        Ok(_) => ()
      }
      match observe_managed_http_form(read, ports) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      (ports.complete)()
      .map(value => completed.val = value)
      .map_err(issue => Port(issue))
    },
  )
}

///|
pub fn require_kintone_http_read_status(status : Double) -> Bool {
  @io.accepted_credential_http_status(true, () => status, false)
}

///|
pub fn[Response, Issue] classify_kintone_http_write(
  status : Double,
  projection : Result[Response, Issue],
) -> @io.WriteHttpObservation[Response, Issue] {
  @io.classify_write_http_projection(
    require_kintone_http_read_status(status),
    projection,
  )
}
