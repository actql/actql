///|
test "event clock encoding preserves timestamp payload without fabricating a numeric field" {
  for
    (kind, encoding) in [
      (@value.NumberType, @carrier_contract.Milliseconds),
      (@value.TimestampType, @carrier_contract.UtcTimestamp),
    ] {
    let clock = @value.primitive(kind, nullable=false)
    let records = @carrier_contract.rows(
      [
        (
          @row.Unqualified("id"),
          Some(@value.primitive(NumberType, nullable=false)),
        ),
        (@row.Unqualified("occurred_at"), Some(clock)),
      ],
      field_set=Closed,
      max_fields=2,
      max_name_bytes=100,
    ).unwrap()
    guard @carrier_contract.events(
        records,
        id=Unqualified("id"),
        time=Unqualified("occurred_at"),
      ).unwrap()
      is EventValue(e) else {
      abort("events")
    }
    assert_eq(@carrier_contract.event_clock_encoding(e), encoding)
    assert_true(
      @value.type_equal(
        @carrier_contract.event_time(e).contract.unwrap(),
        clock,
        10,
      ),
    )
    assert_eq(@carrier_contract.event_identity(e).name, Unqualified("id"))
    assert_true(
      @carrier_contract.lookup(
        @carrier_contract.event_records(e),
        Unqualified("event_time_ms"),
      )
      is Absent,
    )
    assert_eq(
      @carrier_contract.field_count(@carrier_contract.event_records(e)),
      2,
    )
  }
}

///|
test "event identities preserve non-null comparable semantic domains" {
  let domains = [
    @value.primitive(StringType, nullable=false),
    @value.primitive(NumberType, nullable=false),
    @value.primitive(BooleanType, nullable=false),
    @value.primitive(DateType, nullable=false),
    @value.primitive(TimestampType, nullable=false),
    @value.decimal_contract(38, 19, nullable=false).unwrap(),
    @value.primitive(JsonType, nullable=false),
    @value.vector_contract(3, nullable=false).unwrap(),
    @value.array_contract(
      @value.primitive(NumberType, nullable=false),
      nullable=false,
    ).unwrap(),
    @value.object_contract([], nullable=false, max_fields=0, max_name_bytes=0).unwrap(),
  ]
  for i in 0..<domains.length() {
    let domain = domains[i]
    for nullable in [false, true] {
      let contract = @value.with_nullability(domain, nullable)
      let id = @row.Unqualified("id")
      let time = @row.Unqualified("at")
      let records = @carrier_contract.rows(
        [
          (id, Some(contract)),
          (time, Some(@value.primitive(NumberType, nullable=false))),
        ],
        field_set=Closed,
        max_fields=2,
        max_name_bytes=4,
      ).unwrap()
      let result = @carrier_contract.events(records, id~, time~)
      if !nullable && i < 6 {
        guard result.unwrap() is EventValue(e) else { fail("expected events") }
        assert_true(
          @value.type_equal(e.identity.contract.unwrap(), contract, 100),
        )
      } else {
        assert_eq(result.unwrap_err(), InvalidRole(id))
      }
    }
  }
}

///|
test "unknown carriers retain kind and are not coerced into relation schemas" {
  let kinds : Array[@carrier_contract.Kind] = [
    RelationKind,
    GraphKind,
    EventsKind,
    VectorsKind,
  ]
  for k in kinds {
    let carrier = @carrier_contract.unknown_carrier(k)
    assert_eq(@carrier_contract.kind(carrier), k)
    assert_eq(
      @carrier_contract.relation_rows(carrier) is Some(_),
      k == RelationKind,
    )
  }
}

///|
test "definition label domains are owned canonical sets, not graph data evidence" {
  let id = @value.primitive(StringType, nullable=false)
  let empty = @carrier_contract.rows(
    [],
    field_set=Closed,
    max_fields=0,
    max_name_bytes=0,
  ).unwrap()
  let labels = ["z", "a"]
  let definition = @carrier_contract.graph_node_definition(
    "N",
    [id],
    empty,
    labels,
    max_fields=2,
    max_name_bytes=3,
  ).unwrap()
  labels.clear()
  assert_eq(@carrier_contract.graph_element_definition_labels(definition), [
    "a", "z",
  ])
  let copy = @carrier_contract.graph_element_definition_labels(definition)
  copy.clear()
  assert_eq(@carrier_contract.graph_element_definition_labels(definition), [
    "a", "z",
  ])
  assert_true(
    @carrier_contract.graph_node_definition(
      "N",
      [id],
      empty,
      ["a", "a"],
      max_fields=2,
      max_name_bytes=3,
    )
    is Err(DuplicateLabel),
  )
  assert_true(
    @carrier_contract.graph_node_definition(
      "N",
      [id],
      empty,
      ["e\u{301}"],
      max_fields=1,
      max_name_bytes=4,
    )
    is Err(InvalidLabel),
  )
  assert_true(
    @carrier_contract.graph_node_definition(
      "N",
      [id],
      empty,
      ["a"],
      max_fields=0,
      max_name_bytes=2,
    )
    is Err(LimitExceeded),
  )
}

///|
test "events require a known clock encoding and preserve unknown payload evidence" {
  let id = @row.Unqualified("id")
  let clock = @row.Unqualified("time")
  let fields = @carrier_contract.rows(
    [
      (id, Some(@value.primitive(StringType, nullable=false))),
      (clock, Some(@value.primitive(NumberType, nullable=false))),
    ],
    field_set=Open,
    max_fields=2,
    max_name_bytes=6,
  ).unwrap()
  guard @carrier_contract.events(fields, id~, time=clock).unwrap()
    is EventValue(e) else {
    abort("event kind")
  }
  assert_true(
    @carrier_contract.lookup(e.records, @row.Unqualified("payload")) is Unknown,
  )
  assert_true(
    @carrier_contract.events(@carrier_contract.unknown_rows(), id~, time=clock)
    is Err(UnknownRole(_)),
  )
  let timestamp = @carrier_contract.rows(
    [
      (id, Some(@value.primitive(StringType, nullable=false))),
      (clock, Some(@value.primitive(TimestampType, nullable=false))),
    ],
    field_set=Closed,
    max_fields=2,
    max_name_bytes=6,
  ).unwrap()
  guard @carrier_contract.events(timestamp, id~, time=clock).unwrap()
    is EventValue(t) else {
    abort("event kind")
  }
  assert_eq(t.clock_encoding, @carrier_contract.UtcTimestamp)
}

///|
test "vector contracts retain ordered tuple identity and checked dimension" {
  let a = @row.Unqualified("a")
  let b = @row.Unqualified("b")
  let v = @row.Unqualified("v")
  let rows = @carrier_contract.rows(
    [
      (a, Some(@value.primitive(StringType, nullable=false))),
      (b, Some(@value.primitive(NumberType, nullable=false))),
      (v, Some(@value.vector_contract(3, nullable=false).unwrap())),
    ],
    field_set=Closed,
    max_fields=3,
    max_name_bytes=3,
  ).unwrap()
  let ids = [b, a]
  guard @carrier_contract.vectors(
      rows,
      ids~,
      components=v,
      max_identity_fields=2,
    ).unwrap()
    is VectorValue(vector) else {
    abort("vector kind")
  }
  ids.clear()
  assert_eq(@carrier_contract.vector_dimensions(vector), 3)
  assert_eq(@carrier_contract.vector_identities(vector).map(f => f.name), [b, a])
  let copy = @carrier_contract.vector_identities(vector)
  copy.clear()
  assert_eq(@carrier_contract.vector_identities(vector).length(), 2)
  assert_true(
    @carrier_contract.vectors(
      rows,
      ids=[a, a],
      components=v,
      max_identity_fields=2,
    )
    is Err(DuplicateRole(_)),
  )
  assert_true(
    @carrier_contract.vectors(rows, ids=[], components=v, max_identity_fields=2)
    is Err(InvalidIdentity),
  )
  assert_true(
    @carrier_contract.vectors(
      rows,
      ids=[a],
      components=v,
      max_identity_fields=0,
    )
    is Err(LimitExceeded),
  )
}
