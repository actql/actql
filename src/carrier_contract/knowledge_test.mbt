///|
test "unknown and absent fields are distinct from present untyped fields" {
  let name = @row.Unqualified("x")
  assert_true(
    @carrier_contract.lookup(@carrier_contract.unknown_rows(), name) is Unknown,
  )
  let open = @carrier_contract.rows(
    [(name, None)],
    field_set=Open,
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  assert_true(
    @carrier_contract.lookup(open, name) is Present({ contract: None, .. }),
  )
  assert_true(
    @carrier_contract.lookup(open, @row.Unqualified("other")) is Unknown,
  )
  assert_true(@carrier_contract.complete_schema(open) is None)
  let closed = @carrier_contract.rows(
    [(name, None)],
    field_set=Closed,
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  assert_true(
    @carrier_contract.lookup(closed, name) is Present({ contract: None, .. }),
  )
  assert_true(
    @carrier_contract.lookup(closed, @row.Unqualified("other")) is Absent,
  )
  assert_true(@carrier_contract.complete_schema(closed) is None)
}

///|
test "complete names alone never infer types and open known types never close rows" {
  let number = @value.primitive(NumberType, nullable=false)
  let input = [(@row.Unqualified("x"), Some(number))]
  let open = @carrier_contract.rows(
    input,
    field_set=Open,
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  assert_true(@carrier_contract.complete_schema(open) is None)
  let closed = @carrier_contract.rows(
    input,
    field_set=Closed,
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  let schema = @carrier_contract.complete_schema(closed).unwrap()
  assert_eq(@row.field_count(schema), 1)
  assert_true(
    @row.lookup(schema, @row.Unqualified("x"))
    is Some({ shape: @value.Number, .. }),
  )
  assert_eq(
    @carrier_contract.field_set(@carrier_contract.typed_rows(schema)),
    Closed,
  )
  assert_true(
    @carrier_contract.lookup(
      @carrier_contract.typed_rows(schema),
      @row.Unqualified("z"),
    )
    is Absent,
  )
}

///|
test "empty closed rows are typed but empty open rows remain unknown" {
  let closed = @carrier_contract.rows(
    [],
    field_set=Closed,
    max_fields=0,
    max_name_bytes=0,
  ).unwrap()
  assert_eq(
    @row.field_count(@carrier_contract.complete_schema(closed).unwrap()),
    0,
  )
  assert_eq(@carrier_contract.field_count(closed), 0)
  assert_true(@carrier_contract.field_at(closed, 0) is None)
  assert_true(@carrier_contract.field_at(closed, -1) is None)
  assert_true(
    @carrier_contract.complete_schema(@carrier_contract.unknown_rows()) is None,
  )
}

///|
test "partial field names use exact existing admission and budgets" {
  let qualified = @row.Qualified(Left, "id")
  assert_true(
    @carrier_contract.rows(
      [(qualified, None)],
      field_set=Open,
      max_fields=1,
      max_name_bytes=6,
    )
    is Err(@row.LimitExceeded),
  )
  let partial = @carrier_contract.rows(
    [(qualified, None)],
    field_set=Open,
    max_fields=1,
    max_name_bytes=7,
  ).unwrap()
  assert_true(@carrier_contract.lookup(partial, qualified) is Present(_))
  assert_true(
    @carrier_contract.lookup(partial, @row.Unqualified("left.id")) is Unknown,
  )
  assert_true(
    @carrier_contract.rows(
      [(@row.Unqualified("left.id"), None)],
      field_set=Open,
      max_fields=1,
      max_name_bytes=7,
    )
    is Err(@row.InvalidField(_, _)),
  )
  assert_true(
    @carrier_contract.rows(
      [(qualified, None), (qualified, None)],
      field_set=Open,
      max_fields=2,
      max_name_bytes=14,
    )
    is Err(@row.DuplicateField(_)),
  )
  assert_true(
    @carrier_contract.rows([], field_set=Open, max_fields=-1, max_name_bytes=0)
    is Err(@row.InvalidLimits),
  )
  assert_true(
    @carrier_contract.rows(
      [(qualified, None)],
      field_set=Open,
      max_fields=0,
      max_name_bytes=7,
    )
    is Err(@row.LimitExceeded),
  )
}

///|
test "field collections are detached and preserve canonical order" {
  let input : Array[(@row.FieldName, @value.Contract?)] = [
    (@row.Unqualified("z"), None),
    (@row.Unqualified("a"), None),
  ]
  let knowledge = @carrier_contract.rows(
    input,
    field_set=Open,
    max_fields=2,
    max_name_bytes=2,
  ).unwrap()
  input.clear()
  let output = @carrier_contract.fields(knowledge)
  assert_eq(output[0].name, @row.Unqualified("a"))
  output.clear()
  assert_eq(@carrier_contract.field_count(knowledge), 2)
  assert_eq(
    @carrier_contract.field_at(knowledge, 1).unwrap().name,
    @row.Unqualified("z"),
  )
}

///|
test "wide incomplete schemas and deep shared child contracts" {
  let input : Array[(@row.FieldName, @value.Contract?)] = []
  for i in 0..<10000 {
    input.push((@row.Unqualified("f" + i.to_string()), None))
  }
  let knowledge = @carrier_contract.rows(
    input,
    field_set=Open,
    max_fields=10000,
    max_name_bytes=50000,
  ).unwrap()
  assert_eq(@carrier_contract.field_count(knowledge), 10000)
  for i in 0..<10000 {
    assert_true(
      @carrier_contract.lookup(knowledge, @row.Unqualified("f" + i.to_string()))
      is Present({ contract: None, .. }),
    )
  }
  let mut child = @value.primitive(NumberType, nullable=false)
  for _ in 0..<10000 {
    child = @value.array_contract(child, nullable=false).unwrap()
  }
  let deep = @carrier_contract.rows(
    [(@row.Unqualified("deep"), Some(child))],
    field_set=Closed,
    max_fields=1,
    max_name_bytes=4,
  ).unwrap()
  assert_true(@carrier_contract.complete_schema(deep) is Some(_))
}

///|
test "closed typed knowledge does not imply row-total presence" {
  let schema = @row.from_presence_fields(
    [
      (
        Unqualified("p"),
        @value.primitive(NumberType, nullable=true),
        Conditional,
      ),
    ],
    max_fields=1,
    max_name_bytes=1,
  ).unwrap()
  let knowledge = @carrier_contract.typed_rows(schema)
  assert_eq(@carrier_contract.field_set(knowledge), Closed)
  let field = @carrier_contract.field_at(knowledge, 0).unwrap()
  assert_eq(field.presence, @row.Conditional)
  assert_true(field.contract.unwrap().nullable)
  assert_true(
    !@row.all_fields_required(
      @carrier_contract.complete_schema(knowledge).unwrap(),
    ),
  )
  assert_true(
    @carrier_contract.lookup(knowledge, Unqualified("other")) is Absent,
  )
}
