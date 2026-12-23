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
  mut need_value : Bool
  mut completed : Node?
  mut string : (JsonString, Bool)?
  mut projection : JsonArrayProjection?
}

///|
/// The selected array keeps its position in the enclosing syntax. Only its
/// current element is materialized. Its index still belongs to parse errors.
priv struct JsonArrayProjection {
  path : Array[String]
  mut depth : Int32
  mut index : Int32
  mut element_start : Int32
  mut consumed_through : Int32
  mut item : Node?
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
    need_value: true,
    completed: None,
    string: None,
    projection: None,
  }
}

///|
fn json_array_projection_path_matches(
  path : Array[PathSegment],
  selected : Array[String],
) -> Bool {
  if path.length() != selected.length() {
    return false
  }
  for index in 0..<path.length() {
    if path[index] != Key(selected[index]) {
      return false
    }
  }
  true
}

///|
/// One parser transition. Lexical leaves use the same bounded scalar readers;
/// no container subtree is parsed by a single transition.
fn JsonDocument::step(document : JsonDocument) -> Node? raise ParseAbort {
  let self = document.parser
  let frames = document.frames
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
        parent.key = Some((text, span))
        parent.phase = BeforeColon
      } else {
        document.completed = Some({ value: String(text), span, })
      }
    }
    return None
  }
  // Every branch below that advances the input returns from this transition.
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
    return None
  }
  if frames.length() > 0 && frames[frames.length() - 1].phase == BeforeColon {
    if lookahead != Some(0x3a) {
      self.fail(ExpectedColon, self.path)
    }
    ignore(self.advance_scalar(self.path))
    frames[frames.length() - 1].phase = Waiting
    document.need_value = true
    return None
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
    match lookahead {
      Some(0x5b) | Some(0x7b) => {
        if frames.length() >= self.limits.max_depth {
          self.fail(DepthLimit, self.path)
        }
        self.deepest = Int32::max(self.deepest, frames.length() + 1)
        let container = if lookahead == Some(0x5b) {
          if document.projection is Some(projection) &&
            json_array_projection_path_matches(self.path, projection.path) {
            projection.depth = frames.length() + 1
            projection.consumed_through = self.byte_offset + 1
          }
          ArrayItems([])
        } else {
          ObjectFields([], @shape.key_admission())
        }
        ignore(self.advance_scalar(self.path))
        frames.push({
          start,
          container,
          phase: First,
          key: None,
          skip_key: false,
        })
      }
      Some(0x6e) => {
        self.consume_literal("null", self.path)
        document.completed = Some({ value: Null, span: self.span(start), })
      }
      Some(0x74) => {
        self.consume_literal("true", self.path)
        document.completed = Some({ value: Bool(true), span: self.span(start), })
      }
      Some(0x66) => {
        self.consume_literal("false", self.path)
        document.completed = Some({
          value: Bool(false),
          span: self.span(start),
        })
      }
      Some(0x22) => {
        document.string = Some((self.start_string(self.path), false))
        return None
      }
      Some(unit) if unit == 0x2d || is_digit(unit) =>
        document.completed = Some(self.parse_number(self.path))
      None => self.fail(UnexpectedEnd, self.path)
      _ => self.fail(UnexpectedToken, self.path)
    }
    // Consume a following gap before visiting a new container's first item
    // or attaching a scalar and inspecting its parent's closing delimiter.
    return None
  }
  if document.completed is Some(node) {
    if frames.is_empty() {
      if lookahead != None {
        self.fail(TrailingContent, self.path)
      }
      return Some(node)
    }
    let parent = frames[frames.length() - 1]
    let mut yielded = false
    match parent.container {
      ArrayItems(items) =>
        if document.projection is Some(projection) &&
          projection.depth == frames.length() {
          projection.item = Some(node)
          projection.index += 1
          // Ignore delimiters/whitespace already consumed between items. The
          // enclosing document and current unconsumed item stay in the window.
          let window = self.projection_window.unwrap()
          window.retired_nodes += self.nodes - projection.element_start
          window.retired_bytes += self.byte_offset - projection.consumed_through
          projection.consumed_through = self.byte_offset
          yielded = true
        } else {
          items.push(node)
        }
      ObjectFields(fields, _) => {
        let (key, key_span) = parent.key.unwrap()
        if !parent.skip_key {
          fields.push({ key, key_span, value: node, })
        }
        parent.key = None
        parent.skip_key = false
      }
    }
    ignore(self.path.pop())
    parent.phase = AfterValue
    document.completed = None
    if yielded {
      return None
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
    let value = match frame.container {
      ArrayItems(items) => Array(items)
      ObjectFields(fields, _) => Object(fields)
    }
    document.completed = Some({ value, span: self.span(frame.start), })
    return None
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
    return None
  }
  match frame.container {
    ArrayItems(items) =>
      if document.projection is Some(projection) &&
        projection.depth == frames.length() {
        projection.element_start = self.nodes
        self.path.push(Index(projection.index))
      } else {
        self.path.push(Index(items.length()))
      }
    ObjectFields(_, _) => {
      document.string = Some((self.start_string(self.path, key=true), true))
      return None
    }
  }
  frame.phase = Waiting
  document.need_value = true
  None
}
