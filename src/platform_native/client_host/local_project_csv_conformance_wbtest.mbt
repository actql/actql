///|
#cfg(target="js")
async test "CSV WHERE compares two text columns above 100 KB together on one row" {
  let text = "x".repeat(60000)
  check_project_csv_acquisition(
    @utf8.encode("id,lhs,rhs\n1,\{text},\{text}\n"),
    None,
    text_pair=true,
  )
}

///|
#cfg(target="js")
async test "installed project CSV answers the common acquisition cases" {
  check_project_csv_acquisition(b"id,score\n3,4\n2,-2\n1,4\n", None)
}

///|
#cfg(target="js")
async test "CSV Query filters all rows beyond the former 100 and 256 row boundaries" {
  let records = Array::makei(301, i => i.to_string() + "," + i.to_string())
  check_project_csv_acquisition(
    @utf8.encode("id,score\n" + records.join("\n") + "\n"),
    Some(records.length()),
  )
}

///|
#cfg(target="js")
async test "CSV Query retains every selected value across a wide filtered scan" {
  for count in [1000, 2155, 2156, 100000] {
    check_wide_csv_input(count)
  }
}

///|
#cfg(target="js")
async test "CSV Sequence preserves both filtered branches and repeated rows on the same input" {
  check_wide_csv_input(2000, sequence=true)
}

///|
#cfg(target="js")
async test "CSV acquisition and downstream expressions share the installed work policy" {
  check_csv_expression_input(Predicates)
}

///|
#cfg(target="js")
async test "CSV UNION ALL preserves work refusal, cancellation and all overlapping rows on the original Read" {
  check_csv_expression_input(OverlappingBranches)
}

///|
#cfg(target="js")
priv enum CsvExpressionCheck {
  Predicates
  OverlappingBranches
}

///|
#cfg(target="js")
async fn check_csv_expression_input(check : CsvExpressionCheck) -> Unit {
  let size = 100000
  let padded = n => if n < 10 { "0\{n}" } else { n.to_string() }
  let extra = Array::makei(16, i => "m" + padded(i))
  let header = "id,grp,tag,amount," + extra.join(",")
  let body = Array::makei(size, i => {
    let id = i + 1
    let rest = Array::makei(16, j => ((id + j * 7) % 101 - 50).to_string())
    "\{id},\{id%128},t\{padded(id%97)},\{id%997-498}," + rest.join(",")
  })
  check_project_csv_acquisition(
    @utf8.encode(header + "\n" + body.join("\n") + "\n"),
    Some(size),
    wide=Some(extra),
    predicates=Some(check),
  )
}

///|
#cfg(target="js")
async fn check_csv_predicates(
  journal : NativeLocalJournalCapture,
  site : NativeLocalSiteSources,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  size : Int32,
  expressions : CsvExpressionCheck,
) -> Unit {
  let project = "SELECT id, tag, amount FROM local.records WHERE "
  let filtered = project + "grp < 13"
  let ids = Array::makei(size, i => i + 1)
  let selected = ids.filter(i => i % 128 < 13)
  let ranked = selected.copy()
  ranked.sort_by((a, b) => {
    if a % 997 == b % 997 {
      a.compare(b)
    } else {
      (b % 997).compare(a % 997)
    }
  })
  let tag = id => if id % 97 < 10 { "t0\{id%97}" } else { "t\{id%97}" }
  let row = id => "\{id}:\{tag(id)}:\{id%997-498}"
  let counts = Array::make(13, 0)
  let sums = Array::make(13, 0)
  for id in selected {
    let g = id % 128
    counts[g] += 1
    sums[g] += id % 997 - 498
  }
  let distinct : Map[String, Bool] = Map([])
  for id in selected {
    distinct["\{id%128}:\{tag(id)}"] = true
  }
  let fields = ["id", "tag", "amount"]
  let cases = match expressions {
    OverlappingBranches => {
      let union = filtered + " UNION ALL " + project + "grp < 2"
      // Bound this Read by its input size. The work refusal must leave the
      // standard work and row allowances intact for a subsequent Read.
      let source_work = size * 100 - 1
      let limited = {
        ..site,
        describe: source => {
          (site.describe)(source).map(profile => {
            ..profile,
            input_limits: {
              ..profile.input_limits,
              retention: {
                ..profile.input_limits.retention,
                max_work: source_work,
              },
            },
          })
        },
      }
      let refused = installed_acquisition_rows(
        journal,
        limited,
        environment,
        publication,
        union,
        7,
        result_column="id",
      )
      guard refused
        is Err(
          (
            SiteReadFailure(ComputeCapacity(reason)),
            Some(ComputeCapacity(saved)),
          ),
        ) else {
        fail("expected the original residual execution limit")
      }
      assert_eq(
        reason, "The Source residual exceeded its execution input limit",
      )
      assert_eq(saved, reason)
      let cancelled = installed_acquisition_rows(
        journal,
        site,
        environment,
        publication,
        union,
        8,
        result_column="id",
        cancel=true,
      )
      assert_true(cancelled is Err((NeedsOriginalReconciliation, None)))
      [
        (
          union,
          fields,
          selected.map(row) + ids.filter(i => i % 128 < 2).map(row),
        ),
      ]
    }
    Predicates =>
      [
        (filtered, fields, selected.map(row)),
        (
          "SELECT grp, COUNT(*) AS n, SUM(amount) AS total FROM local.records WHERE grp < 13 GROUP BY grp",
          ["grp", "n", "total"],
          Array::makei(13, g => "\{g}:\{counts[g]}:\{sums[g]}"),
        ),
        (
          filtered + " ORDER BY amount DESC, id LIMIT 100",
          fields,
          Array::makei(100, i => row(ranked[i])),
        ),
        (
          "SELECT DISTINCT grp, tag FROM local.records WHERE grp < 13",
          ["grp", "tag"],
          distinct.keys().to_array(),
        ),
        (
          project + "grp IN (1, 3, 5)",
          fields,
          ids.filter(i => [1, 3, 5].contains(i % 128)).map(row),
        ),
        (
          project + "tag LIKE 't0%'",
          fields,
          ids.filter(i => i % 97 < 10).map(row),
        ),
      ]
  }
  for index, entry in cases {
    let (sql, columns, expected) = entry
    let rows = match
      installed_acquisition_rows(
        journal,
        site,
        environment,
        publication,
        sql,
        index,
        result_column=columns[0],
        prepare_evidence=expressions is OverlappingBranches,
      ) {
      Ok(rows) => rows
      Err((issue, _)) => {
        let (code, detail) = issue
          .response_diagnostic()
          .unwrap_or(("unknown", "no diagnostic"))
        fail("\{sql}: \{code} \{detail}")
      }
    }
    let actual = rows.map(wire => {
      guard @json.parse(wire) is Object(values) &&
        values.length() == columns.length() else {
        abort("invalid result row")
      }
      columns
      .map(name => {
        match (name, values.get(name)) {
          ("n", Some(Number(value, ..))) => value.to_string()
          ("n", _) => abort("expected numeric count")
          (_, Some(String(text))) => text
          _ => abort("expected string field in \{wire}")
        }
      })
      .join(":")
    })
    if !sql.contains("ORDER BY") {
      actual.sort()
      expected.sort()
    }
    assert_eq(actual.length(), expected.length())
    assert_true(actual == expected)
  }
}

///|
#cfg(target="js")
async test "a downstream filter consumes two complete bounded source relations" {
  let count = 128
  let body = sign => {
    let lines = Array::makei(count, i => "\{i+1},\{(i+1)*sign}")
    @utf8.encode("id,score\n" + lines.join("\n") + "\n")
  }
  check_project_csv_acquisition(body(1), Some(count), second=Some(body(-1)))
}

///|
#cfg(target="js")
async fn check_wide_csv_input(count : Int32, sequence~ : Bool = false) -> Unit {
  let extra = Array::makei(16, i => "c" + i.to_string())
  let header = "id,grp,tag,amount," + extra.join(",")
  let padding = Array::makei(16, i => (98 + i).to_string()).join(",")
  let records = Array::makei(count, i => {
    let id = i + 1
    "\{id},\{id % 128},tag,\{id * 8}," + padding
  })
  check_project_csv_acquisition(
    @utf8.encode(header + "\n" + records.join("\n") + "\n"),
    Some(count),
    wide=Some(extra),
    sequence~,
  )
}

///|
#cfg(target="js")
async test "saved Model resolves Project CSV and declared File by original position in either order" {
  check_project_csv_acquisition(b"id,score\n1,4\n", None, mixed=true)
}

///|
#cfg(target="js")
async test "Project CSV checks its original inside the Read and seals rows after return" {
  check_project_csv_acquisition(
    b"id,score\n1,4\n",
    None,
    project_read_boundary=true,
  )
}

///|
#cfg(target="js")
async fn check_project_csv_acquisition(
  body : Bytes,
  count : Int32?,
  wide~ : Array[String]? = None,
  predicates~ : CsvExpressionCheck? = None,
  text_pair~ : Bool = false,
  mixed~ : Bool = false,
  second~ : Bytes? = None,
  sequence~ : Bool = false,
  project_read_boundary~ : Bool = false,
) -> Unit {
  let (path, opening, custody) = product_staging_test_roots(
    name="csv-conformance",
  )
  let root = local_adoption_open_private_root(
    path,
    custody,
    root_opening=opening,
  ).unwrap()
  root.create_directory("data").unwrap() |> ignore
  let data = root.open_child("data").unwrap()
  local_adoption_write(data, "records.csv", body).unwrap() |> ignore
  if second is Some(extra) {
    local_adoption_write(data, "other.csv", extra).unwrap() |> ignore
  }
  data.close().unwrap()
  let connections = if text_pair {
    (
      #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64","lhs":"string","rhs":"string"},"key":["id"]}}}}}
    )
  } else if wide is Some(names) {
    let fields = names.map(name => "\"" + name + "\":\"int64\"").join(",")
    (
      $|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{"records":{"path":"records.csv","columns":{"id":"int64","grp":"int64","tag":"string","amount":"int64",\{fields}},"key":["id"]}}}}}
    )
  } else {
    let table = name => {
      (
        $|"\{name}":{"path":"\{name}.csv","columns":{"id":"int64","score":"int64"},"key":["id"]}
      )
    }
    let tables = if second is Some(_) {
      table("records") + "," + table("other")
    } else {
      table("records")
    }
    (
      $|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"./data","tables":{\{tables}}}}}
    )
  }
  let admitted = @host.admit_client_project_connections(connections).unwrap()
  assert_true(native_project_needs_directory(Some(admitted)))
  let catalog = admitted
    .funded_local_files(
      0,
      project_file_listing_limits.max_path_bytes,
      32,
      _ => Ok(()),
      issue => issue,
    )
    .unwrap()
    .prepare_catalog_specification(path + "/data", project_file_listing_limits)
    .unwrap()
    .issue()
    .unwrap()
  let view = catalog.declaration.views
    .iter()
    .find_first(v => v.resource == "records")
    .unwrap()
  let configuration_files = if project_read_boundary {
    let project =
      #|{"version":"actql-config/0.1","connectors":"connectors.json"}
    for
      (file, text) in [
        ("actql.config.json", project),
        ("connectors.json", connections),
      ] {
      local_adoption_write(root, file, @utf8.encode(text)).unwrap() |> ignore
    }
    ["actql.config.json", "connectors.json"]
  } else {
    []
  }
  let (journal, close, original_base) = open_conformance_journal(
    path,
    opening,
    root,
    "local",
    "records",
    additional=if second is Some(_) { ["other"] } else { [] },
    configuration_files~,
  )
  defer close()
  let files = if mixed {
    Some(
      native_local_project_file_sources(
        [conformance_declared_records(path, "local-file")],
        None,
      ),
    )
  } else {
    None
  }
  defer (if files is Some(file) { file.retire() })
  let base = match files {
    Some(file) => file.prepare_check_environment(original_base).unwrap()
    None => original_base
  }
  if mixed {
    journal
    .with_original_read(_ => {
      journal.adopt_project_sources_in_original_read(path, admitted, "operator")
    })
    .unwrap()
    .unwrap()
  }
  let (site, check, project) = journal
    .with_original_read(host => {
      let original : NativeLocalPreparedProjectFiles = if mixed {
        let selected = journal
          .project_source_selection_in_original_read()
          .unwrap()
          .unwrap()
        journal
        .prepare_project_files(Some(selected), base, "operator", None)
        .unwrap()
        .unwrap()
      } else if project_read_boundary {
        journal
        .prepare_project_files(None, base, "operator", None)
        .unwrap()
        .unwrap()
      } else {
        let account = journal.configuration_in_original_read().unwrap()
        let check = @host.prepare_funded_client_project_local_file_check(
          base,
          [catalog],
          account,
          "operator",
          units => journal.fund_project_read_construction(units, true),
          _ => ConfigurationLimit,
        ).unwrap()
        {
          check,
          catalogs: [{ catalog, content_version: false, }],
          account,
          standard_account: None,
          origin: ProjectSelection("test-project"),
          current: () => true,
        }
      }
      (
        native_project_csv_sources(
          journal,
          original,
          "operator",
          host.session.root_primitives,
        ),
        original.check,
        original,
      )
    })
    .unwrap()
  if project_read_boundary {
    let checks = Ref(0)
    let current = Ref(true)
    let checked_project = {
      ..project,
      current: () => {
        checks.val += 1
        (project.current)() && current.val
      },
    }
    let site = native_project_csv_sources(
      journal,
      checked_project,
      "operator",
      journal.with_original_read(host => host.session.root_primitives).unwrap(),
    )
    let sql = "SELECT score FROM local.records"
    let result = installed_acquisition_rows(
      journal,
      site,
      check.environment,
      check.prepared,
      sql,
      0,
      whole=true,
    )
    assert_eq(result.unwrap(), ["{\"score\":\"4\"}"])
    assert_eq(checks.val, 1)
    current.val = false
    let stale = installed_acquisition_rows(
      journal,
      site,
      check.environment,
      check.prepared,
      sql,
      1,
      whole=true,
    )
    assert_true(stale is Err((Configuration, Some(SourceUnavailable))))
    assert_eq(checks.val, 2)

    let (path, opening, custody) = product_staging_test_roots(
      name="csv-conformance-revoked",
    )
    let root = local_adoption_open_private_root(
      path,
      custody,
      root_opening=opening,
    ).unwrap()
    let (revoked, close_revoked, _) = open_conformance_journal(
      path,
      opening,
      root,
      "local",
      "records",
      read_outcome="deny",
    )
    defer close_revoked()
    let denied = native_project_csv_sources(
      revoked,
      checked_project,
      "operator",
      revoked.with_original_read(host => host.session.root_primitives).unwrap(),
    )
    let refused = installed_acquisition_rows(
      revoked,
      denied,
      check.environment,
      check.prepared,
      sql,
      2,
      whole=true,
    )
    assert_true(refused is Err((OriginalOperation(SourceAccountDenied), None)))
    assert_eq(checks.val, 2)
    return
  }
  async fn check_read_limits(sql : String, result_column : String) -> Unit {
    let short = installed_acquisition_rows(
      journal,
      site,
      check.environment,
      check.prepared,
      sql,
      2,
      result_column~,
      transfer=Some(body.length().to_int64() - 1L),
    )
    assert_true(
      short is Err((SiteReadFailure(FileReadLimit(TransferLimit)), _)),
    )
    // Keep the request and selected input intact, reserving the remaining
    // retention on its own ledger until the physical read returns.
    let constrained = {
      ..site,
      read: async fn(input) noraise {
        let ledger = input.ledger
        let usage = @resources.ledger_usage(ledger)
        let free = @resources.ledger_limits(ledger).retained_bytes -
          usage.held_bytes -
          usage.reserved_retention_bytes
        let held = @resources.reserve_capacity(ledger, free, 0L).unwrap()
        defer @resources.settle_capacity(ledger, held).unwrap()
        (site.read)(input)
      },
    }
    let limited = installed_acquisition_rows(
      journal,
      constrained,
      check.environment,
      check.prepared,
      sql,
      3,
      result_column~,
    )
    assert_true(
      limited is Err((SiteReadFailure(FileReadLimit(RetentionLimit)), _)),
    )
  }
  if text_pair {
    let sql = "SELECT id FROM local.records WHERE lhs = rhs"
    check_read_limits(sql, "id")
    match
      installed_acquisition_rows(
        journal,
        site,
        check.environment,
        check.prepared,
        sql,
        0,
        result_column="id",
      ) {
      Ok(rows) => assert_eq(rows, ["{\"id\":\"1\"}"])
      Err((issue, _)) => {
        let (code, detail) = issue
          .response_diagnostic()
          .unwrap_or(("unknown", "no diagnostic"))
        fail("\{code} \{detail}")
      }
    }
    return
  }
  if files is Some(declared) {
    let engine = model_conformance_original(view.source_ref, view.view_cid)
    let environment = check.environment
    let (_, wire) = native_local_request_source_publication(
      environment,
      files,
      project=(environment, check.prepared, check.publication),
    ).unwrap()
    let context = @source_publication.bind_published_query_context(
      environment,
      wire,
      None,
    ).unwrap()
    fn prepare(sql : String) -> @host.PreparedClientProgram raise {
      let escaped = Json::string(sql).stringify()
      let submitted =
        $|{"kind":"aql","input":{"text":\{escaped},"format":"sql"},"parameters":null}
      let intent = @host.prepare_client_submitted_intent(
        submitted, 65536, 8192, 64,
      ).unwrap()
      let prepared = prepare_native_client_submitted_program(
        intent,
        environment,
        Some(context),
        [],
        @host.client_standard_effect_computation_limits(),
      ).unwrap()
      guard prepared.preparation is Computation(owner) else {
        fail("expected File query")
      }
      owner
    }
    let request = NativeLocalFileRun::new()
    let restored = NativeLocalFileRun::new()
    defer request.retire_declarations()
    defer restored.retire_declarations()
    let no_open : NativeLocalProjectFiles = (_, _, _, _) => {
      abort("approval may not reopen the source")
    }
    let (cid, submitted, scope) = journal
      .with_original_read(_ => {
        let selected = journal
          .project_source_selection_in_original_read()
          .unwrap()
          .unwrap()
        let scope = journal
          .authority_scope_cid_in_original_read("operator", "local")
          .unwrap()
        let (checked, _, _) = request
          .prepare_adopted_source_context(
            journal,
            base,
            None,
            "operator",
            "local",
            scope,
            Some(no_open),
            Some(selected),
            None,
            CurrentAccount,
            files,
          )
          .unwrap()
        (selected.selection_cid, checked.0, scope)
      })
      .unwrap()
    let recovered = journal
      .with_original_read(_ => {
        let recover = (file : NativeLocalFileRun, expected : String) => {
          file.restore_model_project_in_original_read(
            journal,
            Some(expected),
            files,
            "operator",
            scope,
            Some(no_open),
            0L,
            () => Ok(original_base),
          )
        }
        guard recover(NativeLocalFileRun::new(), "sha256:" + "0".repeat(64))
          is Err(WholeModelAdoption(CustodyLost)) else {
          abort("changed Project selected on recovery")
        }
        recover(restored, cid).unwrap()
        let original = journal
          .project_source_selection_for_origin_in_original_read(Some(cid))
          .unwrap()
          .unwrap()
        journal
        .prepare_project_files(Some(original), base, "operator", None)
        .unwrap()
        .unwrap().check.environment
      })
      .unwrap()
    for actual in [submitted, recovered] {
      assert_eq(
        @checked.checking_environment_cid(environment),
        @checked.checking_environment_cid(actual),
      )
    }
    // A physical reader alone cannot supply an approval original.
    let file_only = prepare("SELECT id FROM fixture.records")
    let missing = request
      .input_catalog(files, None, None)
      .model_inputs(file_only)
    assert_true(missing is Some({ approval: MissingOriginal, .. }))
    assert_true(
      request.model_approval_input(missing, submitted)
      is Err(ModelAuthorizationSourceBindingRequired),
    )
    let original = declared.declarations[0]
    let installation = model_conformance_file_installation(
      original,
      "source.json",
      "fixture",
      path + "/records.json",
    )
    let installed = {
      ..NativeLocalInstalledSources::empty(),
      originals: [installation],
    }
    let selected_files = native_local_project_file_sources(
      [{ ..original, installation: Some(installation), }],
      None,
    )
    defer selected_files.retire()
    let catalog = request.input_catalog(
      Some(selected_files),
      None,
      Some(installed),
    )
    let saved = restored.input_catalog(
      Some(selected_files),
      None,
      Some(installed),
    )
    let only = catalog.model_inputs(file_only).unwrap()
    let (single, origin) = request
      .model_approval_input(Some(only), submitted)
      .unwrap()
    assert_true(origin is InstalledSelection(_))
    assert_true(physical_equal(single, base))
    assert_true(
      @checked.checking_environment_cid(base) !=
      @checked.checking_environment_cid(submitted),
    )
    for reverse in [false, true] {
      let (left, right) = if reverse {
        ("fixture.records", "local.records")
      } else {
        ("local.records", "fixture.records")
      }
      let sql = "SELECT a.id FROM " +
        left +
        " a JOIN " +
        right +
        " b ON a.id = b.id"
      let owner = prepare(sql)
      let binding = saved.recovered_model_inputs(owner).unwrap()
      let readers = fixture_received_model_readers(binding, owner)
      assert_true(binding.declarations is Some(_) && binding.project is Some(_))
      let live = catalog.model_inputs(owner).unwrap()
      for
        (file, input, checked, foreign) in [
          (request, live, submitted, restored),
          (restored, binding, recovered, request),
        ] {
        let (selected, origin) = file
          .model_approval_input(Some(input), checked)
          .unwrap()
        assert_true(
          origin is ProjectModelSelection(original) && original == cid,
        )
        assert_true(physical_equal(selected, checked))
        assert_true(
          foreign.model_approval_input(Some(input), checked)
          is Err(ModelAuthorizationSourceBindingRequired),
        )
      }
      request.project_file_selection = Some("other-selection")
      assert_true(
        request.model_approval_input(Some(live), submitted)
        is Err(ModelAuthorizationSourceBindingRequired),
      )
      request.project_file_selection = Some(cid)
      let initial = request
        .model_request_readers(Some(live), Some(installed), journal)
        .unwrap()
        .unwrap()
      assert_true(
        verify_recovered_project_selection(
          Some(cid),
          restored.selected_project_model_source(Some(binding)),
        )
        is Ok(_),
      )
      let direct = @host.select_client_direct_acquisition_occurrences(
        owner, 1000000,
      ).unwrap()
      let selected_whole = []
      assert_true(
        checked_direct_inputs_match(owner, (subject, facts) => {
          guard binding.requirement_for(subject, facts) is Some(route) &&
            live.requirement_for(subject, facts) == Some(route) else {
            return false
          }
          if !(route is @local.CheckedRoute) {
            return false
          }
          let mut whole = false
          for
            index in 0..<@host.client_direct_acquisition_occurrence_count(
              direct,
            ) {
            if @host.client_direct_acquisition_occurrence_at(direct, index)
              is Some((stage, input, _)) &&
              stage == subject.stage &&
              input == subject.input {
              whole = @host.client_direct_acquisition_binding_at(direct, index)
                is Some(SupplyPort(_, _))
              break
            }
          }
          selected_whole.push(whole)
          try {
            let current = initial.select(
              subject,
              facts.source_ref,
              facts.source_contract_cid,
            )
            let recovered = readers.select(
              subject,
              facts.source_ref,
              facts.source_contract_cid,
            )
            if current.max_rows != recovered.max_rows ||
              current.scratch_bytes != recovered.scratch_bytes {
              return false
            }
            true
          } catch {
            _ => false
          }
        }),
      )
      assert_eq(selected_whole, [true, true])
      // Bind the same two checked positions against the registered engine
      // and the Site reader. No database, HTTP or File may open at Check.
      for
        offered in [
          (combine_native_local_site_sources([site]), None),
          (None, Some(engine)),
        ] {
        let (http, registered) = offered
        let selected = NativeLocalFileRun::new()
          .input_catalog(files, http, registered)
          .model_inputs(owner)
          .unwrap()
        let live_ports = selected.readers(
          registered,
          AcquireInputs(original => {
            registered_request_reader(original, Ok(None), None)
          }),
        )
        let stored = NativeLocalFileRun::new()
          .input_catalog(files, http, registered)
          .recovered_model_inputs(owner)
          .unwrap()
        let restored = fixture_received_model_readers(stored, owner)
        assert_true(
          stored.declarations is Some(_) &&
          (stored.site is Some(_)) == (http is Some(_)) &&
          (stored.resident is Some(_)) == (registered is Some(_)),
        )
        assert_true(
          checked_direct_inputs_match(owner, (subject, facts) => {
            try {
              let a = live_ports.select(
                subject,
                facts.source_ref,
                facts.source_contract_cid,
              )
              let b = restored.select(
                subject,
                facts.source_ref,
                facts.source_contract_cid,
              )
              a.max_rows == b.max_rows &&
              a.scratch_bytes == b.scratch_bytes &&
              selected.requirement_for(subject, facts) is Some(route) &&
              stored.requirement_for(subject, facts) == Some(route)
            } catch {
              _ => false
            }
          }),
        )
        assert_true(
          NativeLocalFileRun::new()
          .input_catalog(None, http, registered)
          .model_inputs(owner)
          is None,
        )
        assert_true(
          NativeLocalFileRun::new()
          .input_catalog(None, http, registered)
          .recovered_model_inputs(owner)
          is Err(WholeModelFile(RecoveredFileSelection)),
        )
      }
      assert_true(
        selection_test_project(Some(site))
        .input_catalog(None, None, None)
        .recovered_model_inputs(owner)
        is Err(WholeModelFile(RecoveredFileSelection)),
      )
      assert_true(
        NativeLocalFileRun::new()
        .input_catalog(Some(declared), None, None)
        .recovered_model_inputs(owner)
        is Err(WholeModelFile(RecoveredFileSelection)),
      )
    }
    return
  }
  if count is Some(size) {
    if predicates is Some(expressions) {
      check_csv_predicates(
        journal,
        site,
        check.environment,
        check.prepared,
        size,
        expressions,
      )
      return
    }
    if sequence || second is Some(_) {
      let bounded = (max_rows : Int32) => {
        ..site,
        describe: source => {
          (site.describe)(source).map(profile => {
            ..profile,
            input_limits: {
              ..profile.input_limits,
              max_rows,
              page: { ..profile.input_limits.page, max_rows, },
            },
          })
        },
      }
      if second is Some(_) {
        let reads = []
        let base = bounded(size)
        let observed = {
          ..base,
          read: async fn(input) noraise {
            reads.push(input.source)
            (base.read)(input)
          },
        }
        let sql = "WITH combined AS (SELECT id, score FROM local.records UNION ALL SELECT id, score FROM local.other) SELECT score FROM combined WHERE id <= 64"
        let result = installed_acquisition_rows(
          journal,
          observed,
          check.environment,
          check.prepared,
          sql,
          0,
          whole=true,
        )
        assert_eq(reads.length(), 2)
        assert_true(reads[0] != reads[1])
        let rows = match result {
          Ok(rows) => rows
          Err((LocalExecution(Driver(driver)), _)) => {
            let step = @local_driver.local_managed_failure_row_step(driver)
            let cause = @local_driver.local_managed_failure_cause(driver).unwrap_or(
              "unknown",
            )
            fail("2N step \{step}: \{cause}")
          }
          Err((issue, _)) =>
            fail(
              "2N issue \{issue.response_diagnostic().unwrap_or(("unknown", "")).0}",
            )
        }
        let expected = []
        for i in 1..<65 {
          for n in [i, -i] {
            expected.push("{\"score\":\"\{n}\"}")
          }
        }
        rows.sort()
        expected.sort()
        assert_eq(rows, expected)
        return
      }
      check_wide_sequence(
        journal,
        bounded(size),
        check.environment,
        check.prepared,
        "local.records",
      )
      let over = installed_acquisition_rows(
        journal,
        bounded(size - 1),
        check.environment,
        check.prepared,
        wide_sequence_queries("local.records")[2].0,
        4,
        result_column="id",
      )
      guard over is Err((SiteReadFailure(failure), _)) else {
        fail("expected source row refusal")
      }
      assert_eq(failure.diagnostic().0, "ACTQL_E_SOURCE_ROW_LIMIT")
      return
    }
    if wide is Some(_) {
      assert_true(
        check_wide_query(
          journal,
          site,
          check.environment,
          check.prepared,
          "local.records",
          size,
        )
        is (SiteReadFailure(FileReadLimit(TransferLimit)), _),
      )
      return
    }
    for index, start in [0, 256] {
      let rows = installed_acquisition_rows(
        journal,
        site,
        check.environment,
        check.prepared,
        "SELECT score FROM local.records WHERE score >= " + start.to_string(),
        index,
      ).unwrap()
      let expected = Array::makei(size - start, i => {
        "{\"score\":\"" + (start + i).to_string() + "\"}"
      })
      rows.sort()
      expected.sort()
      assert_eq(rows, expected)
    }
    let sql = "SELECT score FROM local.records WHERE score >= 0"
    check_read_limits(sql, "score")
    return
  }
  check_installed_acquisition(
    journal,
    site,
    view.source_ref,
    check.environment,
    check.prepared,
    "local.records",
    nullable=false,
  )
}

///|
#cfg(target="js")
test "an admitted CSV row ceiling reaches the same Site refusal as the saved Run" {
  let failure = project_csv_response_failure(@rows.Csv(LocalCsvRowsLimit))
  guard site_read_work_issue(Some(failure)) is SiteReadFailure(original) else {
    fail("missing CSV row refusal")
  }
  assert_eq(original.diagnostic(), failure.diagnostic())
  assert_eq(original.diagnostic().0, "ACTQL_E_SOURCE_ROW_LIMIT")
}

///|
#cfg(target="js")
test "Project CSV preserves file, field and page byte limits on the original Site refusal" {
  let issues : Array[@rows.LocalCsvPageIssue] = [
    LocalCsvBytesLimit,
    LocalCsvFieldLimit,
    LocalFilesPageBytesLimit,
  ]
  for issue in issues {
    let failure = project_csv_response_failure(@rows.Csv(issue))
    guard site_read_work_issue(Some(failure)) is SiteReadFailure(original) else {
      fail("missing CSV capacity refusal")
    }
    assert_eq(original.diagnostic(), failure.diagnostic())
    assert_eq(original.diagnostic().0, "ACTQL_E_EXECUTION_LIMIT")
    assert_true(
      original.diagnostic().1.contains(@rows.local_csv_page_issue_code(issue)),
    )
  }
}

///|
#cfg(target="js")
test "malformed CSV preserves the exact original refusal on the Site and saved Run" {
  for
    pair in [
      (@rows.DuplicateLocalCsvKey, "DuplicateLocalCsvKey"),
      (@rows.InvalidLocalCsvWidth, "InvalidLocalCsvWidth"),
      (@rows.InvalidLocalCsvQuote, "InvalidLocalCsvQuote"),
      (@rows.InvalidLocalCsvInt64, "InvalidLocalCsvInt64"),
    ] {
    let failure = project_csv_response_failure(@rows.Csv(pair.0))
    guard site_read_work_issue(Some(failure)) is SiteReadFailure(original) else {
      fail("missing CSV declaration refusal")
    }
    assert_eq(original.diagnostic(), failure.diagnostic())
    assert_eq(
      original.diagnostic(),
      (
        "ACTQL_E_SOURCE_INVALID_RESPONSE",
        "The CSV response did not match its declaration (" + pair.1 + ")",
      ),
    )
  }
}

///|
/// Use the tracked installation from the CLI inventory with the checked View
/// as its catalog binding. Never load the library in this description test.
fn model_conformance_original(
  reference : String,
  cid : String,
  name~ : String = "source.json",
  additional~ : String? = None,
) -> NativeLocalInstalledSources raise {
  let root = model_conformance_root()
  let (bytes, _) = local_adoption_read(root, "source-installation.json", 65536L).unwrap()
  root.close().unwrap()
  let value = @json.parse(@utf8.decode(bytes))
  guard value is Object(object) &&
    object.get("native") is Some(Object(native)) &&
    native.get("source") is Some(Object(source)) else {
    fail("original installation")
  }
  source["source_ref"] = Json::string(reference)
  source["source_contract_cid"] = Json::string(cid)
  if additional is Some(other) {
    source["additional_sources"] = [
      {
        "source_ref": Json::string(reference),
        "source_contract_cid": Json::string(other),
        "database_file": "additional.db",
        "memory_bytes": 67108864,
        "schema": "main",
        "table": "additional",
      },
    ]
  }
  let installed = NativeLocalInstalledSources::empty()
  installed.originals.push(
    admit_native_local_source_installation(name, value.stringify()),
  )
  installed
}

///|
#cfg(target="js")
fn model_conformance_root() -> @filesystem.Root {
  @filesystem.open_root_in_current_read_context_with_custody(
    @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli",
    128,
    primitives=@node_filesystem.node_local_filesystem(),
  ).unwrap()
}

///|
#cfg(target="native")
fn model_conformance_root() -> @filesystem.Root {
  // The checkout fixture is loaded before any Host Read exists.
  @filesystem.open_root(
    @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli",
    diagnostic_ceiling=Some(128),
  ).unwrap()
}
