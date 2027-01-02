# CLI reference

`actql` drives Programs from the command line: check them, see their plan, run
them, approve what they want to write, and follow the Run until it ends. This
page describes that workflow. Use `actql --help` to see the commands available
in your installation.
For a guided first run, start with the
[Quickstart](getting-started/quickstart.md).

```sh
npm install -g actql
actql version
```

The packaged CLI supports macOS arm64 and Linux x64 with **glibc 2.38+**.
Debian 13 meets this Linux minimum; Debian 12 (glibc 2.36) does not. The bundled
Local runtime requires it even for `actql --version`. See the
[platform matrix](reference/status.md#native-cli-platforms) for qualification limits.

Installation deliberately remains free of platform-check lifecycle scripts.
`npm install` may succeed on an unsupported glibc; the launcher checks the
installed artifact and runtime requirements before execution and exits 64 on
an unsupported platform. This preserves the no-download, no-compiler install
path and works when lifecycle scripts are disabled; successful installation is
not a compatibility check.

## The golden path

```sh
actql check churn-risk.aql        # static validation, reads nothing
actql explain churn-risk.aql      # the plan, reads nothing
actql run churn-risk.aql          # reads, computes, writes (or stops at a Checkpoint)
actql status run_…                # where the Run is
```

When policy defers a write, `run` prints the Run and Checkpoint references
and exits with the Run in `waiting_checkpoint`. Decide with `approve` or
`reject`, then follow it with `status`:

```sh
actql approve ckpt_…
actql status run_… --watch
```

`run` never prompts. It is safe to call from automation: it returns as soon as
the Run reaches a stable state — waiting for a decision, waiting for
reconciliation, or finished — and `--json` gives you that state as data.

Two flags look alike and mean different things: `--json` prints the
**command's result** (a Run state, a check report, a plan) as JSON; `--format`
chooses the encoding of **Result rows** (`table`, `json`, `jsonl`, `csv`) on
`sql`, `aql` and `result`.

Use `actql --help` for command descriptions and `actql <command> --help`
for argument descriptions. On `check`, `explain`, and `run`, `--format` selects
Program syntax rather than Result row encoding.

### Run inline source

```sh
actql run --source 'SELECT 42 AS n' --format sql --json
actql run --source 'FROM crm.accounts |> LIMIT 10' --format aql
```

Use `--source` with an explicit `--format` in place of a positional file or
`--program-file`. The same `run` options apply, including `--params`,
`--stop-before commit`, and Local output and receipts. Inline Programs can
propose Effects under the current Host policy. The `sql` and `aql` quick-query
commands remain read-only.

File and inline submissions with the same text, format tag, parameters, and
stop boundary have the same input identity. A positional file with no
`--format` uses `aql-text`. Passing identical text inline with `--format aql` gives a
different submission CID. Reusing the same request ID and original submission
reference for that input causes a conflict. Use `--format aql-text` to replay
the original file input inline.

Use `run --program-file program.json --format json` for a structured Program.
Use `run` for any file, named submission, caller-saved reference or stop
boundary. For a Run already accepted by an earlier version, keep using
`lookup-submission` or `status` with the original reference. An older
structured submission can have a different intent CID from an identical
document submitted through `run --format json`.

## Starting a project

Embedded Local state has one active Host owner. A second Embedded Local command
that tries to open the same project's state concurrently receives an ownership
refusal. Let the current owner finish and close before opening that state from
another Embedded Local command. Keep the original Run references for recovery.

On an adopted Local project, you can submit a Program with
`run --request-name <name> --submission-ref-file <file> --operation-attempt-id <id>`.
Obtain the candidate reference first with `new-submission --request-id <nonce>`.
The same name and input resolve to the original Run. Different input under the
same name returns `LocalSubmissionIntentConflict`.

Save the Run reference from `lookup-submission` or the SDK's `execution.ref`.
Use `attach --ref-file run.json` to obtain the saved reference and its revision.
Use `wait --ref-file run.json` to observe the Run state. With `--since <revision>`,
`wait` requires a newer state. After a Host interruption, use
`reconcile --ref-file run.json` to recover a recorded approval on a Run that
is still `resuming`. Then use `wait` to follow the original Run.

### Share one authenticated Remote Host

An operator explicitly starts one public Host with an authenticated HTTPS
listener. The Host alone opens the project's storage. Independent CLI
processes connect over Remote transport to submit queries and read shared
Saved results. Follow the [shared Host setup](design/shared-cli-host.md#existing-execution-and-transport-owners).

For this route, use a package cohort with a verified `remote-http` member. Pass
that installed library's absolute path as `--http-library` with the endpoint,
connection, token and mTLS options on each command. See the
[Remote transport options](../src/cmd/native_client/README.md).

1. Before sending input, use `new-submission --request-id <nonce>` and save
   the returned candidate Submission reference. Save an invocation attempt ID
   for the command as well.
2. Submit with Remote `run --program-file program.json --format json`,
   `--request-name <name>`, `--submission-ref-file <file>` and
   `--operation-attempt-id <id>`. You can add `--request-id <nonce>` to
   assert the saved nonce. On a ready response, save `ref` for later reads.
   The response also includes the observed Run `state`. A held response
   carries the Host's original Submission reference in
   `outcome.submissionRef`, which may have an earlier epoch. A name already
   bound to different input returns `conflict` and exits with status 1.
3. If the response is lost, use `lookup-submission --submission-ref-file <file>`
   with the saved original when you have it. Otherwise, look up the candidate.
   A candidate for an already-bound name can remain `unresolvable` if you
   never received the original. Keep the reference and attempt for recovery,
   and use lookup without resending the submission.

For a Run started by the Node SDK, save its original `execution.ref` as
`run.json`. An authorized CLI caller can use `status --ref-file run.json`,
even while the Run waits at a Checkpoint. The Run ID printed in status is not
itself a reference file.

From the review application, select the exact Checkpoint with
`client.checkpoints({checkpointId})` and inspect its bound projection with
`client.reviewCheckpoint(checkpoint)`. After the reviewer decides, use the
application's Host-configured reviewer signer:

```js
import {signCheckpointAnswer} from '@actql/node';
import {writeFile} from 'node:fs/promises';

const answer = await signCheckpointAnswer(checkpoint, 'approved', signer);
await writeFile('answer.json', JSON.stringify(answer), {flag: 'wx', mode: 0o600});
```

The helper signs an answer without sending it or transferring key custody.
For an Effect approval the signer uses the original Run's authority scope.
Pass the original single signed answer to the same HTTPS Host:

```text
actql --mode remote <Host connection options> resolve --signed-answer-file answer.json
```

The file, relative to `--connection-root`, is one public
`SignedCheckpointAnswer` object, not an array or a Run receipt. The command
does not create a signature; `approve <checkpoint>` and `reject <checkpoint>`
with CLI-managed signing are Embedded Local commands. The Remote Host still
checks the authenticated caller, exact original Checkpoint and proof.
A `committed` or `duplicate` reply acknowledges the signed decision only;
use the original Run reference with Remote `status` or `wait` to observe
its continuation. After `ResolutionUnknown`, keep the original answer and
Run reference. Do not sign a replacement or resubmit the Program.

### Check, run and observe over HTTPS

Use the same Remote connection flags for each command. Program paths,
Submission references and Run references are relative to `--connection-root`.

```text
actql <Host connection options> check query.sql --format sql --json
actql <Host connection options> explain query.sql --format sql --json
actql <Host connection options> new-submission --request-id example
actql <Host connection options> run query.sql --format sql --submission-ref-file submission.json --operation-attempt-id example-submit
actql <Host connection options> status --ref-file run.json --watch --until final
actql <Host connection options> inspect --ref-file run.json
actql <Host connection options> explain --ref-file run.json
actql <Host connection options> result --ref-file run.json --result main --attempt-id example-read
actql <Host connection options> checkpoint list
actql <Host connection options> checkpoint review <checkpoint-cid>
```

Save the `new-submission` reply to `submission.json`. A ready `run` reply
contains the admitted Run `ref` and the state returned by waiting for the Run
to become stable. Save the `ref` object itself to `run.json`. A waiting
Checkpoint is a stable observation. `status --watch --until final` follows
the same Run until a final outcome and accepts a `--timeout` such as `30s`.
Keep the original Submission reference if a reply is lost. Use
`lookup-submission` with that reference before taking further action.
For inline execution, replace `query.sql` with `--source '<SQL text>'` and
retain the explicit format and original references.

`result` writes the named saved Result to stdout as JSON Lines by default.
Use `--format json` or `--format csv` when the Host grants that format.
If an HTTPS Result read returns HTTP 403 with `ClientConnectionDenied`, the
CLI writes that code and the original attempt ID to stderr, leaves stdout
empty and exits with status 1. A lost response still yields `ResultReadUnknown`
with the original attempt ID.

`checkpoint review` returns the original bounded review artifact as a JSON
envelope with Base64 bytes and its content ID.

### Initialize a Local project

```text
actql init [--template source-free|churn-risk-mock|deal-review-mock] [<directory>]
```

`init` creates a Local project with a `.actql` Store and its local signing
key. By default the project selects `mock`, supplies empty Mock declarations
and seed data, and leaves `dev` and `prod` as empty profile entries.
`--template source-free` prepares an ordinary Local project with empty connector
and model registries. An explicit `--host-config` uses that template by
default. The example templates include a complete Program and fixtures that
run without credentials. The [Quickstart](getting-started/quickstart.md) starts from
`actql init --template churn-risk-mock`.

Fresh Native Local projects select the existing finite retained-record count
of 100,000 for the Journal and Store. Journal snapshot storage remains bounded
at 8 MiB; the count is not an allocation or a promise that every record fits.
Each different admitted intent consumes its original retained slot and bytes.
Checks and Saved reads do not consume a fresh-intent slot, and an original
reference replay keeps its existing identity. Expiry does not erase history.
Existing projects keep their original configuration; initialization does not
resize an admitted owner. Operators can select smaller finite
`native.local.journal_record_limit` and `journal_snapshot_bytes` values before
adoption. Exhaustion reports `CapacityExceeded` before a fresh append. Preserve
the retained project and use a separately initialized project for new work;
do not delete Journal history or keys to recover capacity or recreate Saved
results. The legacy absolute-profile initializer keeps its eight-record limit.

## Quick queries

```text
actql sql <query> [--parameter-declarations-file <file>] [--params <file>] [--format <table|json|jsonl|csv>] [--output <file>] [--json]
actql aql <query> [--parameter-declarations-file <file>] [--params <file>] [--format <table|json|jsonl|csv>] [--output <file>] [--json]
```

```text
$ actql sql "SELECT id, name FROM crm.accounts WHERE owner = 'kim' LIMIT 3"
id    name
----  -----------
001…  Acme
002…  Globex
003…  Initech
```

**`sql`** takes an ordinary `SELECT`; **`aql`** takes Pipe syntax
(`FROM … |> …`). Both read through the configured Connectors and print the rows
(`table` by default). They are the command-line form of the libraries' `sql()`
and `aql()`: read-only, no Effects, no Checkpoints. A query with an Effect is
refused; put it in a Program file and use `run`.

For quick queries, `--json` selects structured command diagnostics on stderr.
It does not change the Result row encoding chosen by `--format`, wrap successful
rows in a command-response object, or turn a delivery failure into success.

For `@name` parameters, `--parameter-declarations-file` supplies a JSON object
of named value contracts; `--params` supplies a separate JSON object of values.
Values do not infer types or nullability. For example, save these two files:

```json
{"id":{"type":"number","nullable":false}}
```

as `declarations.json`, and:

```json
{"id":7}
```

as `parameters.json`, then run:

```sh
actql sql 'SELECT @id AS id' --parameter-declarations-file declarations.json --params parameters.json --format jsonl
```

The result is `{"id":7}`. An undeclared parameter, a missing required value or
a value outside its declared contract is refused. The same option works with
literal Pipe queries through `aql`.

Program, declaration and parameter file paths may be absolute or relative to
the selected input directory (the working directory by default). Ordinary file
names preserve spaces and Unicode; the same byte, JSON and value-contract
limits apply.

With an independently adopted File read policy and an explicit `json`, `jsonl`
or `csv` format, `--output` delivers that saved Result to an exclusively
created file:

```sh
actql sql 'SELECT 1 AS id' --format jsonl --output rows.jsonl
```

The File policy must already authorize the selected Result and destination.
Existing destinations are preserved. A delivery failure after submission
reports the original Run ID; inspect that Run instead of repeating the query.
Outside a project, `result <run-id>` and `status <run-id>` restore the existing
default Local Host; they do not initialize an absent Host. Explicit Remote or
installation selections retain their precedence.

## Configuration

The CLI looks for `actql.config.json` in the current directory and its
parents. Paths in it are relative to the file:

```json
{
  "version": "actql-config/0.1",
  "connectors": "./connectors.json",
  "model_tasks": "./model-tasks.json",
  "state_dir": "./.actql",
  "profile": "mock"
}
```

| Field | Meaning |
| --- | --- |
| `connectors` | Connections to external systems and their credentials references ([Connectors](connectors/README.md)) |
| `model_tasks` | Path of the model task registry, `model-tasks.json` ([Models and INFER](guides/models.md)) |
| `state_dir` | The Store: Runs, observations, Checkpoints, Results. Keep it out of version control |
| `profile` | `mock` replaces every Connector and model with stand-ins that answer from the `mock` fixture files |
| `mock` | The fixture files: records per Connector and answers per model task |

Who may do what, and who may approve — `account_config`, `effect_policy`,
`signers` — is Host configuration, read from `~/.config/actql/host.json` or
the file named with `--host-config`, never from a project file
([Local and remote Hosts](guides/hosts.md#a-local-host-in-a-project)).
Every command accepts `--config <file>` to use another project file. Command
flags override the file. The full schema is in the
[configuration reference](reference/configuration.md).

### Host configuration paths with symbolic links

Native Local opens the Host configuration without following symbolic links in
its directory path. This check applies during `init` and during first Local
adoption when Host signing is required. A linked directory can produce this
diagnostic.

```text
actql-native-client: LocalCommandPreparationUnavailable:operator-host-open:adoption
```

On macOS, this can happen when `HOME` is under `/var/folders/…` because
`/var` links to `/private/var`. Use the physical path for `HOME` or pass
the physical path of an existing Host configuration with `--host-config`.

## Core commands

```text
actql check <program> [--params <file>] [--json]
actql explain [<program>] [--params <file>] [--verbose] [--json]
actql explain --run <run> [--verbose] [--json]
actql explain <program> --explanation-json
actql run <program> [--params <file>] [--stop-before <boundary>]
                    [--deliver <result=format:file>] [--output <file>] [--receipt <file>] [--json]
```

**`check`** validates the Program against the definitions the Host publishes:
names, types, model tasks, Effect targets and the permissions it would need.
It reads no business data and calls no provider. It exits 0 for a valid
Program and 1 for an invalid one, printing each reason with its code and line
([check reasons](reference/check-reasons.md)). Valid does not mean runnable
here and now: the report also says whether the Program is `runnable` and, if
not, why — a parameter not yet bound, a Capability this Host lacks, a model
task not registered. Read that field, not the exit code, to decide whether to
`run`.

The default `check` display separates validation (`Valid`, `Invalid`, or
`Undetermined`) from `Runnable: yes/no`. Problems and unmet requirements include
the original reason code, catalog advice, and disclosed location. Text locations
show one-based line and UTF-8 byte columns, plus the original zero-based byte
range and its exact/approximate precision; structured inputs use JSON pointers.
Analysis limits and incomplete observations remain visible. `--json` preserves
the complete original CheckOutcome, including identities and structured facts.

**`explain`** prints the compiler plan: logical operations, their inputs,
and any Site, Engine, pushdown or approval information available to the Host.
Decisions that depend on runtime data, such as the engine for a join, can
remain unknown. It creates no Run, reads no business data and calls no model. It uses the same Program parameters and Host
configuration as `run`. For a structural Explanation from an installed
Local Host, use `--explanation-json` instead of `--json`.
`explain --run <run>` reads the original compiler plan when that Local Run
retained one. See [Plans and pushdown](guides/plans-and-pushdown.md).

Human `explain` output starts with numbered logical operations, authored names,
and inputs linked to the exact original step and output port. These numbers
are display labels, not execution order or stable IDs. The current Local static
projection explicitly marks Site, Engine, pushdown, and unobserved quantities
as unavailable or unknown rather than guessing. Declared Effect targets and
contract approval minima remain separate from current permission and decisions.
`--verbose` includes full identities and port locators; `--json` retains the
original machine response unchanged, even together with `--verbose`. The same
summary/detail choice applies to the recorded compiler map in `explain --run`;
it does not invent runtime choices absent from that record.

**`run`** checks the Program, then executes it as a durable Run. Options:

| Option | Meaning |
| --- | --- |
| `--params <file>` | JSON values for `@name` parameters |
| `--stop-before commit` | Stop at a Checkpoint before the first Effect is applied, even if policy would allow it. Use it to see what would be written. `commit` is the boundary name; it is the only one in 0.1 |
| `--deliver <result=format:file>` | Write a named Result to a file as `json`, `jsonl` or `csv` (repeatable) |
| `--output <file>` | Write the sole Result to a file |
| `--receipt <file>` | Save the Run receipt (reference and outcome) for later verification |
| `--json` | Print the Run state as data instead of the human summary |

`run` publishes Results and reports the Run state; it does not stream rows.
Read them with `result` or deliver them to files. `run --output` writes the sole
Result as JSONL; repeated `--deliver` entries select their own formats.
`run --receipt` exports the original Run receipt, independently of per-delivery
receipts. Existing destinations are not replaced. If export or delivery fails
after admission, inspect the reported original Run instead of resubmitting the
Program; files already delivered are not rolled back.

## Operations on a Run

```text
actql status <run> [--watch [--until <state>]] [--timeout <duration>] [--json]
actql approve <checkpoint> [--signer <id>] [--wait] [--json]
actql reject <checkpoint> [--signer <id>] [--json]
actql cancel <run> [--json]
actql reconcile <run> [--effect <name>] [--json]
actql result <run> [--result <name>] [--format <json|jsonl|csv>] [--output <file>]
                   [--deliver <result=format:file>] [--receipt <file>] [--json]
```

**`status`** reads the Run's state once — its Checkpoint if it is waiting,
the outcome of each Effect item once they exist — and sends nothing to any
external system. `--watch` prints each change and returns at the next state
that needs you: `waiting_checkpoint`, `needs_reconciliation` or a final state.
`--watch --until final` keeps following through approvals; `--timeout` bounds
either. A request that policy held before the Run started shows as `held`
with its Checkpoint, and `approve` resolves it the same way.

For a saved Local Run, Result availability is a current observation of that
Run's original Store and retention policy, separate from its immutable outcome.
An unconfirmed Store query remains `unknown`; availability grants no payload
read or delivery permission. A logical availability change advances the existing
saved observation revision without starting the Run again. Pending physical
cleanup remains a command failure rather than an availability acknowledgement.

If the adopted Source settings file is absent, the CLI and SDK can still read
saved Runs and Results from the original installation. The current Account,
Run policy, and saved Store must be available, and this opening cannot start
new work.

**`approve`** and **`reject`** answer a Checkpoint — one inside a Run, or
one that held a request before the Run started. The answer is bound to the
exact preview the Checkpoint holds. When `signers` are configured, it is
signed with `--signer` (or the default signer); a Local Host with no signers
signs with the local key `actql init` created, which identifies the machine's
user, not a verified person. Approving continues the
same Run without redoing finished work; `--wait` follows it. Rejecting ends
the Run as `cancelled` with nothing sent (or `needs_reconciliation` if an
earlier write's outcome is still unknown).

For Native Local File Effects, repeating `approve` on the same Checkpoint
can continue its recorded approval if the original intent still awaits its
first claim. The Host checks the saved signed decision, current authority and
dispatch custody before claiming it. A previously claimed intent or uncertain
write requires the existing reconciliation path.

**`cancel`** asks the Run to stop. It becomes `cancelled` once stopping is
confirmed and no outcome is unknown; writes already applied stay applied.

**`reconcile`** asks the Host to resolve an unknown Effect outcome by checking
with the external system, through the Connector and contract recorded in the
Run — there is no flag to point it at another connection. It never resends
the write. If the outcome is still unknown, the Run stays in
`needs_reconciliation` and the attempt is recorded.

For Native Local File Effects, `reconcile --ref-file <path>` settles the
original Run when its committed publication and saved File responses can be
confirmed. The existing saved approval and current Run authority must still
match. Reconciliation leaves unresolved evidence in custody and never repeats
the File write. While the original owner is still running, `reconcile`
returns the current state of that Run. `status` and `result` remain read-only.

**`result`** reads a named Result of a finished Run — to stdout with
`--format`, or to files with `--output` / `--deliver`. `--receipt` saves a
delivery receipt for `verify output`. One requested delivery writes the existing
canonical receipt object unchanged. Multiple requested `--deliver` selections
write an ordered JSON array of the successful per-delivery receipt objects;
partial failure still uses an array with zero or one object. Each destination
has its own outcome and receipt. Exporting the array does not certify aggregate
success or roll back files, and retrying receipt export must not resend output.
`run --receipt` remains a Run receipt.

For Native Local stdout, use `--format json` for a JSON array. Native Local
supports `json`, `jsonl`, and `csv`, not `table`. `--json` selects the command
response envelope, not the row format, and requires `--output` or `--deliver`
for Native Local `result`.

Fresh Native Local projects use the requested Result from that Run's committed
manifest. The selected principal, connection, Data Policy, retention, delivery
permission, and read limits still apply. An explicitly adopted `result_names`
list limits selection to those names. Requested-original selections carry
an explicit authority marker. Opening a selection without that marker
refuses it without rewriting the retained configuration.

Native Local file delivery creates each destination exclusively. Repeating the
same Run, Result, format and destination inspects the existing attempt first:
a completed output must still match its original file identity and bytes;
unresolved attempts are not resent. Existing unrelated files are not replaced.
Receipt export also uses exclusive creation, so choose an absent receipt path.

```sh
actql result run_… --deliver answer=jsonl:answer.jsonl --deliver answer=csv:answer.csv --receipt deliveries.json
actql verify output deliveries.json answer.jsonl --json
```

```text
$ actql result run_… --result updates --format jsonl
{"id":"001Acme","notes":"Evaluating a competitor; usage down since June.","active_users":4,"trend":"down","risk":{"outcome":"ok","value":{"level":"high","reason":"falling usage and a competitor evaluation"}}}
```

## Discovery

Inspect the Catalog files selected by the project's configuration. Run
`check` or `explain` with the same Program to diagnose its visible resources.

To inspect the Program schema:

```text
actql schema
```

`schema` writes the registered Program JSON Schema as one JSON object followed
by a newline. It does not inspect a database, select a project, initialize a
Local Host or create a Run. It works in an empty directory without credentials.

## Integrity

```text
actql verify output <receipt> <output> [--json]
actql version
```

**`verify output`** checks a delivered Result file against its receipt. The receipt file accepts one closed Result delivery receipt object or
an array of at most 16 such objects (64 KiB total). Every supplied object and
self-CID must validate, including nonmatching members. The explicit output is
read with a 512 MiB limit and must match both its byte count and SHA256. An empty
array, zero matches, an invalid unrelated object or a modified CID fails.
Equal bytes may match several legitimate receipts: `--json` reports all distinct
matching `receipt_cids`, `matching_receipt_count`, `supplied_receipt_count`,
`byte_count`, `sha256`, and `verified: true`. Other valid receipts make no claim
about unprovided files. Verification is an integrity check and grants no
read, delivery or Effect authority.

`doctor` is a v0.1 target, unavailable in the current Native CLI. Its planned
form is `actql doctor [--connect] [--json]`: local installation/configuration
diagnostics, with explicit `--connect` for reachability checks. No current
command supplies that combined diagnosis. `actql --help` and
`actql <command> --help` describe syntax; they do not check configuration,
Store files, keys or provider connectivity. See
[environment troubleshooting](guides/debugging.md#the-environment) for the
current same-Program and existing-Run diagnostics.

## Profiles

`--profile mock` (or `"profile": "mock"` in the configuration) runs the
Program against mock Connectors and a mock model. The records and model
answers come from the files named under `mock` in the configuration. Every
mock Connector records writes without sending them anywhere, so a Program
can be developed, tested in CI and demonstrated with no credentials. The Checkpoint, approval and status flow is the same as with
real systems.

## Output and exit codes

Commands print a human summary by default and stable JSON with `--json`.
Progress goes to stderr, results to stdout or the files you name. The current
Native CLI has no `--redact` option. Before sharing output, manually remove
secrets and private names, parameter values, Run references and Preview values,
while retaining relevant reason codes and report structure. This does not
happen automatically; see [Getting help](guides/debugging.md#getting-help).

| Exit code | Meaning |
| --- | --- |
| `0` | The command completed. For `run`, read the state to tell success apart from waiting for approval or reconciliation. A successful `status` read returns 0 for any Run state. |
| `1` | `run` returned a confirmed `failed` Run state, or the command failed. Examples include an invalid Program reported by `check`, a Run that could not start, and a transport failure. |
| `2` | The command line is invalid |

For a confirmed `failed` Run, `run` writes the saved state to stdout.
On HTTPS, `--json` keeps the Run reference alongside the state. If HTTPS
returns a `refused` or `conflict` submission response to `run`, the CLI
keeps the response on stdout and exits 1. A held submission still exits 0.

Errors carry a stable code in both the human output and the JSON.
For a command error before a Run exists, `--json` writes one diagnostic
object such as `{"code":"ACTQL_E_PARAMETER_MISSING","message":"A required declared parameter has no supplied value or default."}`
to stderr and leaves stdout empty. Human diagnostics expose the same code and
message. `ACTQL_E_PARAMETER_INVALID` reports an original supplied-value type or
constraint rejection; neither code causes a second preparation or submission.
Diagnostics omit parameter values and authored Program text. A separate cleanup
failure remains a separate `ACTQL_E_CLEANUP_PENDING` diagnostic; it does not
erase the primary failure or establish cleanup completion. A real Run retains
its existing Run state, terminal outcome and delivery reports.

See [Saved Effect application refusals](guides/node.md#saved-effect-application-refusals)
for reasons a command may return while continuing an existing Effect.

Unknown commands, unknown options and extra arguments are errors; options may
come before or after the Program path.

## Next

- [Writing Programs](authoring.md): the language.
- [Effects and approvals](guides/effects-and-approvals.md): what a Checkpoint
  holds and who answers it.
- [Run lifecycle and recovery](guides/run-lifecycle.md): states, interruption,
  unknown outcomes.
- [Configuration reference](reference/configuration.md): every file the CLI
  reads.

### Interrupted first Local adoption

Local `adopt` and `sql` use `results/.actql-publication.sqlite3` and
`state/client.sqlite3` in the installation directory. Explicit profiles use
the same locations. Their source, Effect, and File output policies must be
selected in the admitted configuration. For a new Mock installation, run
`adopt` with the project's declared configuration before running SQL.

If a first adoption stops after creating the Publication Store and before
committing the Journal, preserve the entire original installation directory
and stop every process using it. If this was a new installation and no Run was
accepted, choose an unused absolute path with `--state-dir` for new work.

```sh
actql --mode local --state-dir "$PWD/local-state-new" adopt
actql --mode local --state-dir "$PWD/local-state-new" sql 'SELECT 1 AS n' --format jsonl
```

Use that same directory for subsequent commands on the new Runs. If the
installation may contain accepted Runs, keep both databases, the adopted
Account, and the original files at their existing locations. Have the operator
verify the original Run and file identities before retrying work. Keep the
original directory available for reconciliation.
