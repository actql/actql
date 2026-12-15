///|
fn stored_publication_test_rows(
  fixture : CommitReadFixture,
) -> Map[String, String] {
  let rows : Map[String, String] = Map([])
  for original in fixture.originals {
    rows[@run_publication.publication_contract_identity(original)] = @run_publication.publication_contract_json(
      original,
    )
  }
  rows
}

///|
fn stored_publication_test_load(
  fixture : CommitReadFixture,
  read : (String) -> Result[String?, Int32],
  current : () -> Result[Unit, Int32],
  max_contracts~ : Int32 = 14,
  max_total_bytes~ : Int32 = 1048576,
  read_group~ : ((Array[String]) -> Result[Array[Result[Bytes?, Int32]], Int32])? = None,
  read_captured_run~ : ((String, Int32) -> Result[Bytes?, Int32])? = None,
  fund_capture~ : (
    Int32,
    (@run_publication.EffectPreviewIdentityConstructionInventory) -> Bool,
  )? = None,
) -> Result[
  @run_publication.PublicationCommitPreparation,
  @run_publication.StoredPublicationReadIssue[Int32],
] {
  let index = fixture.originals[7]
  let projected = @run_publication.project_public_index_read(index).unwrap()
  let key = @run_publication.publication_index_storage_key(
    index, 65536, 4096, 32,
  ).unwrap()
  let index_cid = @run_publication.publication_contract_identity(index)
  @run_publication.read_stored_effect_free_publication(
    projected.namespace_id,
    projected.authority_scope_cid,
    projected.run_definition_cid,
    (table, selected) => {
      if table == "public_index" && selected == key {
        Ok(Some(@utf8.encode(index_cid)))
      } else if table == "publication_contract" {
        read(selected).map(value => value.map(text => @utf8.encode(text)))
      } else {
        Err(74)
      }
    },
    current,
    max_contracts,
    max_total_bytes,
    65536,
    4096,
    32,
    32768,
    read_group~,
    read_captured_run~,
    fund_capture~,
  ).bind(value => {
    match value {
      Some(owner) => Ok(owner)
      None => Err(Missing(index_cid))
    }
  })
}

///|
test "stored publication admits a bounded prefix before requesting the rest of its phase" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  let index = @run_publication.publication_contract_identity(
    fixture.originals[7],
  )
  let mut pages = 0
  let requested : Map[String, Unit] = Map([])
  let owner = stored_publication_test_load(
    fixture,
    cid => if cid == index { Ok(rows.get(cid)) } else { Err(75) },
    () => Ok(()),
    read_group=Some(keys => {
      pages += 1
      let count = if pages == 1 { 3 } else { keys.length() }
      let bodies = []
      for ordinal in 0..<count {
        let key = keys[ordinal]
        if requested.contains(key) {
          return Err(76)
        }
        requested[key] = ()
        bodies.push(Ok(rows.get(key).map(text => @utf8.encode(text))))
      }
      Ok(bodies)
    }),
  ).unwrap()
  assert_eq(pages, 5)
  assert_eq(requested.length(), 13)
  commit_read_complete(owner, 64) |> ignore
  let view = owner.finish_view().unwrap()
  for ordinal in 0..<14 {
    assert_eq(
      @run_publication.publication_contract_json(
        owner.view_contract(view, ordinal).unwrap(),
      ),
      @run_publication.publication_contract_json(fixture.originals[ordinal]),
    )
  }
  owner.release_view(view).unwrap()
  fixture.preparation.cancel()
}

///|
test "stored publication reads and validates every original body before Result selection" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  let calls : Array[String] = []
  let mut checks = 0
  let owner = stored_publication_test_load(
    fixture,
    cid => {
      calls.push(cid)
      Ok(rows.get(cid))
    },
    () => {
      checks += 1
      Ok(())
    },
  ).unwrap()
  assert_eq(calls.length(), 14)
  // Entry, the index key, each actual contract body, and final return.
  assert_eq(checks, calls.length() + 3)
  for original in fixture.originals {
    assert_eq(
      calls
      .filter(cid => {
        cid == @run_publication.publication_contract_identity(original)
      })
      .length(),
      1,
    )
  }
  // A restarted process gets validated durable bodies, never a reconstructed
  // compiler/physical invocation or a pointer-equality substitute for them.
  commit_read_complete(owner, 64) |> ignore
  let view = owner.finish_view().unwrap()
  assert_eq(owner.view_count(view).unwrap(), 14)
  for index in 0..<14 {
    assert_eq(
      @run_publication.publication_contract_json(
        owner.view_contract(view, index).unwrap(),
      ),
      @run_publication.publication_contract_json(fixture.originals[index]),
    )
  }
  let stored_index = owner.view_contract(view, 7).unwrap()
  let request = owner.view_contract(view, 5).unwrap()
  let attempt = owner.view_contract(view, 6).unwrap()
  owner.begin_observed_commit(view, request, attempt, stored_index).unwrap()
  observed_commit_test_complete(owner, view, 64) |> ignore
  let selected = owner
    .observed_result_read_materials(view, "answer", 16)
    .unwrap()
  assert_eq(
    @run_publication.publication_contract_json(selected.manifest),
    @run_publication.publication_contract_json(fixture.originals[2]),
  )
  assert_eq(selected.read.result_name, "answer")
  owner.release_observed_commit(view).unwrap()
  owner.release_view(view).unwrap()
  fixture.preparation.cancel()
}

///|
test "stored publication refuses missing corrupt changed and foreign bodies without replacement" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  for original in fixture.originals {
    let missing = @run_publication.publication_contract_identity(original)
    assert_true(
      stored_publication_test_load(
        fixture,
        cid => Ok(if cid == missing { None } else { rows.get(cid) }),
        () => Ok(()),
      )
      is Err(Missing(cid)) &&
      cid == missing,
    )
  }
  let index_cid = @run_publication.publication_contract_identity(
    fixture.originals[7],
  )
  assert_true(
    stored_publication_test_load(
      fixture,
      cid => Ok(if cid == index_cid { Some("{}") } else { rows.get(cid) }),
      () => Ok(()),
    )
    is Err(Contract(_)),
  )
  let (foreign_attempt, _) = observed_commit_test_pair(fixture)
  let attempt_cid = @run_publication.publication_contract_identity(
    fixture.originals[6],
  )
  assert_true(
    stored_publication_test_load(
      fixture,
      cid => {
        Ok(
          if cid == attempt_cid {
            Some(@run_publication.publication_contract_json(foreign_attempt))
          } else {
            rows.get(cid)
          },
        )
      },
      () => Ok(()),
    )
    is Err(References),
  )
  let index = fixture.originals[7]
  let projected = @run_publication.project_public_index_read(index).unwrap()
  let mut reads = 0
  let refused : Result[
    @run_publication.PublicationCommitPreparation?,
    @run_publication.StoredPublicationReadIssue[Int32],
  ] = @run_publication.read_stored_effect_free_publication(
    projected.namespace_id,
    "invalid-scope",
    projected.run_definition_cid,
    (_, _) => {
      reads += 1
      Ok(None)
    },
    () => Ok(()),
    14,
    1048576,
    65536,
    4096,
    32,
    32768,
  )
  assert_true(refused is Err(References))
  assert_eq(reads, 0)
  fixture.preparation.cancel()
}

///|
test "stored publication preserves read and current errors and finite copy bounds" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  assert_true(
    stored_publication_test_load(fixture, _ => Err(71), () => Ok(()))
    is Err(Read(71)),
  )
  let mut reads = 0
  assert_true(
    stored_publication_test_load(
      fixture,
      cid => {
        reads += 1
        Ok(rows.get(cid))
      },
      () => Err(72),
    )
    is Err(Read(72)),
  )
  assert_eq(reads, 0)
  let mut active = true
  assert_true(
    stored_publication_test_load(
      fixture,
      cid => {
        active = false
        Ok(rows.get(cid))
      },
      () => if active { Ok(()) } else { Err(73) },
    )
    is Err(Read(73)),
  )
  assert_true(
    stored_publication_test_load(
      fixture,
      cid => Ok(rows.get(cid)),
      () => Ok(()),
      max_contracts=13,
    )
    is Err(Bounds),
  )
  assert_true(
    stored_publication_test_load(
      fixture,
      cid => Ok(rows.get(cid)),
      () => Ok(()),
      max_total_bytes=1,
    )
    is Err(Bounds),
  )
  fixture.preparation.cancel()
}

///|
test "stored publication distinguishes absent index from malformed or missing original body" {
  let fixture = commit_read_fixture()
  let index = fixture.originals[7]
  let projected = @run_publication.project_public_index_read(index).unwrap()
  let mut calls = 0
  fn inspect(
    read : (String, String) -> Result[Bytes?, Int32],
  ) -> Result[
    @run_publication.PublicationCommitPreparation?,
    @run_publication.StoredPublicationReadIssue[Int32],
  ] {
    @run_publication.read_stored_effect_free_publication(
      projected.namespace_id,
      projected.authority_scope_cid,
      projected.run_definition_cid,
      read,
      () => Ok(()),
      14,
      1048576,
      65536,
      4096,
      32,
      32768,
    )
  }
  assert_true(
    inspect((table, key) => {
      calls += 1
      if table != "public_index" ||
        key !=
        @run_publication.publication_index_storage_key(index, 65536, 4096, 32).unwrap() {
        return Err(75)
      }
      Ok(None)
    })
    is Ok(None),
  )
  assert_eq(calls, 1)
  assert_true(
    inspect((_, _) => Ok(Some(b"not-an-index-identity"))) is Err(References),
  )
  let cid = @run_publication.publication_contract_identity(index)
  assert_true(
    inspect((table, _) => {
      Ok(if table == "public_index" { Some(@utf8.encode(cid)) } else { None })
    })
    is Err(Missing(missing)) &&
    missing == cid,
  )
  assert_true(
    inspect((table, _) => {
      Ok(
        Some(if table == "public_index" { @utf8.encode(cid) } else { b"\xff" }),
      )
    })
    is Err(References),
  )
  fixture.preparation.cancel()
}

///|
test "stored publication refuses revocation in each physical contract read before another read" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  for revoked_at in 1..<=rows.length() {
    let mut reads = 0
    let result = stored_publication_test_load(
      fixture,
      cid => {
        reads += 1
        Ok(rows.get(cid))
      },
      () => if reads >= revoked_at { Err(73) } else { Ok(()) },
    )
    assert_true(result is Err(Read(73)))
    assert_eq(reads, revoked_at)
  }
  fixture.preparation.cancel()
}

///|
test "funded stored capture reads only the indexed original within remaining bytes" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  let capture = fixture.originals[4]
  assert_eq(@run_publication.publication_contract_name(capture), "captured_run")
  let capture_cid = @run_publication.publication_contract_identity(capture)
  let capture_body = @utf8.encode(
    @run_publication.publication_contract_json(capture),
  )
  let index_cid = @run_publication.publication_contract_identity(
    fixture.originals[7],
  )
  let max_total_bytes = 65536
  for mode in 0..<4 {
    let mut consumed = @utf8.encode(index_cid).length()
    let mut capture_calls = 0
    let mut ordinary_calls_after_capture = 0
    let mut current = true
    let outcome = stored_publication_test_load(
      fixture,
      cid => {
        guard cid != capture_cid else {
          abort("ordinary read copied the indexed Capture")
        }
        if capture_calls != 0 {
          ordinary_calls_after_capture += 1
        }
        let body = rows[cid]
        consumed += @utf8.encode(body).length()
        Ok(Some(body))
      },
      () => if current { Ok(()) } else { Err(78) },
      max_total_bytes~,
      read_captured_run=Some((cid, remaining) => {
        capture_calls += 1
        guard cid == capture_cid &&
          remaining == max_total_bytes - consumed &&
          remaining >= capture_body.length() else {
          abort("expected the indexed Capture and remaining graph extent")
        }
        match mode {
          0 => Ok(Some(capture_body))
          1 => Err(77)
          2 => {
            current = false
            Ok(Some(capture_body))
          }
          _ => Ok(Some(Bytes::make(remaining + 1, 0)))
        }
      }),
    )
    assert_eq(capture_calls, 1)
    match mode {
      0 => {
        let owner = outcome.unwrap()
        commit_read_complete(owner, 64) |> ignore
        let view = owner.finish_view().unwrap()
        assert_eq(
          @run_publication.publication_contract_json(
            owner.view_contract(view, 4).unwrap(),
          ),
          @run_publication.publication_contract_json(capture),
        )
        owner.release_view(view).unwrap()
      }
      1 => assert_true(outcome is Err(Read(77)))
      2 => assert_true(outcome is Err(Read(78)))
      _ => assert_true(outcome is Err(Bounds))
    }
    if mode != 0 {
      assert_eq(ordinary_calls_after_capture, 0)
    }
  }
  fixture.preparation.cancel()
}

///|
test "separately bounded stored Capture requires construction funding after its current read" {
  let fixture = commit_read_fixture()
  let rows = stored_publication_test_rows(fixture)
  let original = fixture.originals[4]
  let capture_cid = @run_publication.publication_contract_identity(original)
  let wire = @run_publication.publication_contract_json(original)
  let body = @utf8.encode(wire)
  let foreign_cid = "sha256:" + "0".repeat(64)
  let tampered = @utf8.encode(wire.replace(old=capture_cid, new=foreign_cid))
  assert_eq(tampered.length(), body.length())
  assert_true(tampered != body)
  let mut initial_quote = 0L
  for mode in 0..<5 {
    let extent = if mode == 2 { body.length() - 1 } else { body.length() }
    let mut capture_reads = 0
    let mut construction_calls = 0
    let mut later_reads = 0
    let mut current = true
    let outcome = stored_publication_test_load(
      fixture,
      cid => {
        guard cid != capture_cid else {
          abort("ordinary read copied the indexed Capture")
        }
        if capture_reads != 0 {
          later_reads += 1
        }
        Ok(rows.get(cid))
      },
      () => if current { Ok(()) } else { Err(79) },
      read_captured_run=Some((cid, limit) => {
        guard cid == capture_cid && limit == extent else {
          abort("expected the indexed Capture and its separate extent")
        }
        capture_reads += 1
        if mode == 3 {
          current = false
        }
        Ok(Some(if mode == 4 { tampered } else { body }))
      }),
      fund_capture=Some(
        (
          extent,
          inventory => {
            guard current &&
              capture_reads == 1 &&
              inventory.record_headers > 0L &&
              inventory.owned_wire_bytes >= body.length().to_int64() else {
              abort(
                "expected the funded constructor for the same current Capture",
              )
            }
            construction_calls += 1
            let units = inventory.record_headers +
              inventory.reference_slots +
              inventory.scalar_words +
              inventory.owned_utf16_units +
              inventory.owned_wire_bytes
            if mode == 0 {
              initial_quote = units
            }
            let available = if mode == 1 {
              initial_quote - 1L
            } else {
              initial_quote
            }
            units <= available
          },
        ),
      ),
    )
    assert_eq(capture_reads, 1)
    assert_eq(construction_calls, if mode < 2 || mode == 4 { 1 } else { 0 })
    if mode == 0 {
      let owner = outcome.unwrap()
      commit_read_complete(owner, 64) |> ignore
      let view = owner.finish_view().unwrap()
      assert_eq(
        @run_publication.publication_contract_identity(
          owner.view_contract(view, 4).unwrap(),
        ),
        capture_cid,
      )
      owner.release_view(view).unwrap()
    } else {
      assert_eq(later_reads, 0)
      assert_true(
        match mode {
          3 => outcome is Err(Read(79))
          4 => outcome is Err(Contract(IdentityMismatch))
          _ => outcome is Err(Bounds)
        },
      )
    }
  }
  fixture.preparation.cancel()
}

///|
test "deep and wide stored Capture construction refuses a one-byte short reservation" {
  let deep = "{\"a\":0,\"z\":".repeat(18) + "null" + "}".repeat(18)
  let fields : Array[String] = []
  for key in 100..<148 {
    fields.push("\"k" + key.to_string() + "\":0")
  }
  let wide = "{" + fields.join(",") + ",\"z\":" + deep + "}"
  let long_array = "{\"label\":\"数値\",\"values\":[" +
    "1,".repeat(10000) +
    "1]}"
  for value in [deep, wide, long_array] {
    let fixture = commit_read_fixture(row_count=2, json_value=Some(value))
    let rows = stored_publication_test_rows(fixture)
    let original = fixture.originals[4]
    let cid = @run_publication.publication_contract_identity(original)
    let wire = @run_publication.publication_contract_json(original)
    let body = @utf8.encode(wire)
    let mut exact = None
    for one_byte_short in [false, true] {
      let mut capture_reads = 0
      let mut reserve_calls = 0
      let mut later_reads = 0
      let outcome = stored_publication_test_load(
        fixture,
        key => {
          if capture_reads > 0 {
            later_reads += 1
          }
          Ok(rows.get(key))
        },
        () => Ok(()),
        read_captured_run=Some((key, limit) => {
          guard key == cid && limit == body.length() else {
            abort("expected the Capture selected by the index")
          }
          capture_reads += 1
          Ok(Some(body))
        }),
        fund_capture=Some(
          (
            body.length(),
            inventory => {
              reserve_calls += 1
              let needed = 16L * inventory.record_headers +
                8L * inventory.reference_slots +
                8L * inventory.scalar_words +
                2L * inventory.owned_utf16_units +
                inventory.owned_wire_bytes
              if !one_byte_short {
                exact = Some(needed)
              }
              let available = exact.unwrap() -
                (if one_byte_short { 1L } else { 0L })
              needed <= available
            },
          ),
        ),
      )
      assert_eq(capture_reads, 1)
      assert_eq(reserve_calls, 1)
      assert_true(exact.unwrap() > body.length().to_int64())
      if one_byte_short {
        assert_true(outcome is Err(Bounds))
        assert_eq(later_reads, 0)
      } else {
        let owner = outcome.unwrap()
        commit_read_complete(owner, 64) |> ignore
        let view = owner.finish_view().unwrap()
        let restored = owner.view_contract(view, 4).unwrap()
        assert_eq(@run_publication.publication_contract_identity(restored), cid)
        assert_eq(@run_publication.publication_contract_json(restored), wire)
        owner.release_view(view).unwrap()
      }
    }
    fixture.preparation.cancel()
  }
}
