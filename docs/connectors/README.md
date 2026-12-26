# Connectors

A Connector connects ActQL to one external system. In a Program you only see
names such as `salesforce.accounts`; authentication, paging, rate limits and
the shape of each API stay inside the Connector. This page lists Connector
capabilities and explains how to configure a connection. The
[○ Planned](../reference/status.md#status-by-environment) mark identifies
capabilities that still need an installed implementation.

## The Connectors

| Group | Connector | Reads | Record Effects | Tables and content | Operations |
| --- | --- | --- | --- | --- | --- |
| Databases & warehouses | [Snowflake](snowflake.md) | tables, views, ○ staged files | ○ insert, update, upsert, delete | ○ create table, store to a stage | ○ call, execute task |
| Databases & warehouses | [BigQuery](bigquery.md) | tables, views | ○ insert, update, upsert, delete | ○ create table, load from GCS | ○ call, run a query job |
| Databases & warehouses | [DuckDB](duckdb.md) | declared tables and views | ○ insert, update, upsert, delete | ○ create table, copy to a file | — |
| SaaS | [Salesforce](salesforce.md) | objects, ○ files | Result-backed create, update, upsert, ○ direct insert and delete | ○ store a file | ○ convert lead, send email |
| SaaS | [HubSpot](hubspot.md) | declared objects, ○ associations and engagements | mapped update, ○ insert, upsert, delete | — | ○ associate, enroll in a workflow |
| SaaS | [Notion](notion.md) | users, ○ databases, pages, page content | ○ insert, update, upsert, archive | ○ store a file block | ○ append blocks |
| SaaS | [kintone](kintone.md) | app records and subtable fields, ○ attachments and contents | mapped update, keyed upsert, revision-guarded delete, ○ standalone insert | ○ store an attachment | ○ update status |
| SaaS | [Slack](slack.md) | channels, conversations, message history, users, ○ files and contents | ○ update, delete messages | ○ share a file | ○ post, reply, react, archive channel |
| SaaS | [GitHub](github.md) | issues, pull requests, issue comments, ○ repositories, commits, repository files | create an issue comment, ○ create issues or pull requests, update, delete | ○ commit a file | ○ merge, close, request review, add labels |
| SaaS | [Tableau](tableau.md) | ○ workbooks, data sources, views, view data, flows | ○ update, delete | ○ publish a data source | ○ refresh, run flow |
| Google | [Google Sheets](sheets.md) | declared ranges, ○ list tabs | append, ○ keyed update, upsert, delete | configured range update, ○ generic STORE and new sheet | configured clear range |
| Google | [Google Drive](drive.md) | ○ files, folders, contents, comments | ○ update, delete (trash) | ○ upload | ○ copy, share, purge |
| Google | [Gmail](gmail.md) | threads, labels, ○ messages, drafts, attachments and contents | ○ update labels, trash, create drafts | ○ attach to a draft | ○ send, reply, forward, purge |
| Google | [Google Calendar](calendar.md) | calendars, ○ events and free/busy | ○ insert, update, upsert, delete | — | ○ respond, move |
| Storage & files | [Google Cloud Storage](gcs.md) | objects, listings, versioned contents | ○ update metadata, delete | ○ upload | ○ copy, compose |
| Storage & files | [Amazon S3](s3.md) | ○ objects, contents | ○ update metadata, delete | ○ upload | ○ copy, restore |
| Storage & files | [Local files](local-files.md) | declared CSV, file listing and contents, ○ additional table formats and type inference | ○ delete | scoped long-form file STORE, ○ create table and general STORE | ○ move |

## Three things with similar names

- A **Connector** is the implementation: the code that knows how to talk to
  Salesforce or Snowflake.
- A **connection** is one configured instance of it: a name, an endpoint or
  account, and credentials. `salesforce_prod` and `salesforce_sandbox` are two
  connections of one Connector.
- A **resource** is something a connection exposes — an object, a table, a
  channel — and its **SourceView** is the typed, versioned contract for reading
  it: columns, types, key, paging.

## How a Connector appears in a Program

Every resource is a table-shaped source under the connection's name:

```sql
FROM salesforce.accounts AS a
JOIN snowflake.usage_30d AS u ON a.id = u.account_id
|> WHERE u.trend = 'down'
```

Columns and their types come from the Connector, so `check` validates a
Program against them before anything is read.

Writes are Effects. Record Effects name the connection, the resource and the
key:

```sql
|> EFFECT UPDATE salesforce.Account
     ID id SET (Churn_Risk__c = risk.value.level)
```

Operations such as sending, posting, and starting a job are Effects. They
use `EFFECT COMMAND` and the operation name. ○ The Slack example below is
planned.

```sql
FROM notifications
|> EFFECT COMMAND slack.post
     TARGET channel
     ID notification_id
     INPUT (text = message);
```

In the planned example, `slack.post` resolves to one versioned Command
contract: its input fields and types, the resource it acts on, the permission
it needs, what its Preview shows and how its outcome is confirmed. ○ The planned Gmail `send`, Tableau `refresh`, Slack `post`, and Drive
upload follow this design for preview, approval, and recording. See [Effects and approvals](../guides/effects-and-approvals.md).

## Files and content

Google Cloud Storage and Local files expose file content. File content for
○ Google Drive, Amazon S3, Snowflake, Salesforce, Notion, kintone, Slack,
GitHub, and Gmail is planned. The same authoring model applies to these
connectors.

| Step | Role |
| --- | --- |
| `LIST_FILES(connection.listing, …)` (the bare connection when it has one listing source) | Metadata only: `resource`, `version`, `path`, size, type. Nothing is downloaded. |
| `JOIN connection.contents ON resource AND version` | Reads the content of exactly those versions, as a `content_ref` with a `media_type`. |
| `content_ref` | A typed reference to captured bytes. It can be handed to `INFER`, stored elsewhere, or read as a typed table through a Connector that declares the format. |
| `SERIALIZE` | Turns rows into one file's content. It uploads nothing. |
| `EFFECT STORE` | Writes content to an object, file or stage, or rows into a declared table. |
| `CREATE [OR REPLACE] TABLE` | Writes rows as a new table in a Connector that has a catalog. |

Listing and reading are separate steps on purpose: a Program names the exact
versions it reads, the byte limit applies to a known set of files, and a file
replaced during the Run is a different version, never silently the same
document. [Working with files](../authoring.md#working-with-files) shows the
Program side.

## Connections and credentials

Connections live in the file `actql.config.json` points to as `connectors`
(by default `connectors.json`). One entry per connection:

```json
{
  "version": "actql-connectors/0.1",
  "connections": {
    "salesforce": {
      "connector": "salesforce",
      "instance_url": "https://acme.my.salesforce.com",
      "credentials": {"access_token": {"env": "SALESFORCE_ACCESS_TOKEN"}}
    },
    "snowflake": {
      "connector": "snowflake",
      "account": "acme-eu",
      "warehouse": "ANALYTICS",
      "database": "PRODUCT",
      "schema": "USAGE",
      "credentials": {"private_key": {"env": "SNOWFLAKE_PRIVATE_KEY"}}
    }
  }
}
```

Secrets are never written into the file. A credential field names an
environment variable (`{"env": "…"}`) or a file (`{"path": "…"}`); the
Host keeps the value and lends it to the Connector only for an operation
policy has allowed. A Program cannot name a URL, a credential or a connection
that is not configured. The Host turns this file into the Connector manifests
it uses internally; you never write those by hand.

Two connections can use the same Connector under different names — a
`salesforce_prod` and a `salesforce_sandbox`, for example — and a Program
refers to whichever it needs.

**Local and Cloud.** On a Local Host you supply your own credentials. ActQL
Cloud adds hosted OAuth for the Connectors whose providers require an
approved application; where that approval is pending, the Cloud still accepts
the same credential-based configuration as a Local Host. Each Connector page
says what the account needs. Which Connectors run today is on
[Implementation status](../reference/status.md).

An adopted HTTP Source profile can omit `limits` to use the shared Host
reader limits. If you supply `limits`, the Host checks the complete limits
object when it opens the Source.

## What `catalog show` tells you

`actql catalog show salesforce` describes a configured connection using the
Catalog the Host has stored. `catalog refresh` asks the system again.

○ This illustrative output includes planned delete, file STORE, and
command capabilities.

```text
Connection  salesforce  (Salesforce, catalog revision 2026-10-14T09:12Z)

Sources
  accounts      key id        id string, name string, description string, industry string, …
  contacts      key id        id string, account_id string, email string, …

Effects
  Account       insert, update, upsert (External_Id__c), delete   preview full_diff
  Contact       insert, update, upsert, delete                    preview full_diff
  ContentVersion store                                            preview targeted

Operations
  convert_lead  TARGET Lead  INPUT (account_id string?, opportunity_name string?)
  send_email    INPUT (template string, to string)

Capabilities
  projection, filter (=, !=, <, >, IN, LIKE, IS NULL), order, limit

Permissions
  read:  accounts.read, contacts.read
  write: Account.update, Account.create, …
```

An agent writes Programs against this, not against guesses.

## The mock profile

`--profile mock` (CLI) or `profile: 'mock'` (SDK) replaces every connection
with a mock that serves the records in `mock.data` and
applies writes to those records, so a Program can create a record and read it
back without credentials. The [quickstart](../getting-started/quickstart.md)
runs the churn-risk Program this way.

The switch to real connections is a change of configuration, not of the
Program: as long as the source names, columns, keys, Mappings and operations
mean the same in the mock and the real system, the Program runs unchanged.
Where the real system differs — a renamed field, a missing object — `check`
reports the difference; nothing runs under a quietly different interpretation.

## Capabilities and pushdown

Pushdown means the Source performs part of the Program. For example, an
eligible Salesforce comparison can appear in the SOQL request. A request
can also include a fixed field list, a configured range or a page size.
A page size of 100 still allows the Host to read several pages to find the
first ten rows that satisfy a filter.

In each Connector's pushdown table, ○ marks planned work at the Source.
The same SQL operation can already run on the Host. Pushdown must preserve
ActQL's handling of NULLs, text order and numeric precision. The Host still
checks permission for each protected read, transfer to a model and Effect.
See [Plans and pushdown](../guides/plans-and-pushdown.md).

## What every Connector page covers

| Section | What it tells you |
| --- | --- |
| **Sources** | The resources, their columns, their key and how far a read may reach. |
| **Types** | The system's types and the ActQL types they become; where precision is kept and where a type is unsupported. |
| **Effects and operations** | Every Effect and operation, with its target, inputs and outcomes. |
| **Setup** | The connection entry, the credentials and permissions a Local Host needs, and what the Cloud offers. |
| **Capabilities and pushdown** | Which operations run inside the system, and the conditions under which they keep ActQL's meaning. |
| **Preview and reconciliation** | How the Preview is built (`full_diff` or `targeted`) and verified at apply time, and what evidence settles a lost reply. |
| **Limits and cost** | Paging, rate limits, read ceilings, and what the external system charges. |
| **Example** | One read-only Program and one Program with an Effect or operation. |

Need a system that is not listed? [Building a Connector](authoring.md)
explains what a Connector declares and how to write one.
