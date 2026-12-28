///|
fn local_connector_package_command(
  parent : @argparse.Matches,
) -> String raise ClientStop {
  guard parent.subcommand is Some(("build", child)) &&
    @env.current_dir() is Some(directory) else {
    stop("ConnectorPackageBuildRequired")
  }
  let input = local_project_absolute_path(
    directory,
    required(child, "definition"),
  )
  let selection = local_result_file_location(input)
  let body = @files.read_bounded_text_file(
    selection.parent_path,
    selection.directory_name,
    65536L,
    trim_newline=false,
  ).unwrap_or_else(() => stop("ConnectorDefinitionUnavailable"))
  let original = @utf8.encode(body)
  let definition = match
    @rest_list.admit_external_rest_list_definitions(original) {
    Ok([definition, ..]) => definition
    Err(TransformRequiresSingleSource) =>
      stop(
        "InvalidRestConnectorDefinition: transform requires exactly one Source",
      )
    _ => stop("InvalidRestConnectorDefinition")
  }
  let authored_name = "@actql-connectors/" +
    definition.connector.to_lower().replace_all(old="_", new="-")
  let name = if authored_name.length() <= 214 {
    authored_name
  } else {
    "@actql-connectors/rest-" + @sha.hex(@utf8.encode(definition.connector))
  }
  let package_wire = encode_request_json(
    {
      "name": Json(name),
      "version": "0.0.1",
      "exports": { "./connector.json": "./connector.json" },
      "files": ["connector.json"],
    },
    65536,
  )
  let output = local_project_absolute_path(directory, required(child, "output"))
  write_connector_package(
    local_result_file_location(output),
    @utf8.encode(package_wire + "\n"),
    original,
  )
  encode_request_json(
    {
      "directory": Json(output),
      "definition": "connector.json",
      "connector": Json(definition.connector),
    },
    65536,
  )
}

///|
fn write_connector_package(
  location : LocalProductLocation,
  metadata : Bytes,
  original : Bytes,
) -> Unit raise ClientStop {
  let parent = match
    @local_filesystem.open_root_with_custody(location.parent_path) {
    Ok(parent) => parent
    Err(failure) => {
      guard failure.retry_cleanup() is Ok(_) else {
        stop("ConnectorPackageCleanupPending")
      }
      stop("ConnectorPackageDestinationUnavailable")
    }
  }
  let path = location.directory_name
  let ownership = Ref(None)
  let child = Ref(None)
  let published : Array[(String, @local_filesystem.NativeFileGeneration)] = []
  let result : Result[Unit, ClientStop] = try {
    guard parent.create_directory(path, on_incomplete=value => {
        ownership.val = value
      })
      is Ok(created) else {
      stop("ConnectorPackageDestinationUnavailable")
    }
    ownership.val = Some(created)
    let root = match parent.open_directory_component_with_custody(path) {
      Ok(root) => root
      Err(failure) => {
        guard failure.retry_cleanup() is Ok(_) else {
          stop("ConnectorPackageCleanupPending")
        }
        stop("ConnectorPackageDestinationUnavailable")
      }
    }
    child.val = Some(root)
    guard root.private_ownership() is Ok(observed) && observed == created else {
      stop("ConnectorPackageDestinationChanged")
    }
    write_connector_package_file(root, "package.json", metadata, published)
    write_connector_package_file(root, "connector.json", original, published)
    guard root.sync_directory() is Ok(_) else {
      stop("ConnectorPackageWriteFailed")
    }
    guard parent.inspect_directory(path) is Ok(Some(current)) &&
      current == created else {
      stop("ConnectorPackageDestinationChanged")
    }
    Ok(())
  } catch {
    ClientStop(_) as issue => Err(issue)
  }
  let mut returned = true
  if child.val is Some(root) {
    if result is Err(_) {
      for item in published {
        let (name, generation) = item
        if root.reclaim_file_generation(name, generation) is Err(_) {
          returned = false
        }
      }
    }
    if root.close() is Err(_) {
      returned = false
    }
  }
  if result is Err(_) && ownership.val is Some(created) {
    if parent.remove_directory(path, created) is Err(_) {
      returned = false
    }
  }
  if parent.close() is Err(_) || !returned {
    stop("ConnectorPackageCleanupPending")
  }
  match result {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}

///|
fn write_connector_package_file(
  root : @local_filesystem.Root,
  name : String,
  body : Bytes,
  published : Array[(String, @local_filesystem.NativeFileGeneration)],
) -> Unit raise ClientStop {
  let writer = match
    root.create_file_writer_with_custody(
      name + ".tmp",
      body.length().to_int64(),
    ) {
    Ok(writer) => writer
    Err(failure) => {
      guard failure.retry_cleanup() is Ok(_) else {
        stop("ConnectorPackageCleanupPending")
      }
      stop("ConnectorPackageWriteFailed")
    }
  }
  match writer.append(body).bind(_ => writer.seal_file(name)) {
    Ok(generation) => {
      published.push((name, generation))
      guard writer.close_retaining_files() is Ok(_) else {
        stop("ConnectorPackageCleanupPending")
      }
    }
    Err(_) => {
      guard writer.cancel() is Ok(_) else {
        stop("ConnectorPackageCleanupPending")
      }
      stop("ConnectorPackageWriteFailed")
    }
  }
}
