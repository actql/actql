///|
let arrow_scalar_schema =
  #|{"b":{"nullable":true,"type":"boolean"},"i":{"nullable":true,"type":"int64"},"n":{"nullable":true,"type":"number"},"s":{"nullable":true,"type":"string"}}

///|
test "saved Arrow projects exact primitives with ordered fields and explicit EOS" {
  let serializer = @run_publication.prepare_result_arrow_delivery(
    arrow_scalar_schema,
    ["s", "i", "b", "n"],
    { wire_bytes: 4096, nodes: 128, depth: 10, },
    { wire_bytes: 4096, nodes: 128, depth: 10, },
    1024,
  ).unwrap()
  let rows = [
    (
      #|{"b":true,"i":"9223372036854775807","n":1.5,"s":"\ufeff🌙\u0000"}
    ),
    (
      #|{"b":false,"i":"-9223372036854775808","n":-2.25,"s":""}
    ),
    (
      #|{"b":null,"i":null,"n":null,"s":null}
    ),
  ]
  let (batch, count) = serializer.batch(rows[:]).unwrap()
  assert_eq(count, 3)
  assert_eq(serializer.prefix()[:4], b"\xff\xff\xff\xff"[:])
  assert_eq(batch[:4], b"\xff\xff\xff\xff"[:])
  assert_eq(serializer.finish().unwrap(), b"\xff\xff\xff\xff\x00\x00\x00\x00")
}

///|
test "saved Arrow permits an empty stream and refuses unsupported schemas and overlarge rows" {
  let empty = @run_publication.prepare_result_arrow_delivery(
    arrow_scalar_schema,
    ["b", "i", "n", "s"],
    { wire_bytes: 4096, nodes: 128, depth: 10, },
    { wire_bytes: 4096, nodes: 128, depth: 10, },
    1024,
  ).unwrap()
  assert_eq(empty.finish().unwrap().length(), 8)
  assert_true(
    @run_publication.prepare_result_arrow_delivery(
      (
        #|{"j":{"nullable":true,"type":"json"}}
      ),
      ["j"],
      { wire_bytes: 4096, nodes: 128, depth: 10, },
      { wire_bytes: 4096, nodes: 128, depth: 10, },
      1024,
    )
    is Err(DeliverySerializationTypeMismatch("json")),
  )
  let too_large = (
      #|{"b":true,"i":"1","n":0,"s":"
    ) +
    "x".repeat(1024) +
    "\"}"
  assert_true(
    empty.batch([too_large][:]) is Err(DeliverySerializationOutputLimit),
  )
}

///|
test "saved Arrow splits funded input without losing or double-counting the held row" {
  let serializer = @run_publication.prepare_result_arrow_delivery(
    arrow_scalar_schema,
    ["b", "i", "n", "s"],
    { wire_bytes: 4096, nodes: 128, depth: 10, },
    { wire_bytes: 4096, nodes: 128, depth: 10, },
    640,
  ).unwrap()
  let row = (
      #|{"b":true,"i":"1","n":0,"s":"
    ) +
    "x".repeat(90) +
    "\"}"
  let rows = @run_publication.result_delivery_rows(serializer.prefix())
  fn advance() {
    rows.drive_result_delivery_batches(
      input => serializer.batch(input),
      () => serializer.finish(),
      @run_publication.DeliverySerializationInvalidRow,
    )
  }
  assert_true(advance() is Ok(DeliveryRowFraming(_)))
  assert_true(advance() is Ok(DeliveryRowInput))
  let pending = [row, row]
  rows.supply(pending[:])
  rows.end_input()
  assert_true(advance() is Ok(DeliveryRowBytes(_)))
  assert_eq(rows.row_count(), 1L)
  assert_true(advance() is Ok(DeliveryRowBytes(_)))
  assert_eq(rows.row_count(), 2L)
  assert_true(advance() is Ok(DeliveryRowFraming(_)))
  assert_true(rows.finished())
}
