///|
priv struct StoredCaptureCursor[E] {
  read : (Int64, Int32) -> Result[Bytes, E]
  extent : Int64
  window : Int32
  max_depth : Int32
  mut offset : Int64
  mut backing_start : Int64
  mut backing : Bytes
}

///|
priv struct StoredCaptureRange {
  start : Int64
  end : Int64
  item_bytes : Int64
}

///|
priv struct StoredCaptureRanges {
  envelope : Array[(String, StoredCaptureRange)]
  mut context : Array[(String, StoredCaptureRange)]?
  mut results : Array[(String, StoredCaptureRange)]?
}

///|
fn[E] StoredCaptureCursor::peek(
  self : StoredCaptureCursor[E],
) -> Result[Byte?, StoredPublicationReadIssue[E]] {
  if self.offset == self.extent {
    return Ok(None)
  }
  let within = self.offset - self.backing_start
  if within < 0L || within >= self.backing.length().to_int64() {
    let size = Int64::min(self.window.to_int64(), self.extent - self.offset).to_int()
    let backing = match (self.read)(self.offset, size) {
      Ok(backing) if backing.length() == size => backing
      Ok(_) => return Err(References)
      Err(issue) => return Err(Read(issue))
    }
    self.backing_start = self.offset
    self.backing = backing
  }
  Ok(Some(self.backing[(self.offset - self.backing_start).to_int()]))
}

///|
fn[E] StoredCaptureCursor::next(
  self : StoredCaptureCursor[E],
) -> Result[Byte, StoredPublicationReadIssue[E]] {
  self
  .peek()
  .bind(byte => {
    guard byte is Some(value) else { return Err(References) }
    self.offset += 1L
    Ok(value)
  })
}

///|
fn capture_blank(byte : Byte) -> Bool {
  byte == 0x20 || byte == 0x09 || byte == 0x0a || byte == 0x0d
}

///|
fn[E] StoredCaptureCursor::skip_blank(
  self : StoredCaptureCursor[E],
) -> Result[Unit, StoredPublicationReadIssue[E]] {
  while true {
    match self.peek() {
      Ok(Some(byte)) if capture_blank(byte) => self.offset += 1L
      Ok(_) => return Ok(())
      Err(issue) => return Err(issue)
    }
  } nobreak {
    Ok(())
  }
}

///|
// This finds the closing quote for a range. Key and metadata syntax still
// belongs to the original canonical JSON decoder.
fn[E] StoredCaptureCursor::scan_string(
  self : StoredCaptureCursor[E],
  push : (Byte) -> Bool,
) -> Result[Unit, StoredPublicationReadIssue[E]] {
  let mut escaped = false
  while true {
    let byte = match self.next() {
      Ok(byte) => byte
      Err(issue) => return Err(issue)
    }
    guard push(byte) else { return Err(Bounds) }
    if escaped {
      escaped = false
    } else if byte == 0x5c {
      escaped = true
    } else if byte == 0x22 {
      return Ok(())
    }
  } nobreak {
    Err(References)
  }
}

///|
fn[E] StoredCaptureCursor::read_key(
  self : StoredCaptureCursor[E],
  limit : Int32,
) -> Result[String, StoredPublicationReadIssue[E]] {
  if self.expect(0x22) is Err(issue) {
    return Err(issue)
  }
  let key = Buffer(capacity=32)
  key.write_byte(0x22)
  self
  .scan_string(byte => {
    if key.length() == limit {
      return false
    }
    key.write_byte(byte)
    true
  })
  .bind(_ => {
    let text = @utf8.decode(key.to_bytes()) catch {
      _ => return Err(References)
    }
    match parse_contract_wire(text, limit, 1, 1, data_keys=true) {
      Ok(@json.String(name)) => Ok(name)
      _ => Err(References)
    }
  })
}

///|
fn[E] StoredCaptureCursor::scan_nested(
  self : StoredCaptureCursor[E],
  opening : Byte,
) -> Result[Int64, StoredPublicationReadIssue[E]] {
  let closing : Array[Byte] = [if opening == 0x7b { 0x7d } else { 0x5d }]
  let mut quoted = false
  let mut escaped = false
  let mut item = 0L
  let mut widest = 0L
  while true {
    match self.peek() {
      Ok(Some(_)) => ()
      Ok(None) => return Err(References)
      Err(issue) => return Err(issue)
    }
    let start = (self.offset - self.backing_start).to_int()
    for index in start..<self.backing.length() {
      let byte = self.backing[index]
      if quoted {
        if escaped {
          escaped = false
        } else if byte == 0x5c {
          escaped = true
        } else if byte == 0x22 {
          quoted = false
        }
        continue
      }
      match byte {
        0x22 => quoted = true
        0x5b | 0x7b => {
          if closing.length() == self.max_depth {
            return Err(Bounds)
          }
          if closing.length() == 1 {
            item = self.backing_start + index.to_int64()
          }
          closing.push(if byte == 0x5b { 0x5d } else { 0x7d })
        }
        0x5d | 0x7d => {
          if closing.pop() != Some(byte) {
            return Err(References)
          }
          if closing.is_empty() {
            self.offset = self.backing_start + (index + 1).to_int64()
            return Ok(widest)
          }
          if closing.length() == 1 {
            widest = Int64::max(
              widest,
              self.backing_start + (index + 1).to_int64() - item,
            )
          }
        }
        _ => ()
      }
    }
    self.offset = self.backing_start + self.backing.length().to_int64()
  } nobreak {
    Err(References)
  }
}

///|
fn[E] StoredCaptureCursor::scan_value(
  self : StoredCaptureCursor[E],
) -> Result[StoredCaptureRange, StoredPublicationReadIssue[E]] {
  let start = self.offset
  let mut item_bytes = 0L
  match self.peek() {
    Err(issue) => return Err(issue)
    Ok(Some(0x22)) => {
      self.offset += 1L
      if self.scan_string(_ => true) is Err(issue) {
        return Err(issue)
      }
    }
    Ok(Some(opening)) if opening == 0x7b || opening == 0x5b => {
      self.offset += 1L
      match self.scan_nested(opening) {
        Ok(widest) => item_bytes = widest
        Err(issue) => return Err(issue)
      }
    }
    Ok(_) =>
      while true {
        match self.peek() {
          Ok(Some(byte)) if !capture_blank(byte) &&
            byte != 0x2c &&
            byte != 0x5d &&
            byte != 0x7d => self.offset += 1L
          Ok(_) => break
          Err(issue) => return Err(issue)
        }
      }
  }
  guard start < self.offset else { return Err(References) }
  Ok({ start, end: self.offset, item_bytes, })
}

///|
fn[E] StoredCaptureCursor::expect(
  self : StoredCaptureCursor[E],
  expected : Byte,
) -> Result[Unit, StoredPublicationReadIssue[E]] {
  self
  .next()
  .bind(byte => if byte == expected { Ok(()) } else { Err(References) })
}

///|
fn[E] StoredCaptureCursor::object_fields(
  self : StoredCaptureCursor[E],
  maximum : Int32,
  key_limit : Int32,
  field : (String) -> Result[Unit, StoredPublicationReadIssue[E]],
) -> Result[Unit, StoredPublicationReadIssue[E]] {
  if self.expect(0x7b).bind(_ => self.skip_blank()) is Err(issue) {
    return Err(issue)
  }
  if self.peek() is Ok(Some(0x7d)) {
    return self.expect(0x7d)
  }
  let names : Map[String, Unit] = Map([])
  for _ in 0..<maximum {
    let name = match self.read_key(key_limit) {
      Ok(name) => name
      Err(issue) => return Err(issue)
    }
    guard !names.contains(name) else { return Err(References) }
    names[name] = ()
    let scanned = self
      .skip_blank()
      .bind(_ => self.expect(0x3a))
      .bind(_ => self.skip_blank())
      .bind(_ => field(name))
      .bind(_ => self.skip_blank())
      .bind(_ => self.next())
    match scanned {
      Ok(0x7d) => return Ok(())
      Ok(0x2c) => if self.skip_blank() is Err(issue) { return Err(issue) }
      Ok(_) => return Err(References)
      Err(issue) => return Err(issue)
    }
  }
  Err(Bounds)
}

///|
// Locate the exact slices first; a later pass admits metadata and validates
// each row array. A span never acts as a proof of JSON or of a contract CID.
fn[E] observe_stored_capture_ranges(
  extent : Int64,
  window : Int32,
  max_depth : Int32,
  max_results : Int32,
  key_limit : Int32,
  read : (Int64, Int32) -> Result[Bytes, E],
) -> Result[StoredCaptureRanges, StoredPublicationReadIssue[E]] {
  guard extent > 0L && window > 0 && max_depth > 0 && key_limit > 2 else {
    return Err(Bounds)
  }
  let cursor = {
    read,
    extent,
    window,
    max_depth,
    offset: 0L,
    backing_start: 0L,
    backing: b"",
  }
  let ranges : StoredCaptureRanges = {
    envelope: [],
    context: None,
    results: None,
  }
  fn remember(fields : Array[(String, StoredCaptureRange)], name : String) {
    cursor.scan_value().map(range => fields.push((name, range)))
  }
  match cursor.peek() {
    Ok(Some(0xef)) =>
      if cursor
        .expect(0xef)
        .bind(_ => cursor.expect(0xbb))
        .bind(_ => cursor.expect(0xbf))
        is Err(issue) {
        return Err(issue)
      }
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  cursor
  .skip_blank()
  .bind(_ => {
    cursor.object_fields(8, key_limit, name => {
      if name == "effect_context" {
        let context = []
        ranges.context = Some(context)
        cursor.object_fields(32, key_limit, name => {
          if name == "result_values" {
            let results = []
            ranges.results = Some(results)
            cursor.object_fields(max_results, key_limit, name => {
              remember(results, name)
            })
          } else {
            remember(context, name)
          }
        })
      } else {
        remember(ranges.envelope, name)
      }
    })
  })
  .bind(_ => cursor.skip_blank())
  .bind(_ => if cursor.offset == extent { Ok(ranges) } else { Err(References) })
}
