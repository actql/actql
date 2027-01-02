# Implementation status

This is the one page that describes what is implemented today. Every other
page describes ActQL 0.1 as designed: the guarantees in the specification and
the product surface the rest of the documentation shows. Use this page to
check whether a feature runs in your environment before you depend on it.
The ceilings every Program runs under are on [Runtime limits](limits.md).

## Status by environment

| Mark | Status | Meaning |
| --- | --- | --- |
| ✔ | **Implemented** | Runs in that environment; covered by the repository's checks. |
| ◐ | **Experimental** | Runs, but the surface or its limits may still change before 0.1. |
| ○ | **Planned** | Defined in the specification and shown in the documentation; not yet executable in that environment. |
| — | Not applicable | The feature has no meaning in that environment or for that Connector. |

| Feature | CLI | Node | Python | Remote Host | ActQL Cloud |
| --- | --- | --- | --- | --- | --- |
| SQL and Pipe queries over local values | ✔ | ✔ | ◐ | ✔ | ○ |
| `init` with a mock template (`deal-review-mock`, `churn-risk-mock`) | ◐ | — | — | — | — |
| `run`, `approve`, `reject`, `status` | ◐ | — | — | — | — |
| `check` | ◐ | ◐ | ○ | ○ | ○ |
| `actql explain`, `client.explain()` (source-free and supported adopted Sources) | ◐ | ◐ | ○ | ○ | ○ |
| `actql-static-explanation/0.1` JSON | ◐ | ◐ | ○ | ○ | ○ |
| `connect` / `run` / `wait` / `result` / `attach` | — | ✔ | ○ | ✔ | ○ |
| Mock profile (`"profile": "mock"`, `--profile mock`) | ◐ | ◐ | ○ | ○ | ○ |
| Pushdown to a Connector | ◐ | ◐ | ○ | ◐ | ○ |
| Cross-source joins in DuckDB | ◐ | ◐ | ○ | ◐ | ○ |
| `INFER` with a model task | ◐ | ◐ | ○ | ◐ | ○ |
| `EFFECT … UPDATE TARGET … MAPPING …` (long form) | ◐ | ◐ | ○ | ◐ | ○ |
| `EFFECT … COMMAND` postlude (long form) | ◐ | ◐ | ○ | ◐ | ○ |
| `CREATE [OR REPLACE] TABLE` | ◐ | ◐ | ○ | ◐ | ○ |
| `EFFECT UPDATE … ID …` (short form) | ◐ | ◐ | ○ | ○ | ○ |
| `EFFECT UPSERT / DELETE … ID …` (short forms) | ○ | ○ | ○ | ○ | ○ |
| `EFFECT INSERT`, `EFFECT STORE`, `EFFECT COMMAND … ID …` (short forms) | ○ | ○ | ○ | ○ | ○ |
| `contents` sources (`content_ref`) | ◐ | ◐ | ○ | ○ | ○ |
| `LIST_FILES` in a Local Project | ◐ | ◐ | ○ | ○ | ○ |
| `SERIALIZE` to JSONL Content | ◐ | ◐ | ○ | ○ | ○ |
| Store Content through an explicitly adopted file target and a fully specified Effect command | ◐ | ◐ | ○ | ○ | ○ |
| SQL `INSERT` / `UPDATE` / `DELETE` statement Effects | ○ | ○ | ○ | ○ | ○ |
| Checkpoints and approval | ◐ | ◐ | ○ | ◐ | ○ |
| `--stop-before commit` / `stopBefore` | ◐ | ◐ | ○ | ○ | ○ |
| Reconciliation of unknown outcomes | ◐ | ◐ | ○ | ◐ | ○ |
| Named Results and delivery | ◐ | ✔ | ◐ | ✔ | ○ |
| `NEAREST` shorthand and vector functions | ○ | ○ | ○ | ○ | ○ |
| Graph construction, `MATCH` and graph operations | ○ | ◐ | ○ | ◐ | ○ |
| Event operations | ○ | ◐ | ○ | ◐ | ○ |
| Local Host (embedded) | ✔ | ✔ | ◐ | — | — |
| Remote Host over HTTPS | — | ✔ | ✔ | ✔ | ○ |

"Node" is the `@actql/node` package; "Python" is the `actql` package. The
CLI column covers the native `actql` command.

In the current Linux x64 distribution tests, a Local installation can be
shared by the CLI and Node when both use the same adopted installation and
Account. The Salesforce recovery test starts an Update from Node, approves
its Checkpoint through the CLI, and reads the saved Result from a separate
Node process without sending another provider request.

## v0.0.3 — Developer Preview

The npm release includes the `actql` CLI and `@actql/node` for macOS arm64
and Linux x64 with glibc 2.38 or newer. Python packages and ActQL Cloud are
outside this release.

Installed CLI and Node tests cover Local `LIST_FILES` joined to Content and
structured explanations for adopted Sources.

Both entry points also tested `SERIALIZE` to JSONL followed by a write to an
adopted file target. A separate process read the saved Result without an
additional write.

See the [v0.0.3 release notes](../../release/notes/v0.0.3.md) for the release
scope and known limits.

## Native CLI platforms

| Platform | Packaged runtime requirement | Distribution examples and qualification |
| --- | --- | --- |
| Linux x64/glibc | glibc **2.38 or newer**, including for `actql --version`; the bundled Local Crypto raises the minimum above that of the executable alone | Debian 13 meets the minimum; Debian 12 (glibc 2.36) is unsupported. The Debian 12 refusal and Debian 13 Local workflow were observed with x64 containers emulated on an arm64 host; those observations are not native-host qualification. |
| macOS arm64 | The current release qualification environment is macOS 26; earlier minimum support requires the final artifact ABI and installed acceptance | Intel Macs, Windows and musl Linux are outside the release. |

The Native npm package intentionally has no install-time platform-check script,
download or compiler. An install can succeed on an older glibc; execution then
refuses with exit 64. Compatibility checks remain at the launcher, including
when npm lifecycle scripts are disabled. The exact release manifest retains
the artifact-specific ABI and library requirements. See the
[CLI reference](../cli.md) and [Native package](../../packages/native-cli/README.md).

## SQL collection profile

The collection syntax follows the [compatibility profile](sql-compatibility.md):
explicit local order, existing NULL exclusion, and a candidate-key witness for
`ARRAY_AGG`. `IGNORE NULLS` is optional syntax, not a switch to another NULL
policy. Keyed scalar and grouped calls have focused Common compiler/execution
coverage. This does not establish acceptance of an unkeyed literal-CTE query,
or new ordinary installed-package acceptance on every environment. The ordered
unkeyed form retains `UnresolvedOrder`; the unordered form retains its named
syntax refusal. Final-candidate public Result and cause propagation must be
qualified separately from these component checks.

## Python backends and platforms

The `actql-sdk` package supports Python 3.11 or later. Use
`Client.connect` or `AsyncClient.connect` to reach an existing HTTPS Host.
Run, Result, cancellation and Checkpoint operations depend on that Host's
capabilities and the account's authorization. Installed SDK verification
covers synchronous and asynchronous HTTPS Result reads on Linux x64 and
macOS arm64. See the [Python guide](../guides/python.md) for the API.

## Connectors

Every Connector page describes the full v0.1 surface: reads, record
Effects, tables and content, operations, Preview and reconciliation. The
columns say what runs today.

| Connector | Read | Record Effects | Tables and content | Operations | Preview and reconciliation |
| --- | --- | --- | --- | --- | --- |
| DuckDB | ✔ | ◐ insert, update | ○ | — | ○ |
| Local files | ✔ | ○ | ◐ store rows, long form | ○ | ○ |
| Google Cloud Storage | ◐ | ○ | ◐ upload, long form | ○ | ○ |
| Salesforce | ◐ | ◐ single-record update | ○ | ○ | ○ |
| Google Sheets | ◐ | ◐ append | ○ | ○ | ○ |
| GitHub | ◐ | ◐ create | ○ | ○ | ○ |
| Snowflake | ○ | ○ | ○ | ○ | ○ |
| BigQuery | ○ | ○ | ○ | ○ | ○ |
| HubSpot | ◐ declared object reads (Node) | ◐ mapped update (Node) | — | ○ | ○ |
| Slack | ○ | ○ | ○ | ○ | ○ |
| Notion | ◐ declared user list (Node) | ○ | ○ | ○ | ○ |
| kintone | ◐ declared record reads (Node) | ◐ mapped update, delete, keyed upsert (Node) | ○ | ○ | ○ |
| Tableau | ○ | ○ | ○ | ○ | ○ |
| Google Drive | ○ | ○ | ○ | ○ | ○ |
| Gmail | ○ | ○ | ○ | ○ | ○ |
| Google Calendar | ○ | ○ | — | ○ | ○ |
| Amazon S3 | ○ | ○ | ○ | ○ | ○ |

"Preview and reconciliation" means the apply-time condition check
(`full_diff` with a conflict outcome) and the evidence-based lookup of a lost
reply that each Connector page describes.

### Installed Connector evidence

The table below records the installed Node cases for these experimental
routes. Each development artifact is bound to the checkout that produced it.
Live API acceptance on a current candidate requires its own evidence.

| Connector and resource | Operation | Ordinary installed evidence | Live API on current candidate |
| --- | --- | --- | --- |
| HubSpot companies | Read and mapped update | Controlled HTTPS. The development cohort from checkout `6d9339da` covered signed approval, one update, and the same Run in a separate Saved process. [Connector checks](https://github.com/actql/actql/actions/runs/46002490613/job/140521694135) | Unverified |
| kintone records | Read, mapped update, revision-guarded delete and keyed upsert | The same development cohort covered update and authored delete, upsert of an existing record, and upsert of an absent record over controlled HTTPS. The upsert cases observed one update or one create respectively. Saved used the original Run. [Connector checks](https://github.com/actql/actql/actions/runs/46002490613/job/140521694135) | Unverified |
| Notion users | List users | The development cohort from checkout `f2f03c2b` returned three rows across two requests in the installed authoring case. A separate Saved process returned the original Result without another request or secret resolution. Both first closes passed. [Notion acceptance](https://github.com/actql/actql/pull/3702) | Unverified |

The HubSpot and kintone update controls use the shared mapped UPDATE
construction. HubSpot uses its marker and read-back evidence. kintone
retains its API revision checks. These observations cover the tested
operations on Node. Support on other Hosts and the broader apply-time
condition and reconciliation surface use their own acceptance evidence.
