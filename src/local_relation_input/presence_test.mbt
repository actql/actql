///|
test "snapshot schema agreement retains conditional presence without weakening author assertions" {
  let schema = @schema.from_presence_fields(
    [
      (
        Unqualified("id"),
        @contract.primitive(NumberType, nullable=false),
        Required,
      ),
      (
        Unqualified("p"),
        @contract.primitive(NumberType, nullable=true),
        Conditional,
      ),
    ],
    max_fields=2,
    max_name_bytes=3,
  ).unwrap()
  let unknown = @local_relation_input.read(
    cursor("{\"carrier\":\"relation\"}"),
    caps(),
  ).unwrap()
  let agreement = @local_relation_input.check_schema(unknown, schema, caps()).unwrap()
  assert_true(
    physical_equal(@local_relation_input.supplied_schema(agreement), schema),
  )
  assert_eq(
    @schema.lookup_reference(
      @local_relation_input.supplied_schema(agreement),
      "p",
    ).unwrap().presence,
    Conditional,
  )
  let required = @local_relation_input.read(
    cursor(
      "{\"carrier\":\"relation\",\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false},\"p\":{\"type\":\"number\",\"nullable\":true}}}",
    ),
    caps(),
  ).unwrap()
  assert_true(
    @local_relation_input.check_schema(required, schema, caps())
    is Err(TypeMismatch),
  )
  let ordered = @local_relation_input.read(
    cursor(
      "{\"carrier\":\"relation\",\"duplicates\":{\"first_by_order\":{\"order_by\":[{\"p\":\"asc\"}]}}}",
    ),
    caps(),
  ).unwrap()
  assert_true(
    @local_relation_input.check_schema(ordered, schema, caps())
    is Err(InvalidOrderField("p")),
  )
  assert_true(
    @local_relation_input.check_schema(unknown, schema, {
      ..caps(),
      max_nodes: 1,
    })
    is Err(BudgetExceeded),
  )
}
