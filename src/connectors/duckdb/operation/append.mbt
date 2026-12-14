///|
pub struct AppendBatch {
  priv max_rows : Int64
  priv max_bytes : Int64?
  priv mut rows : Int64
  priv mut bytes : Int64
}

///|
pub fn AppendBatch::new(max_rows : Int64, max_bytes : Int64?) -> AppendBatch {
  { max_rows, max_bytes, rows: 0L, bytes: 0L, }
}

///|
pub fn AppendBatch::needs_flush(self : AppendBatch, next_bytes : Int64) -> Bool {
  self.rows >= self.max_rows ||
  (self.max_bytes is Some(maximum) && next_bytes > maximum - self.bytes)
}

///|
pub fn AppendBatch::staged(self : AppendBatch, bytes : Int64) -> Unit {
  self.rows += 1L
  self.bytes += bytes
}

///|
pub fn AppendBatch::rows(self : AppendBatch) -> Int64 {
  self.rows
}

///|
pub fn AppendBatch::flushed(self : AppendBatch) -> Unit {
  self.rows = 0L
  self.bytes = 0L
}

///|
pub struct BindingOrder {
  priv count : Int64
  priv mut bound : Int64
}

///|
pub fn BindingOrder::new(count : Int64) -> BindingOrder {
  { count, bound: 0L, }
}

///|
pub fn BindingOrder::allows(self : BindingOrder, index : Int64) -> Bool {
  index == self.bound && index < self.count
}

///|
pub fn BindingOrder::bound(self : BindingOrder) -> Unit {
  self.bound += 1L
}

///|
pub fn BindingOrder::complete(self : BindingOrder) -> Bool {
  self.bound == self.count
}

///|
pub struct AppendProgress {
  priv mut live : Bool
  priv mut pending : Bool
}

///|
pub fn AppendProgress::new() -> AppendProgress {
  { live: true, pending: false, }
}

///|
pub fn AppendProgress::available(self : AppendProgress) -> Bool {
  self.live && !self.pending
}

///|
pub fn AppendProgress::begin(self : AppendProgress) -> Unit {
  self.pending = true
}

///|
pub fn AppendProgress::end(self : AppendProgress) -> Unit {
  self.pending = false
}

///|
pub fn AppendProgress::invalidate(self : AppendProgress) -> Unit {
  self.live = false
}

///|
/// The dependent operation may run only after the original staged input has
/// been written. A partial failure is returned to the owning transaction.
pub fn[Issue] flush_then(
  flush : () -> Result[Unit, Issue],
  finish : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  match flush() {
    Ok(_) => finish()
    Err(issue) => Err(issue)
  }
}
