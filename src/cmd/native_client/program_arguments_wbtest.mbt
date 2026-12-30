///|
fn public_program_arguments(
  operation : String,
  extra : ArrayView[String],
) -> @argparse.Matches raise {
  let argv = ["--mode", "local", operation]
  for value in extra {
    argv.push(value)
  }
  if operation == "run" {
    argv.push("--submission-ref-file")
    argv.push("original-submission.json")
    argv.push("--operation-attempt-id")
    argv.push("original-attempt")
  }
  command().parse(argv=argv[:], env=Map([]))
}

///|
test "public Program positions select the same Native input for check explain and run" {
  for operation in ["check", "explain", "run"] {
    let matches = public_program_arguments(operation, ["program.aql", "--json"])
    normalize_native_program_arguments(matches)
    normalize_native_program_arguments(matches)
    let (_, child) = matches.subcommand.unwrap()
    assert_eq(optional(child, "program"), None)
    assert_eq(required(child, "program-file"), "program.aql")
    assert_eq(required(child, "format"), "aql-text")
    assert_true(child.flags.get("json").unwrap_or(false))
  }
}

///|
test "Remote explain preserves its saved reference without selecting a Program" {
  let matches = command().parse(
    argv=["--mode", "remote", "explain", "--ref-file", "run.json", "--json"],
    env=Map([]),
  )
  normalize_native_program_arguments(matches)
  let (_, child) = matches.subcommand.unwrap()
  assert_true(remote_only_command(matches))
  assert_eq(required(child, "ref-file"), "run.json")
  assert_true(optional(child, "program-file") is None)
  assert_true(optional(child, "format") is None)
}

///|
test "structural Explain keeps the same original Program and refuses competing output modes" {
  let selected = public_program_arguments("explain", [
    "original.aql", "--explanation-json",
  ])
  normalize_native_program_arguments(selected)
  let child = selected.subcommand.unwrap().1
  assert_eq(required(child, "program-file"), "original.aql")
  assert_eq(required(child, "format"), "aql-text")
  assert_true(child.flags.get("explanation-json").unwrap_or(false))
  assert_false(child.flags.get("json").unwrap_or(false))
  for (tag, language) in [("en", @run_host.English), ("ja", @run_host.Japanese)] {
    let selected = public_program_arguments("explain", [
      "original.aql", "--explanation-language", tag,
    ])
    normalize_native_program_arguments(selected)
    let child = selected.subcommand.unwrap().1
    assert_eq(required(child, "program-file"), "original.aql")
    assert_true(native_static_explanation_selected(child))
    let actual = native_static_explanation_language(child)
    assert_true(
      match (actual, language) {
        (Some(English), English) | (Some(Japanese), Japanese) => true
        _ => false
      },
    )
  }
  for
    args in [
      ["original.aql", "--explanation-json", "--json"],
      ["original.aql", "--explanation-json", "--verbose"],
      ["--run", "original-run", "--explanation-json"],
      ["--ref-file", "run.json", "--explanation-json"],
      ["original.aql", "--explanation-json", "--explanation-language", "en"],
      ["original.aql", "--verbose", "--explanation-language", "ja"],
      ["--run", "original-run", "--explanation-language", "ja"],
    ] {
    let matches = public_program_arguments("explain", args[:])
    let issue = try {
      normalize_native_program_arguments(matches)
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(issue, "ConflictingLocalStaticExplanationSelection")
  }
  let invalid = public_program_arguments("explain", [
    "original.aql", "--explanation-language", "fr",
  ])
  assert_eq(
    try {
      normalize_native_program_arguments(invalid)
      "unexpected success"
    } catch {
      ClientStop(message) => message
    },
    "InvalidLocalStaticExplanationLanguage",
  )
}

///|
test "public params aliases preserve the original separate values file" {
  for operation in ["check", "explain", "run"] {
    let matches = public_program_arguments(operation, [
      "program.aql", "--params", "parameters.json",
    ])
    normalize_native_program_arguments(matches)
    let (_, child) = matches.subcommand.unwrap()
    assert_eq(optional(child, "parameters-file"), Some("parameters.json"))
    assert_eq(optional(child, "parameter-declarations-file"), None)
  }
}

///|
test "public Program arguments never infer source representation from a suffix" {
  for name in ["program.sql", "program.json", "program.yaml", "program"] {
    let matches = public_program_arguments("check", [name])
    normalize_native_program_arguments(matches)
    let (_, child) = matches.subcommand.unwrap()
    assert_eq(required(child, "format"), "aql-text")
  }
  let matches = public_program_arguments("check", [
    "program.json", "--format", "aql-json",
  ])
  normalize_native_program_arguments(matches)
  assert_eq(required(matches.subcommand.unwrap().1, "format"), "aql-json")
}

///|
test "named original inputs retain the exact format parameters and invocation identity" {
  let matches = public_program_arguments("run", [
    "--program-file", "original.sql", "--format", "sql", "--parameters-file", "original-parameters.json",
    "--request-id", "original-nonce",
  ])
  normalize_native_program_arguments(matches)
  let (_, child) = matches.subcommand.unwrap()
  assert_eq(required(child, "program-file"), "original.sql")
  assert_eq(required(child, "format"), "sql")
  assert_eq(
    optional(child, "parameters-file"),
    Some("original-parameters.json"),
  )
  assert_eq(required(child, "submission-ref-file"), "original-submission.json")
  assert_eq(required(child, "operation-attempt-id"), "original-attempt")
  assert_eq(optional(child, "request-id"), Some("original-nonce"))
}

///|
test "ambiguous Program or params inputs are rejected by the actual argument parser" {
  for
    args in [
      ["program.aql", "--program-file", "other.aql"],
      ["program.aql", "--params", "a.json", "--parameters-file", "b.json"],
      ["first.aql", "second.aql"],
    ] {
    assert_true(
      try {
        ignore(public_program_arguments("check", args[:]))
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
async test "missing Program or legacy format is rejected before project or input file IO" {
  for
    (args, expected) in [
      (
        ["--mode", "local", "--config", "never-open.json", "check"],
        "ProgramFileRequired",
      ),
      (
        [
          "--mode", "local", "--config", "never-open.json", "check", "--program-file",
          "never-open.json",
        ],
        "ProgramSourceFormatRequired",
      ),
      (
        [
          "--mode", "local", "--config", "never-open.json", "run", "--program-file",
          "never-open.json",
        ],
        "ProgramSourceFormatRequired",
      ),
    ] {
    let matches = command().parse(argv=args[:], env=Map([]))
    let issue = try {
      ignore(execute_native_project_selection(matches))
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(issue, expected)
  }
}

///|
test "dash-prefixed Program paths use the existing separator without becoming options" {
  let matches = public_program_arguments("check", ["--", "--program.aql"])
  normalize_native_program_arguments(matches)
  assert_eq(
    required(matches.subcommand.unwrap().1, "program-file"),
    "--program.aql",
  )
}

///|
test "other operations keep their original shape and are not Program aliases" {
  let matches = command().parse(
    argv=["--mode", "local", "connect"],
    env=Map([]),
  )
  normalize_native_program_arguments(matches)
  assert_true(optional(matches.subcommand.unwrap().1, "program-file") is None)
}

///|
test "public Program syntax produces the exact original submitted intent bytes" {
  let public = public_program_arguments("run", [
    "literal.sql", "--format", "sql",
  ])
  normalize_native_program_arguments(public)
  let root = @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli"
  let wire = local_intent_wire(root, "run", public.subcommand.unwrap().1)
  assert_eq(
    @run_host.client_submitted_intent_wire(
      @run_host.prepare_client_submitted_intent(wire, 65536, 8192, 64).unwrap(),
    ),
    (
      #|{"input":{"format":"sql","text":"SELECT 1 AS id\n"},"kind":"aql","parameters":null}
    ),
  )
}

///|
test "inline run preserves the exact file input and quick queries retain read-only intent" {
  let literal = "SELECT 1 AS id\n"
  let file = public_program_arguments("run", [
    "literal.sql", "--format", "sql", "--stop-before", "commit",
  ])
  let inline = public_program_arguments("run", [
    "--source", literal, "--format", "sql", "--stop-before", "commit",
  ])
  normalize_native_program_arguments(file)
  normalize_native_program_arguments(inline)
  let file_args = file.subcommand.unwrap().1
  let inline_args = inline.subcommand.unwrap().1
  let root = @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli"
  let wire = local_intent_wire(root, "run", inline_args)
  assert_eq(wire, local_intent_wire(root, "run", file_args))
  assert_true(wire.contains("\"stopBefore\":\"commit\""))
  assert_false(wire.contains("readOnly"))
  let (remote_file, remote_inline) = (
    remote_source_input(
      native_program_source("run", file_args),
      file_args,
      root,
      65536,
    ),
    remote_source_input(
      native_program_source("run", inline_args),
      inline_args,
      root,
      65536,
    ),
  )
  assert_eq(remote_inline, remote_file)
  for (command, format) in [("sql", "sql"), ("aql", "aql-text")] {
    let quick = public_program_arguments(command, [literal, "--format", "jsonl"])
    normalize_native_query_arguments(quick)
    let args = quick.subcommand.unwrap().1
    let source = native_program_source(command, args)
    assert_eq(source.format, format)
    assert_true(source.read_only)
    assert_true(
      local_intent_wire(root, command, args).contains("\"readOnly\":true"),
    )
    assert_eq(local_quick_query_format(args), "jsonl")
  }
}

///|
test "inline run requires its format and excludes both kinds of file selection" {
  for
    args in [
      ["--source", "SELECT 42"],
      ["literal.sql", "--source", "SELECT 42", "--format", "sql"],
      [
        "--program-file", "literal.sql", "--source", "SELECT 42", "--format", "sql",
      ],
    ] {
    assert_true(
      try {
        normalize_native_program_arguments(
          public_program_arguments("run", args[:]),
        )
        false
      } catch {
        _ => true
      },
    )
  }
}

///|
test "Native Program text shares exact UTF-8 limits across inline and ordinary files" {
  let (context, root) = check_cli_fixture("program-input-byte-limit")
  let files = effect_finite_cli_ok(
    @local_filesystem.open_private_root(root),
    "program.inputs",
  )
  let small = "SELECT 1 AS id -- é"
  let remote_limit = @utf8.encode(small).length()
  let exact = small + "x".repeat(65536 - remote_limit)
  let overflow = exact + "x"
  for
    (name, text) in [
      ("exact.sql", exact),
      ("over.sql", overflow),
      ("small.sql", small),
    ] {
    let encoded = @utf8.encode(text)
    let writer = effect_finite_cli_ok(
      files.create_writer(name + ".stage", encoded.length().to_int64()),
      "program.writer",
    )
    effect_finite_cli_ok(writer.append(encoded), "program.append")
    effect_finite_cli_ok(writer.seal(name), "program.seal") |> ignore
  }
  effect_finite_cli_ok(files.close(), "program.inputs.close")
  let child = public_program_arguments("run", ["example.sql", "--format", "sql"]).subcommand.unwrap().1
  let inline : NativeProgramSource = {
    input: InlineProgram(exact),
    format: "sql",
    read_only: false,
  }
  let file : NativeProgramSource = {
    ..inline,
    input: ProgramFile("exact.sql"),
  }
  let maximum = 65536L
  let read_local = path => local_input_text_file(root, path, maximum)
  assert_eq(inline.read(maximum, read_local), exact)
  assert_eq(file.read(maximum, read_local), exact)
  for
    input in [
      { ..inline, input: InlineProgram(overflow), },
      { ..file, input: ProgramFile("over.sql"), },
    ] {
    let refused = try {
      ignore(input.read(maximum, read_local))
      false
    } catch {
      ClientStop(_) => true
    }
    assert_true(refused)
  }
  // Exercise the check on decoded text even when the physical file reader
  // has already supplied it.
  let common_file_issue = try {
    ignore(file.read(maximum, _ => overflow))
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(common_file_issue, "LocalInputExtentUnavailable")
  let remote_inline : NativeProgramSource = {
    ..inline,
    input: InlineProgram(small),
  }
  let remote_file : NativeProgramSource = {
    ..file,
    input: ProgramFile("small.sql"),
  }
  let encoded = remote_source_input(remote_file, child, root, remote_limit)
  assert_eq(
    remote_source_input(remote_inline, child, root, remote_limit),
    encoded,
  )
  assert_eq(local_explain_field(encoded, "text"), Json::string(small))
  for input in [remote_inline, remote_file] {
    let refused = try {
      ignore(remote_source_input(input, child, root, remote_limit - 1))
      false
    } catch {
      ClientStop(_) => true
    }
    assert_true(refused)
  }
  effect_finite_cli_ok(context.host.close(), "program.host.close")
}

///|
test "Native Program parameter declarations preserve the caller format in Local and Remote" {
  let (context, root) = check_cli_fixture(
    "program-format-parameter-declarations",
  )
  let files = effect_finite_cli_ok(
    @local_filesystem.open_private_root(root),
    "parameters.files",
  )
  let text = "SELECT @message AS message"
  let declarations =
    #|{"message":{"type":"string"}}
  let parameters =
    #|{"message":"first"}
  result_fresh_host_write(files, "original.sql", text)
  result_fresh_host_write(files, "declarations.json", declarations)
  result_fresh_host_write(files, "parameters.json", parameters)
  effect_finite_cli_ok(files.close(), "parameters.files.close")
  let args = [
    "--parameter-declarations-file", "declarations.json", "--params", "parameters.json",
  ]
  for format in ["aql", "aql-text", "sql"] {
    let file = public_program_arguments(
      "run",
      args + ["--program-file", "original.sql", "--format", format],
    )
    let inline = public_program_arguments(
      "run",
      args + ["--source", text, "--format", format],
    )
    for matches in [file, inline] {
      normalize_native_program_arguments(matches)
      let child = matches.subcommand.unwrap().1
      let wire = @json.parse(local_intent_wire(root, "run", child))
      let input = local_explain_field(wire, "input")
      assert_eq(local_explain_field(input, "format"), Json::string(format))
      assert_eq(
        local_explain_field(input, "parameterDeclarations"),
        @json.parse(declarations),
      )
      assert_eq(local_explain_field(input, "text"), Json::string(text))
      assert_eq(
        local_explain_field(wire, "parameters"),
        @json.parse(parameters),
      )
      assert_eq(
        remote_source_input(
          native_program_source("run", child),
          child,
          root,
          65536,
        ),
        input,
      )
      assert_eq(remote_parameters(child, root, 65536), @json.parse(parameters))
    }
  }
  let named = public_program_arguments("run", [
    "--source", "{}", "--format", "json", "--parameter-declarations-file", "declarations.json",
  ])
  let selected = named.subcommand.unwrap().1
  for
    make in [
      () => ignore(local_intent_wire(root, "run", selected)),
      () => {
        ignore(
          remote_source_input(
            native_program_source("run", selected),
            selected,
            root,
            65536,
          ),
        )
      },
    ] {
    let refusal = try {
      make()
      "unexpected success"
    } catch {
      ClientStop(message) => message
    }
    assert_eq(refusal, "external declarations require aql-text or sql")
  }
  effect_finite_cli_ok(context.host.close(), "parameters.host.close")
}
