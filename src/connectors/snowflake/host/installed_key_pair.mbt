///|
fn snowflake_unsigned_key_pair_token(
  subject : String,
  fingerprint : Bytes,
  issued : Int64,
  expires : Int64,
  maximum : Int32,
) -> Bytes? {
  let issuer = subject + ".SHA256:" + @base64.encode(fingerprint.exact_view())
  let wire = try {
    let writer = @encode.writer(maximum, 8, 2)
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "exp")
    @encode.decimal_number_value(writer, expires.to_string())
    @encode.ordered_key(writer, "iat")
    @encode.decimal_number_value(writer, issued.to_string())
    @encode.ordered_key(writer, "iss")
    @encode.string_value(writer, issuer)
    @encode.ordered_key(writer, "sub")
    @encode.string_value(writer, subject)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return None
  }
  let payload = @base64.encode(
    @utf8.encode(wire).exact_view(),
    padding=false,
    url_safe=true,
  )
  Some(@utf8.encode("eyJhbGciOiJSUzI1NiIsInR5cCI6IkpXVCJ9." + payload))
}

///|
fn snowflake_adopted_key_pair(
  original : @decode.Cursor,
) -> @local.InstalledHttpSourceKeyPair? {
  guard @decode.closed_object(original, [
      "accountIdentifier", "user", "privateKeyEnvironment", "passphraseEnvironment",
    ])
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "accountIdentifier") is Some(account) &&
    account.length() <= 255 &&
    !account.has_prefix(".") &&
    !account.has_suffix(".") &&
    !account.contains("..") &&
    account
    .split(".")
    .all(part => {
      let name = part.to_owned()
      !name.is_empty() &&
      name.to_lower() != "snowflakecomputing" &&
      name
      .iter()
      .all(unit => {
        (unit >= 'a' && unit <= 'z') ||
        (unit >= 'A' && unit <= 'Z') ||
        (unit >= '0' && unit <= '9') ||
        unit == '-' ||
        unit == '_'
      })
    }) &&
    @decode.nonempty_text_field(fields, "user") is Some(user) &&
    @scalar.admit_utf8_length(user, 255) is Ok(_) &&
    user.iter().all(unit => unit >= ' ' && unit != '\u{7f}') &&
    @decode.nonempty_text_field(fields, "privateKeyEnvironment")
    is Some(private_key_environment) &&
    @credential.installed_credential_environment_name(private_key_environment) else {
    return None
  }
  let passphrase_environment = match
    @decode.field(fields, "passphraseEnvironment") {
    Missing => None
    Present(value) if @decode.text(value) is Ok(name) &&
      @credential.installed_credential_environment_name(name) => Some(name)
    _ => return None
  }
  let normalized = StringBuilder()
  for unit in user {
    match @scalar.unicode_upper_mapping(unit) {
      Some(mapped) => normalized.write_string(mapped)
      None => normalized.write_char(unit)
    }
  }
  let subject = account.replace_all(old=".", new="-").to_upper() +
    "." +
    normalized.to_string()
  Some({
    private_key_environment,
    passphrase_environment,
    lifetime_seconds: 3540L,
    unsigned: (fingerprint, issued, expires, maximum) => {
      snowflake_unsigned_key_pair_token(
        subject, fingerprint, issued, expires, maximum,
      )
    },
  })
}
