///|
fn parsed(bindings : String) -> @stage.Program {
  @stage.parse(
    "{\"version\":\"actql/0.1\",\"id\":\"p\"" +
    bindings +
    ",\"stages\":[{\"id\":\"a\",\"inputs\":{},\"steps\":[],\"results\":{\"r\":{}}}],\"results\":{\"out\":{\"from\":{\"stage\":\"a\",\"result\":\"r\"}}}}",
    {
      source: { max_input_bytes: 1000000, max_nodes: 100000, max_depth: 20000, },
      tree: {
        max_nodes: 100000,
        max_depth: 20000,
        max_string_bytes: 1000000,
        max_total_string_bytes: 1000000,
      },
      max_stages: 10,
    },
    format=Json,
  ).unwrap()
}

///|
fn caps() -> @binding_declarations.Limits {
  { max_bindings: 100, max_work: 1000000, }
}

///|
fn rendered(
  value : @binding_declarations.Declaration,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(10000, 100, 10)
  @binding_declarations.emit_declaration(value, writer)
  @encode.finish(writer)
}

///|
test "opaque declarations keep the source Program and distinct reference constraints" {
  let p = parsed(
    (
      #|,"bindings":{"z":{"type":"content_ref"},"a":{"type":"resource_ref","resource_kind":"drive.file","meta":{"note":"keep for diagnostics"}},"b":{"type":"content_ref","media_type":"application/pdf"}}
    ),
  )
  let ds = @binding_declarations.prepare(p, caps()).unwrap()
  assert_true(physical_equal(@binding_declarations.program(ds), p))
  assert_eq(@binding_declarations.count(ds), 3)
  assert_eq(@binding_declarations.at(ds, 0).unwrap().name, "a")
  assert_eq(@binding_declarations.at(ds, 1).unwrap().name, "b")
  assert_eq(@binding_declarations.at(ds, 2).unwrap().name, "z")
  assert_eq(
    @binding_declarations.find(ds, "a").unwrap().constraint,
    Resource("drive.file"),
  )
  assert_eq(
    @binding_declarations.find(ds, "b").unwrap().constraint,
    Content(Some("application/pdf")),
  )
  assert_eq(
    @binding_declarations.find(ds, "z").unwrap().constraint,
    Content(None),
  )
  assert_true(@binding_declarations.find(ds, "missing") is None)
  assert_true(@binding_declarations.find(ds, "A") is None)
  assert_true(@binding_declarations.at(ds, -1) is None)
  assert_true(@binding_declarations.at(ds, 3) is None)
  assert_eq(
    @decode.cursor_path(
      @binding_declarations.source(@binding_declarations.find(ds, "a").unwrap()),
    ),
    [Key("bindings"), Key("a")],
  )
  assert_true(
    @decode.lookup(
      @decode.open_object(
        @binding_declarations.source(
          @binding_declarations.find(ds, "a").unwrap(),
        ),
      ).unwrap(),
      "meta",
    )
    is Some(_),
  )
  assert_eq(
    rendered(@binding_declarations.find(ds, "a").unwrap()),
    "{\"resource_kind\":\"drive.file\",\"type\":\"resource_ref\"}",
  )
  assert_eq(
    rendered(@binding_declarations.find(ds, "b").unwrap()),
    "{\"media_type\":\"application/pdf\",\"type\":\"content_ref\"}",
  )
  assert_eq(
    rendered(@binding_declarations.find(ds, "z").unwrap()),
    "{\"type\":\"content_ref\"}",
  )
  assert_true(
    @binding_declarations.prepare(p, {
      ..caps(),
      max_work: @binding_declarations.work(ds),
    })
    is Ok(_),
  )
  assert_true(
    @binding_declarations.prepare(p, {
      ..caps(),
      max_work: @binding_declarations.work(ds) - 1,
    })
    is Err(WorkLimit),
  )
  assert_true(
    @binding_declarations.prepare(p, { ..caps(), max_bindings: 2, })
    is Err(BindingLimit),
  )
}

///|
test "binding declarations are closed and cannot introduce parameter defaults or nullability" {
  for
    declaration in [
      "{\"type\":\"number\"}", "{\"type\":\"resource_ref\"}", "{\"type\":\"resource_ref\",\"resource_kind\":\"\"}",
      "{\"type\":\"resource_ref\",\"resource_kind\":null}", "{\"type\":\"content_ref\",\"media_type\":\"\"}",
      "{\"type\":\"content_ref\",\"media_type\":null}", "{\"type\":\"content_ref\",\"nullable\":false}",
      "{\"type\":\"content_ref\",\"default\":null}", "{\"type\":\"content_ref\",\"resource_kind\":\"x\"}",
      "null", "[]", "{}",
    ] {
    assert_true(
      @binding_declarations.prepare(
        parsed(",\"bindings\":{\"x\":" + declaration + "}"),
        caps(),
      )
      is Err(_),
    )
  }
  for name in ["1x", "x-y", "é", "x y"] {
    assert_true(
      @binding_declarations.prepare(
        parsed(",\"bindings\":{\"" + name + "\":{\"type\":\"content_ref\"}}"),
        caps(),
      )
      is Err(InvalidName(_)),
    )
  }
  assert_true(
    @binding_declarations.prepare(
      parsed(",\"bindings\":{\"_x1\":{\"type\":\"content_ref\"}}"),
      caps(),
    )
    is Ok(_),
  )
  let absent = @binding_declarations.prepare(parsed(""), {
    max_bindings: 0,
    max_work: 1,
  }).unwrap()
  assert_eq(@binding_declarations.count(absent), 0)
  assert_eq(@binding_declarations.work(absent), 1)
  assert_true(
    @binding_declarations.prepare(parsed(""), { max_bindings: -1, max_work: 1, })
    is Err(InvalidLimits),
  )
}

///|
test "binding annotation admission is bounded without recursive traversal" {
  for meta in ["{}", "null", "[]", "{\"actql_reserved\":true}"] {
    assert_true(
      @binding_declarations.prepare(
        parsed(
          ",\"bindings\":{\"x\":{\"type\":\"content_ref\",\"meta\":" +
          meta +
          "}}",
        ),
        caps(),
      )
      is Err(InvalidMetadata(_)),
    )
  }
  let deep = "[".repeat(10000) + "{\"actql_nested\":true}" + "]".repeat(10000)
  let p = parsed(
    ",\"bindings\":{\"x\":{\"type\":\"content_ref\",\"meta\":{\"data\":" +
    deep +
    "}}}",
  )
  let ds = @binding_declarations.prepare(p, caps()).unwrap()
  assert_eq(
    rendered(@binding_declarations.at(ds, 0).unwrap()),
    "{\"type\":\"content_ref\"}",
  )
  assert_true(
    @binding_declarations.prepare(p, {
      ..caps(),
      max_work: @binding_declarations.work(ds) - 1,
    })
    is Err(WorkLimit),
  )
}

///|
test "annotation-free binding output shares enclosing sink limits" {
  let ds = @binding_declarations.prepare(
    parsed(
      ",\"bindings\":{\"x\":{\"type\":\"resource_ref\",\"resource_kind\":\"é😀\"}}",
    ),
    caps(),
  ).unwrap()
  let declaration = @binding_declarations.at(ds, 0).unwrap()
  for bytes in 0..<80 {
    for nodes in 0..<6 {
      for depth in 0..<4 {
        let outcomes = []
        for kind in 0..<3 {
          let ok = try {
            let writer = if kind == 0 {
              @encode.writer(bytes, nodes, depth)
            } else if kind == 1 {
              @encode.measuring_writer(bytes, nodes, depth)
            } else {
              @encode.hashing_writer(bytes, nodes, depth)
            }
            @encode.begin_array(writer)
            @binding_declarations.emit_declaration(declaration, writer)
            @encode.end_array(writer)
            if kind == 0 {
              ignore(@encode.finish(writer))
            } else if kind == 1 {
              ignore(@encode.finish_measurement(writer))
            } else {
              ignore(@encode.finish_hash(writer))
            }
            true
          } catch {
            _ => false
          }
          outcomes.push(ok)
        }
        assert_eq(outcomes[0], outcomes[1])
        assert_eq(outcomes[1], outcomes[2])
      }
    }
  }
}
