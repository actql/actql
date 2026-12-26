///|
fn local_mixed_values_document(
  left_rows : Int32,
  right_rows : Int32,
  wide_text : Bool,
) -> String {
  let number : Json = { "type": "number", "nullable": false }
  let label = if wide_text { "東京".repeat(45) } else { "東京" }
  let left : Json = {
    "as": "l",
    "values": {
      "schema": {
        "id": number,
        "label": { "type": "string", "nullable": false },
        "money": {
          "type": "decimal",
          "nullable": false,
          "precision": 8,
          "scale": 2,
        },
        "occurred": { "type": "timestamp", "nullable": false },
      },
      "rows": Json::array(
        Array::makei(left_rows, id => {
          "id": Json::number(id.to_double()),
          "label": Json::string(label),
          "money": "9.25",
          "occurred": "2026-12-23T00:04:09.000Z",
        }),
      ),
    },
  }
  let right : Json = {
    "as": "r",
    "values": {
      "schema": {
        "id": number,
        "optional": { "type": "number", "nullable": true },
      },
      "rows": Json::array(
        Array::makei(right_rows, id => {
          let value = Json::number(id.to_double())
          {
            "id": value,
            "optional": if id % 2 == 0 {
              Json::null()
            } else {
              value
            },
          }
        }),
      ),
    },
  }
  let select : Map[String, Json] = {
    "a": "left.id",
    "b": "right.id",
    "c": "left.label",
    "d": "left.money",
    "e": "left.occurred",
    "f": "right.optional",
  }
  let fields : Array[Json] = ["a", "b", "c", "d", "e", "f"]
  for index in 6..<20 {
    let name = (97 + index).unsafe_to_char().to_string()
    fields.push(Json::string(name))
    select[name] = if index == 6 {
      "left.label"
    } else if index % 2 == 1 {
      "left.id"
    } else {
      "right.id"
    }
  }
  let document : Json = {
    "version": "actql/0.1",
    "id": "mixed-materialization",
    "stages": [
      {
        "id": "main",
        "inputs": {},
        "steps": [
          left,
          right,
          {
            "as": "product",
            "from": "l",
            "cross_join": { "with": "r", "select": Json::object(select) },
          },
        ],
        "results": {
          "rows": { "from": "product", "fields": Json::array(fields) },
        },
      },
    ],
    "results": { "answer": { "from": { "stage": "main", "result": "rows" } } },
  }
  document.stringify()
}

///|
test "mixed Values cross the old aggregate limits on their original Local ledger" {
  mixed_values_materialization_case(32, 64, true)
}

///|
fn mixed_values_materialization_case(
  left : Int32,
  right : Int32,
  wide_text : Bool,
  occupied~ : Bool = false,
) -> Unit raise {
  let document = local_mixed_values_document(left, right, wide_text)
  let environment = collection_capacity_selected_environment(
    client_local_materialized_row_ceiling(client_local_resource_policy()).unwrap(),
  )
  let prepared = @publication_host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let original = prepare_installed_managed_source_free_with_contracts(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=false,
    provider_factory=_ => [],
  ).unwrap()
  assert_true(
    original.limits.retained_bytes < client_local_retained_byte_ceiling(),
  )
  assert_true(
    original.limits.execution_bytes < client_local_execution_byte_ceiling(),
  )
  let ledger = @resources.create_ledger({
    ..original.limits,
    retained_bytes: client_local_retained_byte_ceiling(),
    execution_bytes: client_local_execution_byte_ceiling(),
  }).unwrap()
  let setup = open_checked_local_host(
    prepared,
    None,
    contracts,
    assets.values,
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(assets.fragment),
    ordered_body=assets.ordered,
    retained_output=false,
    acquisition_ledger=Some(ledger),
    source_free_preparation=Some(original),
  ).unwrap()
  let blocker = if occupied {
    Some(
      @resources.reserve_capacity(
        ledger,
        client_local_retained_byte_ceiling() -
        original.limits.retained_bytes -
        100000L,
        0L,
      ).unwrap(),
    )
  } else {
    None
  }
  let result = execute_source_free_local_tasks_guarded(setup, 64, 1000000, () => {
    true
  })
  match result {
    Ok(output) => {
      assert_false(occupied)
      let rows = output.rows().unwrap()
      assert_eq(rows.length(), left * right)
      let seen = FixedArray::make(rows.length(), false)
      for row in rows {
        guard @json.parse(row) is Object(fields) &&
          fields["a"] is Number(l, ..) &&
          fields["b"] is Number(r, ..) else {
          fail("admitted mixed row")
        }
        assert_eq(fields.length(), 20)
        let index = l.to_int() * right + r.to_int()
        assert_false(seen[index])
        seen[index] = true
        assert_eq(
          fields["c"],
          Json::string(if wide_text { "東京".repeat(45) } else { "東京" }),
        )
        assert_eq(fields["d"], Json::string("9.25"))
        assert_eq(fields["e"], Json::string("2026-12-23T00:04:09.000Z"))
        assert_eq(
          fields["f"],
          if r.to_int() % 2 == 0 {
            Json::null()
          } else {
            Json::number(r)
          },
        )
        for column in 6..<20 {
          let key = (97 + column).unsafe_to_char().to_string()
          let value = if column == 6 {
            fields["c"]
          } else if column % 2 == 1 {
            fields["a"]
          } else {
            fields["b"]
          }
          assert_eq(fields[key], value)
        }
      }
      assert_true(output.close())
    }
    Err(failure) => {
      let issue = local_values_execution_failure_issue(failure)
      assert_true(retry_local_values_execution_failure_cleanup(failure))
      match issue {
        Driver(original) if occupied &&
          @local_driver.local_managed_failure_budget(original)
          is Some(Memory(RetainedMemory, requested~, remaining~, limit~)) => {
          assert_true(requested > remaining)
          assert_eq(limit, client_local_retained_byte_ceiling())
        }
        _ =>
          fail(
            match issue {
              Driver(original) =>
                @local_driver.local_managed_failure_cause(original).unwrap_or(
                  "driver",
                )
              Estimate(_) => "estimate"
              FinalizationLimit => "finalization limit"
              _ => "Local execution"
            },
          )
      }
    }
  }
  if blocker is Some(reservation) {
    @resources.settle_capacity(ledger, reservation).unwrap()
  }
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "mixed Values materialize 100000 rows with 20 fields under the ordinary ledger" {
  // Two 270-byte text projections per row yield 54,000,000 bytes of Text.
  // Keep the input document small and cross the former quote in the output.
  mixed_values_materialization_case(100, 1000, true)
}

///|
test "mixed Values name the original capacity deficit and return their Task" {
  mixed_values_materialization_case(32, 64, true, occupied=true)
}
