///|
priv suberror TrustConfigurationStop {
  TrustConfigurationStop
}

///|
fn[T] trust_decoded(
  value : Result[T, @decode.Issue],
) -> T raise TrustConfigurationStop {
  match value {
    Ok(result) => result
    Err(_) => raise TrustConfigurationStop
  }
}

///|
fn trust_text(
  object : @decode.ObjectView,
  key : String,
) -> String raise TrustConfigurationStop {
  trust_decoded(@decode.text(trust_decoded(@decode.required(object, key))))
}

///|
/// Admit the configured trust originals using the owner's bounded file port.
/// The configured keys still need to verify the exact signed bundle.
pub fn read_native_runtime_bundle_trust(
  body : Bytes,
  read_key : (String, Int64) -> String?,
) -> Result[Array[NativeRuntimeBundleTrust], NativeRuntimeBundleIssue] {
  try {
    let source = match
      @source.parse_json_bytes(body, {
        max_input_bytes: 1048576,
        max_nodes: 8192,
        max_depth: 4,
      }) {
      Ok(value) => value
      Err(_) => raise TrustConfigurationStop
    }
    let cursor = trust_decoded(
      @decode.admit(source, {
        max_nodes: 8192,
        max_depth: 4,
        max_string_bytes: 16384,
        max_total_string_bytes: 1048576,
      }),
    )
    let object = trust_decoded(
      @decode.closed_object(cursor, ["authorities", "version"]),
    )
    if trust_text(object, "version") != "actql-native-runtime-bundle-trust/0.1" {
      raise TrustConfigurationStop
    }
    let authorities = trust_decoded(@decode.required(object, "authorities"))
    let count = match @decode.array_length(authorities) {
      Some(value) if value > 0 && value <= 1024 => value
      _ => raise TrustConfigurationStop
    }
    let result : Array[NativeRuntimeBundleTrust] = []
    for index = 0; index < count; index = index + 1 {
      guard @decode.element_at(authorities, index) is Some(value) else {
        raise TrustConfigurationStop
      }
      let entry = trust_decoded(
        @decode.closed_object(value, [
          "admit_new_bundles", "issuer_authority", "key_id", "public_key_name",
        ]),
      )
      let public_key = match
        read_key(trust_text(entry, "public_key_name"), 16384L) {
        Some(key) => key
        None => raise TrustConfigurationStop
      }
      result.push({
        authority: {
          issuer_authority: trust_text(entry, "issuer_authority"),
          key_id: trust_text(entry, "key_id"),
          public_key_pem: public_key,
        },
        admit_new_bundles: trust_decoded(
          @decode.boolean(
            trust_decoded(@decode.required(entry, "admit_new_bundles")),
          ),
        ),
      })
    }
    Ok(result)
  } catch {
    TrustConfigurationStop => Err(InvalidConfiguration)
  }
}
