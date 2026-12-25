# Installed Snowflake table read

The installed Snowflake registration uses the common HTTP Source Reader for
Native CLI, Local SDK and HTTPS. Adoption restores the selected table contract
from its bounded metadata snapshot. The provider codec builds one original
SQL API statement and projects its accepted handle and ordered partitions.
The common Host owns authorization, credential custody, accounting, durable
submission and the published rows.

A POST refusal before acceptance is final. After acceptance, uncertain replies
keep the original handle and Run for reconciliation. Same-submission replay
uses the saved original. A partition declared empty by accepted metadata may
still be received when the row allowance has been exhausted.

## Stored inputs

The metadata file is a closed `actql-snowflake-read-metadata/0.1` record with
`connectorId`, `resource`, `database`, `schema`, `table`, `apiOrigin` and `bodies`.
Each body is canonical base64 of original SQL API information-schema response
bytes, in original partition order. Common validates the actual table target,
metadata columns and full value contract. This is an explicit installed schema
snapshot, never proof of current Account permission or a successful data read.
The explicit metadata acquisition/publication service is a separate unfinished
connection; this loader does not fabricate that observation.

The Site record uses `actql-installed-snowflake-site/0.1`, the selected HTTPS
`apiOrigin`, warehouse, role, authentication type (`OAUTH` or `KEYPAIR_JWT`),
credential authority/key/private-key path, journal root, namespace/environment,
Site key/generation and token environment-variable name. Optional `caPath` selects
the actual CA bytes. Neither file contains a token value. The selected Site and metadata are read from the original adopted configuration.

The profile uses the common HTTP body, row, cursor, identity, request and
decode bounds. Snowflake also declares its column and partition limits, number
of catalog contract pairs, statement timeout and polling delay. Unsupported
column types retain their original typed refusal.

## Lightweight Python Remote consumer

For a Host already configured with the `snowflake.usage_30d` alias, the ordinary
SDK-only installation uses the public Remote API. Source credentials stay with
the Host's existing credential Site; they are not Python client options.

```python
from actql_sdk import Client

with Client.connect(endpoint, token) as client:
    original = client.new_submission()
    execution = client.start_source(
        "SELECT ACCOUNT_ID AS account_id, ACTIVE_USERS AS active_users, "
        "TREND AS trend FROM snowflake.usage_30d |> RESULT usage",
        format="sql", submission_ref=original,
    )
    state = execution.wait()
    if state.status != "succeeded":
        raise RuntimeError(state.status)
    rows = execution.result("usage").all(max_rows=100)
```

Decimal values use their exact public decimal spelling, including values beyond
binary64 precision; NULL remains `None`. The matching async methods use the same
wire and original Run. Save both `execution.ref` and the original submission
reference when another process needs lookup/attach. Lookup and attach do not
restart the Source query or replace its original custody.

The bounded Python consumer tests use a normally installed SDK-only wheel, with
its RECORD and current source/generator inputs checked independently. They cover
sync/async reads, application-owned typed rows without Pydantic, reader close,
separate Python processes and a fresh Host process reopening the same new Store.
These fixture results do not establish live Snowflake service, Python Local
startup, an automatically acquired metadata snapshot or a new release cohort.

## Provider key-pair authentication

A `KEYPAIR_JWT` Site may select RSA key material instead of an already issued
JWT in `tokenEnvironment`. Remove `tokenEnvironment` and add the closed field:

```json
"keyPair": {
  "accountIdentifier": "myorg-myaccount",
  "user": "ACTQL",
  "privateKeyEnvironment": "SNOWFLAKE_PRIVATE_KEY",
  "passphraseEnvironment": "SNOWFLAKE_PRIVATE_KEY_PASSPHRASE"
}
```

Omit `passphraseEnvironment` for an unencrypted PEM. The account identifier is
explicit provider issuer data, without region/domain suffixes, not an inferred
request origin. Neither key nor passphrase is stored in the profile. The Node physical port can use the existing `resolveSourceSecret` callback
with the original credential context and its selected `materialEnvironment`.
Native reads the same adopted environment names.

The Site's `credentialPrivateKeyPath` identifies its independent Ed25519
grant-signing original. The physical HTTP Source uses the selected provider
RSA key to supply one RS256 credential per acquisition. OAuth and pre-issued
JWT profiles retain their token selection. See
[material responsibilities](../site/README.md).
