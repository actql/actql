///|
priv enum Container {
  ArrayItems(Array[Node])
  ObjectFields(Array[Field], @shape.KeyAdmission)
}

///|
#derive(Eq)
priv enum Phase {
  First
  Next
  Waiting
  AfterValue
  BeforeColon
}

///|
priv struct Frame {
  start : Point
  container : Container
  mut phase : Phase
  mut key : (String, Span)?
  mut skip_key : Bool
  discard : Bool
  retired_bytes_at_open : Int32
  mut next_index : Int32
}

///|
/// Frames and path segments are pushed once per nesting level. Full paths are
/// copied only on failure, avoiding quadratic path construction on deep input.
fn Parser::document(self : Parser) -> Node raise ParseAbort {
  let document = JsonDocument::make(self)
  while true {
    if document.step() is Some(node) {
      return node
    }
  } nobreak {
    self.fail(UnexpectedEnd, self.path)
  }
}

///|
/// The synchronous and resumable entry points share this grammar state.
priv struct JsonDocument {
  parser : Parser
  frames : Array[Frame]
  mut advanced : Int32
  mut need_value : Bool
  mut completed : Node?
  mut completed_projected_field : Bool
  mut completed_projected_row : JsonProjectedRow?
  mut discarded_child : Bool
  mut discard_value : Bool
  mut string : (JsonString, Bool)?
  mut projection : JsonArrayProjection?
}

///|
/// The selected array keeps its position in the enclosing syntax. Only its
/// current element is materialized. Its index still belongs to parse errors.
priv struct JsonArrayProjection {
  path : Array[String]
  mut depth : Int32
  key_path : Array[String]?
  mut discarded_nodes : Int32
  mut discarded_text : Int32
  mut element_start : Int32
  mut consumed_through : Int32
  mut item : Node?
  collect_rows : Bool
  mut active_row : JsonProjectedRow?
  mut row : JsonProjectedRow?
}

///|
priv struct JsonProjectionWindow {
  mut nodes : Int32
  mut bytes : Int32
  mut retired_nodes : Int32
  mut retired_bytes : Int32
  fund : ((Int32, Int32) -> Bool)?
}

///|
fn JsonDocument::make(parser : Parser) -> JsonDocument {
  {
    parser,
    frames: [],
    advanced: 0,
    need_value: true,
    completed: None,
    completed_projected_field: false,
    completed_projected_row: None,
    discarded_child: false,
    discard_value: false,
    string: None,
    projection: None,
  }
}

///|
fn json_projection_path_prefix(
  path : Array[PathSegment],
  selected : Array[String],
) -> Bool {
  for index in 0..<Int32::min(path.length(), selected.length()) {
    if path[index] != Key(selected[index]) {
      return false
    }
  }
  true
}

///|
fn JsonDocument::discard_path(document : JsonDocument) -> Bool {
  guard document.projection is Some(projection) && projection.depth == 0 else {
    return false
  }
  let path = document.parser.path
  if document.frames.last() is Some(frame) && frame.discard {
    return true
  }
  if path.length() <= projection.path.length() &&
    json_projection_path_prefix(path, projection.path) {
    return false
  }
  !(projection.key_path is Some(key) && json_projection_path_prefix(path, key))
}

///|
/// Child values have already retired when their enclosing frame closes.
/// Keep key admission live until then, and retire only the remaining bytes.
fn JsonDocument::discard_child(
  document : JsonDocument,
  start_byte : Int32,
  retired_at_start : Int32,
) -> Unit {
  let parser = document.parser
  let window = parser.projection_window.unwrap()
  let projection = document.projection.unwrap()
  projection.discarded_nodes += 1
  window.retired_nodes += 1
  window.retired_bytes = retired_at_start + (parser.byte_offset - start_byte)
  document.discarded_child = true
}

///|
/// Charge each grammar transition before it runs, including a failed one.
/// Stop at a projected item even when more work is available.
fn JsonDocument::step(
  document : JsonDocument,
  quantum~ : Int32 = 1,
) -> Node? raise ParseAbort {
  let self = document.parser
  let frames = document.frames
  document.advanced = 0
  while document.advanced < quantum {
    document.advanced += 1
    if document.string is Some((cursor, key)) {
      if cursor.advance(self, self.path) is Some((text, span)) {
        document.string = None
        if key {
          self.path.push(Key(text))
          let parent = frames[frames.length() - 1]
          guard parent.container is ObjectFields(_, keys) else {
            self.fail(ExpectedObjectSeparator, self.path)
          }
          if !@shape.admit_key(keys, text) {
            if self.literal_json {
              parent.skip_key = true
            } else {
              raise ParseAbort({
                issue: DuplicateKey(text),
                source_path: self.source_path,
                location: Source(span),
                path: Some(FixedArray::from_array(self.path)),
              })
            }
          }
          if document.discard_path() {
            document.projection.unwrap().discarded_text += cursor.decoded_utf8_bytes(
              span,
            )
          }
          parent.key = Some((text, span))
          parent.phase = BeforeColon
        } else if document.discard_value {
          document.projection.unwrap().discarded_text += cursor.decoded_utf8_bytes(
            span,
          )
          document.discard_child(
            span.start_byte,
            self.projection_window.unwrap().retired_bytes,
          )
        } else if document.active_projected_object() is Some(row) {
          let frame = frames[frames.length() - 1]
          frame.append_json_projected_field(
            row,
            String(text),
            span,
            Some(cursor.decoded_utf8_bytes(span)),
          )
          document.completed_projected_field = true
        } else {
          document.completed = Some({ value: String(text), span, })
        }
      }
      continue
    }
    // Every branch below that advances the input ends this transition.
    // Attaching a completed child changes only the tree, so its lookahead stays
    // the same. Whitespace consumes its own bounded sequence before returning.
    let lookahead = self.peek()
    // Preserve whitespace grammar without draining a large gap in one poll.
    if lookahead is Some(unit) &&
      (unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d) {
      for _ in 0..<64 {
        if self.peek() is Some(unit) &&
          (unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d) {
          ignore(self.advance_scalar(self.path))
        } else {
          break
        }
      }
      continue
    }
    if frames.length() > 0 && frames[frames.length() - 1].phase == BeforeColon {
      if lookahead != Some(0x3a) {
        self.fail(ExpectedColon, self.path)
      }
      ignore(self.advance_scalar(self.path))
      frames[frames.length() - 1].phase = Waiting
      document.need_value = true
      continue
    }
    if document.need_value {
      if self.nodes >= self.limits.max_nodes {
        self.fail(NodeLimit, self.path)
      }
      if self.projection_window is Some(window) {
        let needed = self.nodes - window.retired_nodes + 1
        if needed > window.nodes {
          guard window.fund is Some(fund) && fund(needed, window.bytes) else {
            self.fail(NodeLimit, self.path)
          }
          window.nodes = needed
        }
      }
      self.nodes += 1
      let start = self.point()
      document.need_value = false
      document.discard_value = document.discard_path()
      match lookahead {
        Some(0x5b) | Some(0x7b) => {
          if frames.length() >= self.limits.max_depth {
            self.fail(DepthLimit, self.path)
          }
          self.deepest = Int32::max(self.deepest, frames.length() + 1)
          let container = if lookahead == Some(0x5b) {
            if document.projection is Some(projection) &&
              self.path.length() == projection.path.length() &&
              json_projection_path_prefix(self.path, projection.path) {
              projection.depth = frames.length() + 1
              projection.consumed_through = self.byte_offset + 1
            }
            ArrayItems([])
          } else {
            if document.projection is Some(projection) &&
              projection.collect_rows &&
              projection.depth == frames.length() &&
              projection.depth > 0 {
              projection.active_row = Some({ fields: [], span: None, nodes: 0, })
            }
            ObjectFields([], @shape.key_admission())
          }
          ignore(self.advance_scalar(self.path))
          frames.push({
            start,
            container,
            phase: First,
            key: None,
            skip_key: false,
            discard: document.discard_value,
            retired_bytes_at_open: if document.discard_value {
              self.projection_window.unwrap().retired_bytes
            } else {
              0
            },
            next_index: 0,
          })
        }
        Some(0x6e) => {
          self.consume_literal("null", self.path)
          document.finish_scalar(Null, start)
        }
        Some(0x74) => {
          self.consume_literal("true", self.path)
          document.finish_scalar(Bool(true), start)
        }
        Some(0x66) => {
          self.consume_literal("false", self.path)
          document.finish_scalar(Bool(false), start)
        }
        Some(0x22) => {
          document.string = Some((self.start_string(self.path), false))
          continue
        }
        Some(unit) if unit == 0x2d || is_digit(unit) =>
          if document.discard_value {
            ignore(self.parse_number_value(self.path))
            document.discard_child(
              start.byte,
              self.projection_window.unwrap().retired_bytes,
            )
          } else {
            let number = self.parse_number_value(self.path)
            document.finish_leaf(Number(number), self.span(start))
          }
        None => self.fail(UnexpectedEnd, self.path)
        _ => self.fail(UnexpectedToken, self.path)
      }
      // Consume a following gap before visiting a new container's first item
      // or attaching a scalar and inspecting its parent's closing delimiter.
      continue
    }
    if document.completed is Some(_) ||
      document.discarded_child ||
      document.completed_projected_field ||
      document.completed_projected_row is Some(_) {
      if frames.is_empty() {
        if lookahead != None {
          self.fail(TrailingContent, self.path)
        }
        return document.completed
      }
      let parent = frames[frames.length() - 1]
      let mut yielded = false
      match parent.container {
        ArrayItems(items) => {
          parent.next_index += 1
          if document.projection is Some(projection) &&
            projection.depth == frames.length() &&
            (
              document.completed is Some(_) ||
              document.completed_projected_row is Some(_)
            ) {
            projection.item = document.completed
            projection.row = document.completed_projected_row
            let window = self.projection_window.unwrap()
            window.retired_nodes += self.nodes - projection.element_start
            window.retired_bytes += self.byte_offset -
              projection.consumed_through
            projection.consumed_through = self.byte_offset
            yielded = true
          } else if document.completed is Some(node) {
            items.push(node)
          }
        }
        ObjectFields(fields, _) => {
          if document.completed is Some(node) && !parent.skip_key {
            if document.active_projected_object() is Some(row) {
              parent.append_json_projected_field(
                row,
                node.value,
                node.span,
                None,
              )
            } else {
              let (key, key_span) = parent.key.unwrap()
              fields.push({ key, key_span, value: node, })
            }
          }
          parent.key = None
          parent.skip_key = false
        }
      }
      ignore(self.path.pop())
      parent.phase = AfterValue
      document.completed = None
      document.completed_projected_field = false
      document.completed_projected_row = None
      document.discarded_child = false
      if yielded {
        break
      }
    }
    let frame = frames[frames.length() - 1]
    let closing = match frame.container {
      ArrayItems(_) => 0x5d
      ObjectFields(_, _) => 0x7d
    }
    if (frame.phase == First || frame.phase == AfterValue) &&
      lookahead == Some(closing) {
      ignore(self.advance_scalar(self.path))
      ignore(frames.pop())
      if document.projection is Some(projection) &&
        projection.depth == frames.length() + 1 {
        projection.depth = 0
      }
      if frame.discard {
        document.discard_child(frame.start.byte, frame.retired_bytes_at_open)
      } else {
        match frame.container {
          ArrayItems(items) =>
            document.completed = Some({
              value: Array(items),
              span: self.span(frame.start),
            })
          ObjectFields(fields, _) =>
            if document.projection is Some(projection) &&
              projection.depth == frames.length() &&
              projection.active_row is Some(row) {
              projection.active_row = None
              row.span = Some(self.span(frame.start))
              row.nodes = self.nodes - projection.element_start
              document.completed_projected_row = Some(row)
            } else {
              document.completed = Some({
                value: Object(fields),
                span: self.span(frame.start),
              })
            }
        }
      }
      continue
    }
    if frame.phase == AfterValue {
      if lookahead != Some(0x2c) {
        let issue = match frame.container {
          ArrayItems(_) => ExpectedArraySeparator
          ObjectFields(_, _) => ExpectedObjectSeparator
        }
        self.fail(issue, self.path)
      }
      ignore(self.advance_scalar(self.path))
      frame.phase = Next
      continue
    }
    match frame.container {
      ArrayItems(_) => {
        if document.projection is Some(projection) &&
          projection.depth == frames.length() {
          projection.element_start = self.nodes
        }
        self.path.push(Index(frame.next_index))
      }
      ObjectFields(_, _) => {
        document.string = Some((self.start_string(self.path, key=true), true))
        continue
      }
    }
    frame.phase = Waiting
    document.need_value = true
  }
  None
}

///|
fn JsonDocument::finish_scalar(
  document : JsonDocument,
  value : Value,
  start : Point,
) -> Unit {
  let parser = document.parser
  if document.discard_value {
    document.discard_child(
      start.byte,
      parser.projection_window.unwrap().retired_bytes,
    )
  } else {
    document.finish_leaf(value, parser.span(start))
  }
}

///|
fn Frame::append_json_projected_field(
  frame : Frame,
  row : JsonProjectedRow,
  value : Value,
  span : Span,
  text_bytes : Int32?,
) -> Unit {
  let (key, key_span) = frame.key.unwrap()
  row.fields.push({ key, key_span, value, span, text_bytes, })
}

///|
fn JsonDocument::finish_leaf(
  document : JsonDocument,
  value : Value,
  span : Span,
) -> Unit {
  if document.active_projected_object() is Some(row) {
    document.frames
    .last()
    .unwrap()
    .append_json_projected_field(row, value, span, None)
    document.completed_projected_field = true
  } else {
    document.completed = Some({ value, span, })
  }
}

///|
fn JsonDocument::active_projected_object(
  document : JsonDocument,
) -> JsonProjectedRow? {
  if document.projection is Some(projection) &&
    projection.active_row is Some(_) &&
    document.frames.length() == projection.depth + 1 {
    projection.active_row
  } else {
    None
  }
}
