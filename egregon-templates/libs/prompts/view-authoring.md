Authoring Views and ClusterViews: graph programs that draw a Workspace (or one namespace) in the Egregon graph window.

A View is a small Jsonnet program in Git. The ViewController evaluates it on a schedule against exactly the objects it declared and against Workspace telemetry, validates the resulting *scene* (a JSON document of nodes, edges, cards and panels) and stores it. The graph window only draws saved scenes; it never runs your program and never queries anything for scrolling or zooming.

# 1. Where Views come from

`View` (namespaced) and `ClusterView` (Workspace-scoped) have exactly three spec fields:

```yaml
apiVersion: egregon.ai/v1alpha1
kind: ClusterView
metadata: {name: default}
spec:
  programPath: view.jsonnet     # relative path beneath the Git source path of the parent Template/ClusterTemplate
  parameters: {recentWindowMinutes: 15}   # execution parameters (a JSON object), {} when none
  refreshInterval: 30s          # Go duration, default 30s, floor 15s
```

You never set a repository, revision, credential or principal: the code is the exact Git revision the Template-controller installed for the Run that produced the object. Authored manifests cannot forge that provenance (a reserved annotation is stamped by the controller; a View without it does not run).

Legal producers (the normal Run ownership rules apply, nothing else is accepted):

- a `TemplateRun` (of a Template or ClusterTemplate) may output a `View` in its own namespace only;
- a `ClusterTemplateRun` may output a `ClusterView`, and `View`s explicitly placed in namespaces.

Template source layout (same mechanism as every Template; `programPath` is a suffix beneath the source `path`):

```
egregon-templates/my-view/main.jsonnet   # rendered by the Template: outputs the View/ClusterView object
egregon-templates/my-view/view.jsonnet   # the program (NOT rendered as a manifest)
egregon-templates/my-view/lib.libsonnet  # optional helpers, imported relatively
```

```jsonnet
// main.jsonnet
function(window='15')
  {
    apiVersion: 'egregon.ai/v1alpha1', kind: 'ClusterView', metadata: {name: 'workspace-overview'},
    spec: {programPath: 'view.jsonnet', parameters: {recentWindowMinutes: std.parseInt(window)}},
  }
```

Register the source as a ClusterTemplate (see `egregon-templates/default-view/template.jsonnet` for a complete registration) and launch one `ClusterTemplateRun` through its `invoke` MCP operation with an eligible caller, as described below. The program the View executes stays at the installed SHA until a later successful sync of the parent Run installs another revision: pushing to Git HEAD does nothing by itself, and a failed or dry-run sync never retargets installed code. If the parent Template or Run is replaced or its repository access disappears, the View fails closed (status says why) instead of running something else.

The default transparent view of every Workspace is this same mechanism: ClusterView `default` from the `default-view` ClusterTemplate (`egregon-templates/default-view/`). Read it as a complete working example.

## A View in its own namespace: Template + TemplateRun

A namespaced `View` comes from a `TemplateRun` in the same namespace (of a namespaced `Template`, or of a `ClusterTemplate`). The Template renders only `main.jsonnet`, and takes the namespace as a parameter because the View must be output in the Run's own namespace.

```
egregon-templates/team-view/template.jsonnet   # registers the Template (once, by someone who may write Templates in the namespace)
egregon-templates/team-view/main.jsonnet       # the View object
egregon-templates/team-view/view.jsonnet       # the program
```

```jsonnet
// template.jsonnet: the namespaced twin of default-view/template.jsonnet. The Git credential is a Secret of the same namespace.
local egregon = import '../libs/egregon.libsonnet';
function(namespace='team-a', repository_secret_name='views-git', revision='main')
  egregon.template('team-view', namespace, 'egregon-templates/team-view', repository_secret_name,
                   egregon.parameters({ namespace: { type: 'string' }, window: { type: 'string', pattern: '^[0-9]{1,4}$' } }, optional=['window']),
                   repo_url='git@github.com:acme/views.git', revision=revision)
```

```jsonnet
// main.jsonnet
function(namespace, window='15')
  {
    apiVersion: 'egregon.ai/v1alpha1', kind: 'View', metadata: { name: 'team-overview', namespace: namespace },
    spec: { programPath: 'view.jsonnet', parameters: { recentWindowMinutes: std.parseInt(window) } },
  }
```

Launch the registered source through invoke, not by applying a Run manifest. The following caller is an Agent in `team-a`; use the actual source's current help and required parameters:

```bash
egregon help template/team-a/team-view/invoke
egregon template/team-a/team-view/invoke \
  --bind template_run=templaterun:team-a/team-view \
  --args '{"run_kind":"TemplateRun","run_namespace":"team-a","run_name":"team-view","parameters":{"directory":{"jsonnet":{"tlas":[{"name":"namespace","value":"team-a","code":false},{"name":"window","value":"30","code":false}]}}},"syncPolicy":{"automated":{"enabled":true}}}'
```

For a `ClusterView` register a ClusterTemplate (`egregon.clusterTemplate`, as `default-view/template.jsonnet`) and launch it through `clustertemplate/<name>/invoke` with `run_kind: ClusterTemplateRun`, a matching `template_run=clustertemplaterun:<run_name>` binding and no `run_namespace`. The caller must have a scope eligible for that launch; a namespaced Agent cannot use admin rights to bypass its ownership scope. A `View` placed in another namespace likewise needs a ClusterTemplateRun whose main.jsonnet outputs it there. If the intended output cannot be owned by the caller's Run, resolve the scope with the responsible owner instead of creating an ownerless Run through native APIs.

When retiring a personally launched view, its owner deletes the parent Run through `clustermcp/template-runs/delete_run` (`egregon run delete team-view -n team-a` for the example). Read the current tool help and use the recorded kind/name/namespace and lifetime. `delete_accepted` is not completed cleanup. Preserve finalizers and holds, and report refusal or an unknown outcome; do not use kubectl/raw API as a launch or deletion fallback.

## Publishing a change (all steps)

1. Edit `main.jsonnet`, `view.jsonnet` and helpers, commit and push to the branch the Template's `source.targetRevision` names. Everything the View needs is read from that one commit.
2. Pushing installs nothing. The parent Run installs a new revision only through a successful sync: with `syncPolicy.automated` the Run follows the branch when the controller next re-resolves it (an instance setting, minutes); to avoid waiting, annotate the Run once, `kubectl annotate templaterun team-view -n team-a egregon.ai/refresh=hard --overwrite` (`clustertemplaterun` for a ClusterTemplateRun; the controller clears the annotation when it has handled it). Without an automated policy, sync the Run by hand.
3. A successful sync stamps the new exact SHA into the View; its next render runs that code. A failed or dry-run sync leaves the old SHA installed.
4. **One Run is one pinned SHA: every push the Run syncs re-pins all Views and ClusterViews that Run outputs**, including those whose own files did not change. Keep unrelated views in separate Runs if they should not move together.
5. Check the result: `status.conditions[Ready]` is True, then read the render (section 7, "The child MCP"): `error` is null and `scene_sequence` advanced.

## What the Git host must allow

The controller prepares the installed commit with one shallow fetch of exactly that SHA (`git fetch origin <sha> --depth 1`), which is not necessarily the tip of any branch (a Run stays on its installed commit while the branch moves on). The repository host must therefore serve a commit by SHA: GitHub does, as does any server speaking Git protocol v2; a server that only advertises branch tips needs `uploadpack.allowReachableSHA1InWant` (or `uploadpack.allowAnySHA1InWant`). If the host refuses, the render fails with `checkout_failed` (the error carries Git's message), the last good scene stays visible and nothing else is tried: no full-history clone and no other credential. The prepared checkout holds the files of that commit only: its Git metadata is dropped after the commit is verified, so a program cannot read Git history. The checkouts share a bounded disk cache of the controller (a cold checkout reserves 512 MiB; the ones nobody is rendering from are evicted least recently used first); a repository whose checkout cannot fit fails the render with `checkout_failed` ("checkout capacity" or "checkout too large"), also keeping the last good scene, so keep the repository that holds Views small.

# 2. The program

```jsonnet
local view = import 'egregon.ai/view/v1.libsonnet';
{
  inputs(params):: { ... named selections ... },   // pure: depends only on params
  render(ctx):: view.scene(roots, nodes, edges, {zoom: ..., display: ...}),
}
```

- `import 'egregon.ai/view/v1.libsonnet'` is the single versioned author library (v1) embedded in the controller. Other imports must be relative paths inside the repository checkout: absolute paths, `..` that leaves the checkout and symlinks that leave it are refused.
- `inputs(params)` returns an object `{name: view.input(group, resource, opts)}`. It runs without telemetry.
- `render(ctx)` receives `ctx.params` (the View's `spec.parameters`), `ctx.scope` (`{kind: 'View'|'ClusterView', workspace, namespace}`), `ctx.inputs` (`{name: [objects]}`, deterministic order), `ctx.inputRefs` (`{name: [exact reference of each object]}`, the same names, lengths and order as `ctx.inputs`; section 3) and may call the telemetry natives. It returns the scene.
- Execution parameters (`spec.parameters`) are the only author input besides the program. **Display choices (filters, layout, camera, selection, local expansion) never change execution parameters or inputs**; they live in the saved scene's `display` block and the browser.

# 3. Inputs: what render sees

```jsonnet
inputs(params):: {
  namespaces: view.input('', 'namespaces'),                                   // core group is ''; cluster-scoped, so ClusterView only
  runs: view.input('egregon.ai', 'templateruns', {representation: 'full', fields: ['/metadata/ownerReferences', '/status/health']}),
  web: view.input('apps', 'deployments', {labelSelector: 'tier in (web,api),env!=dev', names: ['a', 'b']}),
  quotas: view.input('', 'resourcequotas', {namespaceSelector: 'team=payments'}),   // ClusterView only
  everything: view.input('*', '*'),                                           // wildcards: all list/watch-capable APIs
}
```

Selection options: `version` (omitted = the group's preferred version), `labelSelector` (native Kubernetes syntax), `names`, `namespaces` or `namespaceSelector` (ClusterView only; mutually exclusive), `representation` (`metadata` default, or `full`), `fields` (JSON pointers).

- `group`/`resource` accept `*`. Wildcards match only list/watch-capable, non-subresource APIs of the current Workspace; the set follows APIBinding/CRD changes. For a View, wildcards cover namespaced APIs only; naming a cluster-scoped resource or another namespace is a named error. A ClusterView covers the current Workspace only (namespaced and cluster-scoped; namespace selection constrains namespaced APIs and is an error for cluster-scoped ones).
- Unsupported or forbidden selections produce a *named error* and the previous good render stays; the program is never run with a silently incomplete "all kinds".
- `representation: 'metadata'` objects carry apiVersion, kind and the object's `metadata` only. `full` is the complete object (managedFields are never included). Use `metadata` whenever labels/owners/timestamps are enough: it is the cheap acquisition level.
- `fields` projects each object after exact routing to apiVersion, kind, `metadata.name|namespace|uid` plus the listed JSON pointers (`~1` escapes `/` in keys: `/metadata/annotations/egregon.ai~1display-name`). Arrays are projected whole. With `metadata` representation only `/metadata/...` pointers are allowed. **The identity projection carries only name, namespace and UID**: when a node must show or filter by labels, add `'/metadata/labels'` to `fields` (an input without `fields` keeps the whole `metadata`, labels included).
- Inputs are shared: the controller combines the filters of all active views into covering native list/watch selectors per API and re-applies each view's exact filter, so you never see a false positive from the sharing, and nothing is cached for views nobody is looking at.
- Object UIDs are exact identities. A same-name successor has a new UID.

## Exact references: `ctx.inputRefs` and `view.entries`

`ctx.inputRefs.<name>[i]` is the exact reference of `ctx.inputs.<name>[i]`: `{group, version, resource, namespace, name, uid}` (`group` is `''` for the core group; `namespace` is absent for cluster-scoped objects). `resource` is the plural name of the API the object was actually acquired through and the rest is the object's own metadata, so a reference can be used as a node's `resourceRef` as it is, for any kind, including kinds you never named (wildcards). It carries identity only (no spec, status or annotations), so the Secret ceiling is unchanged, and it costs no extra native read.

`view.entries(ctx, name)` pairs them: `[{object, resourceRef}]` in `ctx.inputs` order; it fails the render with a named error when the input was not declared by `inputs(params)` or the lengths differ. Do not guess plural names from `kind`: use `entries` (or, when you already know the resource, `view.resourceRef(obj, 'agents')`).

A wildcard input lists an object once **per API that serves it**: the same UID can arrive through several APIs (an Event is served by core `events` and by `events.events.k8s.io`), each entry with its own reference. The runtime never merges anything; a program that wants one node per object chooses one entry per UID **before** it builds visual IDs, deterministically, and may then enrich the chosen entry from narrower typed inputs by UID:

```jsonnet
inputs(params):: {
  all: view.input('*', '*', {fields: ['/metadata/ownerReferences', '/metadata/creationTimestamp']}),   // ordinary wildcard metadata input
  agents: view.input('egregon.ai', 'agents', {representation: 'full', fields: ['/status/activity']}),   // narrow state for enrichment
},
render(ctx)::
  local ref(e) = e.resourceRef;
  local sorted = std.sort(view.entries(ctx, 'all'), function(e) [e.object.metadata.uid, ref(e).group, ref(e).version, ref(e).resource]);
  local chosen = [sorted[i] for i in std.range(0, std.length(sorted) - 1)
                  if i == 0 || sorted[i - 1].object.metadata.uid != sorted[i].object.metadata.uid];   // first API per UID
  local agentByUid = { [a.metadata.uid]: a for a in ctx.inputs.agents };
  ...                                                                                                 // node ids: 'res/' + uid; resourceRef: e.resourceRef
```

Sorting once and keeping the first of each equal-UID run is O(n log n); avoid per-object scans of the whole array for large Workspaces. The default view (`egregon-templates/default-view/view.jsonnet`) is the complete working example of this pattern with a Workspace-wide wildcard.

# 4. Trust, scope and the Secret ceiling

- The controller reads inputs with its own native identity, not yours; a View may show anything its scope selects. Choose the scope deliberately: a `View` is limited to its own namespace; a `ClusterView` sees the current Workspace. There is no other-Tenant, physical-cluster, subresource or arbitrary kcp read.
- **Secrets are metadata only** (decision of the instance owner). Core `secrets` are always acquired as bounded metadata — name, namespace, UID, labels, ownerReferences, timestamps, resourceVersion; annotations (which can embed a last-applied copy of the whole Secret), finalizers and managedFields are dropped *before* the controller caches them. Asking for `representation: 'full'` or `fields` of core Secrets is an explicit error; in a wildcard selection Secrets arrive as that bounded metadata. Secret contents can never reach inputs, scenes, panels, MCP results or logs.
- Git credentials for the parent source are used by the controller privately to check out your code; they are never inputs.
- **Labels you put into a scene are visible.** `resourceLabels` (section 6) copies native labels into the saved scene, so every authorised viewer of the View and every caller of `get_render` can read them — including the permitted metadata labels of Secrets (their bounded metadata already carries labels; no Secret data or annotation is added). This is the existing metadata decision, not a new permission: if a narrower audience is intended, project and output only the labels that should be shown (an input that does not project `/metadata/labels` brings none).
- Do not put secrets or personal data into scene text; scenes are stored and shown to every permitted viewer.

# 5. Telemetry

```jsonnet
render(ctx)::
  local schema = view.telemetry.schema();                         // bind once
  local logs = view.telemetry.rangeFrom(schema, 'otel_logs',      // the last 15 minutes, bounds computed in SQL
    "toUnixTimestamp64Nano(now64(9, 'UTC') - INTERVAL 15 MINUTE)",
    "toUnixTimestamp64Nano(now64(9, 'UTC') + INTERVAL 1 MINUTE)");
  local rows = view.telemetry.records(view.telemetry.query(
    "SELECT LogAttributes['egregon.namespace.name'] AS namespace, count() AS events " +
    'FROM %s GROUP BY namespace ORDER BY events DESC LIMIT 200' % logs));
  ...
```

- `view.telemetry.schema()` returns an object with `database` and `tables` (each `{name, columns: [{name, type}]}`, and, where the service offers it, a `range` descriptor); `view.telemetry.query(sql)` returns `{columns: [{name, type}], rows: [[...]]}` in column order; `view.telemetry.records(result)` turns rows into objects. Both natives are the *only* I/O a program has. Telemetry is not available inside `inputs()`.
- **How the data is collected: `schema.collection`.** An empty result cannot tell "nothing happened" from "collection is off" (a category with `capture` off drops whole events; a `content` field that is off is removed before storage). The schema therefore carries `collection`: `collection.workspace` (ClusterView) holds `basis` (`default`, `spec`, `last_accepted` or `unavailable`), the policy resource (`uid`, `generation`, `accepted_generation`, `spec_valid`), the complete `policy` (`capture` per category, `content` per field, `retention_days` per signal) and `applied` (what the resource's status reports of the Collector configuration: `applied`, `generation`, `revision`, `since`; absent means unknown, and it is an observation, not a health guarantee). The policy is read from the controller's informers of the Telemetry resources, so it is the *currently observed* policy: it can lag by the informer delay, and it says nothing of what applied to an older record. Without a list, `collection.namespace_details` is `not_requested`; there is no list and no count of namespaces, and the Workspace policy is **not** said to apply to all of them. A ClusterView may call `view.telemetry.schema(collectionNamespaces=[...])` with 1 to 256 distinct, well-formed namespace names (the names your scene draws and needs a policy for): `collection.namespaces` then has one entry per name, in order: `found` (the LIVE namespace `uid` together with the OBSERVED policy: `basis`, the complete namespace `policy` over the Workspace policy, `applied`; the two are not a transactionally coherent pair: after a namespace is deleted and recreated under the same name the new `uid` can sit next to the policy of the deleted one until the informer catches up, so the policy resource's `uid` and `generation`, not the namespace `uid`, identify the observed policy), `not_found` (no live namespace of that name; nothing about an earlier namespace of the name is reported) or `unknown` (this entry could not be read, for example the deadline ran out; it is neither "off" nor "default"). A list of N names costs N sequential namespace reads (at most 256) under one metadata deadline on every call, and the names the deadline did not reach come back as `unknown` entries, not as an error of the whole schema. Conclude "collection is off in policy" (`capture` off) only from a `found` entry (or from the workspace answer) with a known policy, and never read it as a statement about the health of `applied`. More than 256, a duplicate or a malformed name fails the render (`invalid`), it is never shortened, and an empty list is refused too. A View cannot pass a list (its schema is fixed to its namespace and the call is an error). Call `schema` **once per render**; with more than 256 names, split them across calls knowing each call is an independent observation (there is no global frozen policy snapshot), and prefer not to: pass only the names you actually draw.
- **Time-bounded reads use the range view.** Every table has an ordinary view of the same name and, when its schema entry carries `range`, a range view `<table>_range(start_ns = <Int64>, end_ns = <Int64>)` over the same columns: the half-open interval `[start, end)` of the table's `range.time_column`, both bounds required, Int64 Unix nanoseconds (`range.parameter_unit`). The database prunes what lies outside the interval before reading it. A `WHERE Timestamp >= ...` on the ordinary view does **not** bound the work (the view is sealed, the outer condition is applied after its own read), so a "recent window" through the ordinary view scans the whole retained history and can exceed the read limits as the history grows. `view.telemetry.rangeFrom(schema, tableName, startSql, endSql)` returns the quoted `FROM` relation `` `db`.`otel_logs_range`(`start_ns` = <startSql>, `end_ns` = <endSql>) `` for a `SELECT ... FROM <it> WHERE ...`: it finds the descriptor in the schema you bound, quotes the identifiers, puts your two SQL expressions in unchanged, and checks the unit and type it knows. It is a string formatter, not a query builder; the rest of the statement is yours. A schema without the range view of the table (an older telemetry service) is a **render error** (the previous good scene stays): there is no fallback to the ordinary view.
- **Compute the bounds in SQL from typed instants** (`toUnixTimestamp64Nano(now64(9, 'UTC') - INTERVAL 15 MINUTE)`, or `toUnixTimestamp64Nano(toDateTime64('2026-11-29 00:00:00', 9, 'UTC'))`), not from Jsonnet numbers: a nanosecond Unix time is about 1.8e18, beyond the integers a Jsonnet number holds exactly. `now64(...)` is fixed for the whole statement. Honest limits of the range: the arguments are coerced natively, so a value in the wrong unit (seconds, a negative number) selects an unintended time but never more than your own dataset; `end <= start` gives no rows; a misspelled extra argument is silently ignored and a missing one is an error (there are no defaults); **metric tables hold whole-second times** (`TimeUnix` is a `DateTime`), so sub-second bounds round to seconds; a `WHERE` on other columns (a metric name, a service) still narrows only after the interval has been read, so keep the interval short.
- **Settings are fixed.** The statement runs read-only with the service's limits as its settings: `SET` and a top-level `SETTINGS` that changes a value are refused as `rejected`, restating the same value is accepted, and a `SETTINGS` inside a subquery may be accepted but has no effect. Do not try to raise a limit; narrow the interval or the statement.
- The controller calls the telemetry service with its own identity, always for this Workspace; a View is fixed to its own namespace (you cannot override it), a ClusterView reads the whole Workspace. Qualify tables with the database from `schema()` (`rangeFrom` does).
- **Every call executes again.** Jsonnet evaluates a `local` once: bind each native result to a `local` and reuse it; calling `view.telemetry.query(sql)` in two expressions runs two queries.
- Types: `Int64/UInt64/Int128/UInt128/Decimal` arrive as *strings* (use `std.parseInt`); `DateTime64(p)` is a UTC string with exactly `p` digits; floats are numbers or the strings `NaN`/`Infinity`/`-Infinity`; `Map` is an array of `{key, value}`; Tuple/JSON/Dynamic columns are refused with `unsupported_type` — cast them in SQL (`toString(...)`).
- One ClickHouse statement per call (≤ 1 MiB, no `FORMAT`), no pagination (use `ORDER BY ... LIMIT`), results ≤ 1000 rows / 8 MiB, at most 1,000,000 rows / 256 MiB read, 10 s execution, 256 MiB memory, 4 concurrent queries per telemetry instance shared with everybody. Use bounded recent windows through `rangeFrom` and aggregate regionally: **a few serial aggregate queries per render (GROUP BY namespace/kind), never one query per node and never unbounded history.**
- How wide a window fits is data-dependent, not a constant: the read limits apply to the rows the range view holds for the window, so the same window can succeed on a quiet Workspace and fail with `resource_limit` on a busy one, or later on the same one. Accept the window as an ordinary parameter, don't clamp or truncate it silently, and keep a modest default (the default view: `recentWindowMinutes`, default 15, any value 1..1440 accepted; on one busy Tenant 60 minutes succeeded while 240 and 1440 hit the limit — that observation is not a general headroom).
- A failed call (`resource_limit`, timeout, not ready, forbidden, invalid SQL) fails the render. There are no automatic in-render retries: the previous good scene stays (labelled with its age and the error) and the next attempt is scheduled with a backoff of 30/60/120 s.
- Useful attributes: `LogAttributes['egregon.category']`, `egregon.namespace.name`, `egregon.resource.kind|name|uid`, `ServiceName`, `TraceId`, `Timestamp`, `SeverityNumber`; tables `otel_logs`, `otel_traces`, `otel_metrics_*`.

## SDK records of Agents: `egregon.agent.statistics` and `egregon.agent.runtime`

Besides the events of section 5 above, every Agent and ClusterAgent publishes two **snapshot records** that a program can read with the same `view.telemetry.query`. They are facts of the Agent, published by the Agent controller for the Agent object it observes now; their Source is that object's cluster, namespace, kind, name and **actual** UID (`LogAttributes['egregon.resource.uid']`), never an ID in a Prometheus label. Both are category `metrics` but stored in the **log** signal, so the **log retention** (`retention_days.logs` of the policy) governs them, and `capture.metrics` off removes both (see `schema.collection`).

- **`egregon.agent.statistics`** (Body key `statistics`, schema_version 1) is the compact state the Agent store keeps: how many model calls the *current transcript* made, their attempts and tokens, the measured context of the active history and the Savings the pricing owner accumulated. **The period is "since this Agent's last transcript clear"**: a clear (or the completion of a history copy) starts an empty period under a new `transcript_id`; restart, compaction, branching and hibernation do not reset it. Say so in labels. Counts are **created logical calls** (`calls.*`, a ModelCall of the Agent, ordinary and compaction summaries) and **provider attempts** (`attempts.*`, every attempt a terminal reported, failed and invalidated ones included; what a provider billed for them is not established here); never label one as the other. `tokens.*` sums are decimal strings (do not coerce them to numbers) with `missing` (measurements without that counter: a lower bound, not zero); they are the usage the terminals reported, and together with the Savings figures an API-equivalent estimate, never an invoice; cache and reasoning tokens are subsets of input and output and must not be added to them. `coverage.complete` is false with `reasons` while the totals are partial (the bootstrap of the old calls is not finished, calls without a period, usage-only or unreported calls, calls still open, non-final usage); show it, never present a partial sum as the whole. `context` is the size of the request of the newest completed call with measured usage on the path of the **active head** and the input window of its model (`known:false` with a `reason` is unknown, not zero); a region's context is the **sum of known inputs over the sum of their windows with "known of total Agents"**, never a mean of per-Agent utilisations. `savings` projects the existing estimate (state, owner period start `started_at`/`start_reason`, rounds/paired/excluded, and exact rational `paired_actual`/`paired_ordinary` of one `currency`): it is an approximate counterfactual against an ordinary cache, **not billing**, its period starts with the owner's own interval (a clear or a model-cache correction), not at "since clear" of the whole history. Per-region percentage is `100*(sum ordinary - sum actual)/sum ordinary` over the exact bases of the region's **own** distinct Agent UIDs, per currency, with no FX and not a mean of Agent percentages; overlapping regions count the same Agent independently; an ordinary basis of exactly 0 has no percentage; Agents without an estimate are *unknown*, not 0.
- **`egregon.agent.runtime`** (Body key `runtime`) is a read-only snapshot of the Agent's metric series (`dimensions`, and per series `name`, `help`, `type`, `origin`, `labels`, `value` or `count`/`sum`/`buckets`). `origin: process` values were counted by the publishing process since `publisher_epoch` began (a restart starts them again; `registry_generation` changes when the registry reset them); they are not durable totals. A document over 256 KiB is replaced by `complete:false`, `reason:snapshot_too_large` with `series_count` and `original_bytes`, never cut. It is big: do not read it for a default scene.

**Publication rules a program must account for.** Only Agents with a live registration publish, on every replica: a record is sent when its content changed and at least every 5 minutes, so a window shorter than ~10 minutes can miss an idle Agent. A hibernated, deleting or deleted Agent has no periodic record; its last record (marked `lifecycle`) ages out with the log retention, and **no fresh record means unknown, never 0**. Publication is best effort (no outbox, no exactly-once; a crash can lose the last record).

**How to read them without breaking the read budget.** The statement runs against the fixed limits of the service. The default view uses a fixed 15-minute freshness window (three heartbeats of 5 minutes) and does not use the view's parameter `recentWindowMinutes`. The window only decides which snapshots can be found, and inside it the latest whole record per UID wins; the **accounting period** is a different thing, the whole current period of each Agent (since its clear). **A snapshot's freshness is its as-of**, which the card shows next to the numbers: an Agent whose latest snapshot is older than the window is shown as having no fresh snapshot, never as current. A window much longer than the heartbeat multiplies what the range view reads without finding anything newer, so keep it modest. Read the window through `rangeFrom` and keep it short; the `lookback` finds repeated snapshots and is **not** the accounting period. Choose the **whole latest record per actual UID**: highest `egregon.agent.snapshot.state_revision` (an integer in `LogAttributes`, so `toInt64OrZero`), then `Timestamp`, with `argMax(<column>, tuple(revision, Timestamp))` before any availability filter, and never sum replicas (a clear's new empty record beats an old priced one). For `runtime`, take the latest per (UID, `egregon.agent.snapshot.publisher_epoch`). **Do not read the `Body` column for numbers.** Every number a default scene needs is also a flat string attribute `LogAttributes['egregon.agent.statistics.<field>']` (`calls_total`, `calls_agent`, `calls_summary`, `attempts_count`, `tokens_input`, `tokens_output`, `context_input_tokens`, `context_window_tokens`, `savings_paired_actual`, ... listed in `docs/egregon/telemetry-query.md`), because the window holds every other record's body too (the runtime snapshots, and model content when its capture is on) and an outer `WHERE` does not narrow what the sealed view reads. Aggregate regions **in SQL** (pass the region membership as one constant map `uid -> region indexes`, `ARRAY JOIN` it, and return one row per region), sum large integers as `UInt256`/`Int256` so they stay exact and arrive as strings, and scale a rational basis whose denominator divides `10^30` into an `Int256` (an unsupported denominator excludes that Agent, visibly). One observation from the live service: the default view's first draft, which read `SELECT * FROM <cte> ARRAY JOIN <array> AS <name>` inside a larger CTE chain, was refused as referring to an unknown column or table, while the same statement with an explicit column list ran; the cause was not isolated, so list the columns.

**Honest states.** Distinguish *off in policy* (`policy.capture.metrics == false` in a `found` namespace entry, or in the workspace answer, with a known policy; show "off in policy" and do not query it; an entry that is `unknown` or `not_found` is not this), *unknown* (policy `unknown`/`unavailable`, `applied` absent or false: an unconfirmed application stays unknown), *no fresh snapshot* (policy on, no record in the lookback) and *partial* (coverage reasons). None of them is 0. Label every total by what the coverage reasons of its records say: **reported-known** (no reason applies), **lower bound** ("не менее", when `bootstrap_incomplete`, `unassigned_calls`, `usage_only_calls`, `unreported_calls`, `open_calls` or `non_final_attempts` applies to any counter, or `missing_<counter>` to that counter) or **unknown** (a lower bound of 0); never an unqualified total and never a bare 0 next to a missing counter. **A failed query is not an empty result:** let the native call fail, so the render fails and the previous good scene stays with its `error` and `freshness` (section 7); never catch it and draw "0 calls". The default view (`egregon-templates/default-view/view.jsonnet`) is a working example of this pattern: one `schema` call (a ClusterView passes the names of the namespaces it draws that hold Agents), one `rangeFrom` query that returns one row per target (the Workspace, the namespaces, the groups, the memory regions and every Agent as a target of its own, at most 1000 rows; above that the Agents at the end say they are not computed), appended numeric card rows at the last zoom step (an Agent leaf shows only the numbers in its full detail list). **Its cost:** before these numbers existed the default view made no telemetry call; now every render with at least one Agent depends on the schema call and on the statement, and a failure of either (the read budget, a telemetry outage) fails the whole render, so the whole graph, its structure included, stays on its last good scene with the error and freshness of section 7 until a render succeeds.

# 6. The scene

`view.scene(roots, nodes, edges, {title, zoom, display})`. The contract is `services/egregon/openapi/view-scene.yaml` (components `Scene`, `Node`, ...); the controller validates it and rejects the render (keeping the last good one) with a message naming the violated path.

Nodes are keyed by **stable visual-instance IDs** you choose (`'ws'`, `'ns/' + name`, `'res/' + uid`). Stable IDs let the browser keep camera, selection and local expansion across refreshes. One visual ID has exactly one parent (`children` or being a root); the hierarchy is acyclic. **The same real resource may appear under different visual IDs** (for example once per region): give each appearance its own ID such as `'ns/a/res/' + uid` and `'ns/b/res/' + uid`; a regional aggregate is its own node with its own ID, never merged with the resource it summarises.

```jsonnet
view.node('res/' + uid, title, {
  kind: 'Agent', tone: 'success',                          // tones: neutral info success warning danger muted
  icon: view.icon('lucide:server', {size: 16}),            // optional: replaces the tone dot (Icons and graphic rows, below)
  resourceRef: entry.resourceRef,                          // exact group/version/resource/ns/name/UID from view.entries(ctx, name); omit for visual groups
  resourceLabels: view.resourceLabels(entry.object),       // optional, only with resourceRef: native labels for the browser's label criteria (section 6)
  children: [...],                                         // ordered child IDs (a region frame is just a node with children)
  card: view.card(
    [view.line('state', 'Idle', {label: 'State'}),         // line: one-line text
     view.prose('about', 'Longer paragraph', {}),          // prose: wrapped text
     view.packed('labels', ['a', 'b'], {label: 'Labels'})],// packed: chips
    [['state'], ['state', 'about', 'labels']]),            // details: row-ID lists from minimum to full
  panel: view.panelTable('Title', [['Name', 'x'], ['UID', uid]]),   // info panel
  facets: {kind: ['Agent'], namespace: ['development']},   // for display filters
})
```

- Give only `resourceRef` for real resources you read; never invent a resource for a visual group. The browser verifies identity and the viewer's rights before navigating to a real resource or its author.
- **Resource labels (display only).** `resourceLabels: view.resourceLabels(entry.object)` supplies the native `metadata.labels` of the resource the node addresses to the browser's *local* label criteria (a key and a value typed by the viewer; no new execution, SQL, render or right). It is allowed only on a node with `resourceRef` (a visual group is not a resource), and the input must project `/metadata/labels` (section 3): an acquired object without labels gives `{}` (known empty), while an omitted field means *not supplied* — such a node can never match a label criterion, and an empty `{}` matches none either. Keys and values are the full native strings (a value may be empty; nothing is truncated or hashed). Matching is all exact key=value pairs, case-sensitive («Совпадение всех условий ключ=значение»), checked on every resource separately: «Условие проверяется у каждого ресурса отдельно; метки пространства имён не распространяются на его содержимое» — a Namespace node carries only the labels of its own Namespace object (give each content node its own), regions and visual groups carry none and are kept only as context for matching descendants. Labels add to the encoded scene size (the document cap still applies), so supply them where they are meant to be used. The controller rejects the render with a named path error for `resourceLabels` without `resourceRef`, `null`, a non-object, non-string values or an empty key.
- `card.rows` carry already-evaluated content: text rows (`line`, `prose`, `packed`) and the graphic rows `bar`, `ring` and `pie` (Icons and graphic rows, below); `details` are ordered lists of row IDs from the *minimum* level (the title is always shown) to the *full* level. The browser picks a level per node from the current zoom step; the user can also locally expand one node to its full card with direct children shown compact. Long content scrolls inside the card; keep prose short.
- `edges`: `view.edge(id, sourceId, targetId, kind, {label, display: {style: 'solid|dashed|dotted', tone, directed: true}})`. Kind `ownership` is reserved for ownership relations; draw ownership only between objects both present in your inputs. When the browser hides intermediate nodes it contracts acquired ownership chains to the next visible descendants; other edge kinds are not rewritten. Nothing is fetched for ancestors you did not declare as inputs.
- **Nesting and lines are separate choices.** `roots` and each node's `children` author the *visual hierarchy*; `edges` author *semantic links* and nothing else. The platform never adds an edge you did not emit (the default view's ownership lines come from its own program). What the browser draws for the hierarchy depends on the layout:
  - `regions` draws nesting as frames around children and draws **only your `edges`**. `edges: []` with `regions` gives nested cards and frames with no lines at all.
  - `tree` places children in columns and **always draws a connector from each parent to each disclosed child**, also when `edges` is empty; scene v1 has no switch to turn these connectors off. `edges: []` removes only the semantic links.

  Cards are your content (`line`, `prose`, `packed` and the graphic `bar`, `ring`, `pie` rows with `title`, `kind`, `tone`, an optional `icon` and detail levels), not arbitrary HTML/SVG or coordinates; the info panel (A2UI) is separate. Two different limits apply. The *encoded scene size* is checked by the controller (see Size below). The number of cards *disclosed at the same time* is a browser cost: drawing on the order of a thousand cards at once can be slow, and by the owner's decision that presentation is the view author's responsibility, not something the platform optimises. Use region aggregation, the zoom ladder's disclosure levels and display filters so a viewer sees a meaningful, smaller picture. This is an accepted limitation, not a supported maximum: there is no hard card count, and it does not excuse errors in ordinary filtered views.

```jsonnet
// Agents inside one author-defined frame, no lines: regions layout, no edges.
// Works unchanged as a View (its namespace) or a ClusterView (the whole Workspace).
local view = import 'egregon.ai/view/v1.libsonnet';
{
  inputs(params):: { agents: view.input('egregon.ai', 'agents') },
  render(ctx)::
    local agents = view.entries(ctx, 'agents');
    view.scene(
      ['group/agents'],
      view.merge(
        // A pure visual group: no resourceRef, chosen by the author. It does not claim
        // that the Agents share a native namespace or any other real owner.
        [view.node('group/agents', 'Agents', { children: ['res/' + a.object.metadata.uid for a in agents] })] +
        [view.node('res/' + a.object.metadata.uid, a.object.metadata.name, { kind: 'Agent', resourceRef: a.resourceRef }) for a in agents]
      ),
      [],                                                  // no semantic links
      { display: view.display([], 'regions') }
    ),
}
```
- **Zoom** is a semantic ladder (Ctrl/Cmd+wheel notches); physical camera zoom is separate. `view.zoom([view.step(depth, detailByDepth, {id, label, statusSeverity})], initialStep)`; `detailByDepth` has exactly `depth + 1` numbers (index into each level's `details` lists); a step never discloses less than the previous one; the parent keeps its details as compact children appear.
- **Display filters** (`view.display([view.filter(id, label, facet, [view.option(value, label)], defaults)], 'tree'|'regions')`) select nodes by the `facets` they carry; selections intersect locally and cost no new execution. Options and defaults are yours: derive the options from the data you actually drew, and leave `defaults` empty to exclude nothing at first.
- **Presentations: initial and available.** `view.display(filters, layout, availableLayouts)`: `layout` is the presentation a newly opened window starts with (`'tree'` when omitted); `availableLayouts` is the ordered list of presentations the viewer may switch among. Omitted (or left `null` in the helper), both are offered, tree then regions, which is what every scene without the field gets. When given it must list one or two distinct values of `'tree'` and `'regions'`, and the initial `layout` must be one of them — a regions-only scene therefore names `'regions'` as its layout explicitly. An empty list, `null` on the wire, a duplicate, an unknown value or an initial layout outside the list rejects the render with a named error (`display.availableLayouts…`, `display.layout: initial layout … is not in display.availableLayouts`) and the last good scene stays. With one entry the selector is hidden. Switching between offered presentations is local to the window: it changes no parameter, renders nothing and runs no SQL. When a new scene arrives, an open window keeps the presentation it is showing if that is still offered (a changed initial `layout` alone does not move it) and otherwise switches to the scene's initial layout; a removed choice is not remembered. A browser tab still running a graph UI version older than this capability keeps its old controls until it is reloaded.

```jsonnet
display: view.display(filters, 'regions', ['regions']),          // regions only: no selector
display: view.display(filters, 'regions', ['regions', 'tree']),  // both, regions first and initial
display: view.display(filters, 'tree'),                          // both (field omitted), tree initial
```
- **A node that lacks a filter's facet is hidden while that filter has a selection.** A region frame (namespace, group, Run) therefore has to carry the *union* of its own facet values and those of everything below it, recursively; otherwise selecting `Kind = Agent` hides the namespace that contains the Agents together with its leaves. Compute the union where you build the region:

```jsonnet
local kindsBelow(leaves) = std.set([l.kind for l in leaves]);             // leaves of this region, all levels
view.node('ns/' + ns, ns, {
  children: [l.id for l in leaves],
  facets: {kind: kindsBelow(leaves), namespace: [ns]},                     // own and descendants' values
})
```

  The browser then keeps the Workspace and the namespaces that hold an Agent and hides the unrelated leaves.
- **Info panels** are trees of the existing A2UI catalog (`catalogId: copilotkit/standard@1`, flat component list with a `root`): use `view.panelTable`, `view.panelMarkdown` or `view.panel([...components])`. Only local display and selection behaviour is supported: components with event actions (buttons, forms), `Map` and YouTube-style video embeds are refused. For anything interactive use the *current chat* beside the graph: the human talks to the current Agent there; the panel is not an operations console.
- **Feed severity**: `statusSeverity` (0..9, 0 diagnostic ... 9 critical) of the current zoom step is the minimum severity of the Agent status records the graph window's **Feed** shows for the Agents actually disclosed in the viewport; a step without it inherits the previous step's, and a ladder without any threshold offers no Feed. Zoomed-out steps should use high thresholds.
- **Feed styling** (optional scene field `feed`, helpers `view.feed(defaultStyle, rules)` and `view.feedRule(match, style)`, passed as `view.scene(..., {feed: ...})`). A style has four parts of one Feed message, `text` (the message body), `author`, `severity` and `time`, each a partial `{fontSize, color, fontFamily, fontWeight}`: `fontSize` CSS pixels greater than 0, `color` an opaque `'#RGB'` or `'#RRGGBB'`, `fontFamily` an ordered non-empty list of names (`serif`, `sans-serif`, `monospace`, `cursive`, `fantasy`, `system-ui` are the generic families; the browser uses installed fonts only and falls back along the list), `fontWeight` a number 1..1000 (400, 600, 700 are regular, semibold, bold). A style also takes one `icon` (a small picture drawn before the message body; see Feed icon below). Every part of a message starts from `defaultStyle` over the UI's own look; then **every** rule whose `match` holds is applied in the listed order, and a later rule overrides only the properties it names, within each part (a later `fontSize` keeps an earlier `color`). `match` is `{authors, severity: {min, max}}`, conditions AND-ed: `authors` is an exact set of Agents by `view.entries(...).resourceRef` (egregon.ai `agents` with namespace or `clusteragents` without; identity is the resource, namespace and UID, so a same-name successor is a different Agent); a missing `authors` means any author and `[]` means none (that rule never applies); severity bounds are inclusive, missing `min` is 0 and missing `max` 9; `match: {}` applies to every message. Groups are yours: compute any author set in Jsonnet from what your inputs declare (labels, membership, namespace, relationships) and list it in each rule that needs it; repeating a list repeats its bytes in the scene, which counts towards the size cap. An Agent drawn several times in the scene is one author with one style. Styling never selects records: the Feed still shows the Agents disclosed in the viewport at the step's threshold, with the viewer's own rights and read-only; a style cannot bring back a record the viewport or threshold excludes. The current scene styles every record it shows, history included, so a new program restyles old messages, and one status can look different in different Views. Readable colours and sizes are your responsibility (nothing enforces contrast; the UI theme is light). `feed: {}` and empty styles are valid no-ops. A value error names its path, for example `feed.rules[1].style.text.fontSize: must be a finite number of CSS pixels greater than 0, got 0`, a `null` anywhere is refused by path, and an unsupported property is refused by the strict decoder as `unknown field "x"` (without a path); in every case the render fails and the last good scene stays. A browser tab running an older graph UI ignores `feed` until it is reloaded.

```jsonnet
// Agents labelled team=ops are drawn in green monospace; severity 4+ grows, 7+ is bold and large, and the ops team's 7+ turns amber.
local view = import 'egregon.ai/view/v1.libsonnet';
{
  inputs(params):: { agents: view.input('egregon.ai', 'agents', { fields: ['/metadata/labels'] }) },
  render(ctx)::
    local agents = view.entries(ctx, 'agents');
    local ops = [a.resourceRef for a in agents if std.get(std.get(a.object.metadata, 'labels', {}), 'team', '') == 'ops'];
    view.scene(
      ['group/agents'],
      view.merge(
        [view.node('group/agents', 'Agents', { children: ['res/' + a.object.metadata.uid for a in agents] })] +
        [view.node('res/' + a.object.metadata.uid, a.object.metadata.name, { kind: 'Agent', resourceRef: a.resourceRef }) for a in agents]
      ),
      [],
      {
        zoom: view.zoom([view.step(1, [0, 0], { statusSeverity: 0 })]),
        feed: view.feed({ text: { fontSize: 18, fontFamily: ['sans-serif'], fontWeight: 400 } }, [
          view.feedRule({ authors: ops }, { text: { color: '#16803c', fontFamily: ['monospace'] } }),
          view.feedRule({ severity: { min: 4 } }, { text: { fontSize: 24, fontWeight: 600 } }),
          view.feedRule({ severity: { min: 7 } }, { text: { fontSize: 32, fontWeight: 700 } }),
          view.feedRule({ authors: ops, severity: { min: 7 } }, { text: { color: '#b7791f' } }),
        ]),
      }
    ),
}
```

Size: the encoded scene must fit the controller's document cap; an oversize scene is an explicit failure, never truncated. Aggregate repeated nodes at coarse zoom levels instead of emitting thousands of nodes. Every view is evaluated within a total 75 s render deadline.

## Icons and graphic rows

Everything here is optional, additive scene data (scene schema 1.3.0 in OpenAPI; the scene's wire `version` stays `v1`): a scene that does not use it is drawn exactly as before. The scene carries only values; it never carries a data source, a period or a way to fetch more. Derive the numbers in Jsonnet from your inputs or telemetry (the platform estimates nothing and fills no missing data).

### Node icon

`icon: view.icon(source, {size, color})` on a node replaces the small tone dot of its card with a picture.

- `source` is either `'lucide:<name>'`, a name of the browser's local icon catalogue (lowercase letters and digits joined by single hyphens, for example `lucide:server`, `lucide:circle-alert`, `lucide:triangle-alert`). The catalogue is the key set of lucide-react 1.65.0's dynamic icon import map: a name works if the map has it as a key, an alias only where the map lists it as its own key, and every local name used in this skill's examples is such a key, or an absolute `https://` URL of a standalone SVG file. No credentials or userinfo, no fragment, no `javascript:`/`file:`/`data:` URL and no raw markup.
- `size` is unscaled card pixels, finite and greater than 0; default 14. `color` is an opaque `'#RGB'` or `'#RRGGBB'`; the default is the colour the tone dot would have had (the node's status colour from `tone`), and an explicit `color` overrides it. `view.icon` emits only the `source` and the options you pass.
- An icon belongs to the *visual instance*, independent of `resourceRef` (a visual group may have one, a real resource need not). It appears in the card and in the header and card content of an expanded region frame, not in the bodies of its children. The icon takes a reserved leading column (the larger of the old dot column and `size` plus a small gap) and the first title line is at least as tall as the icon; with no icon the card has exactly the old geometry.
- **Author errors fail the render and keep the last good scene**, naming the path: a wrong type, a missing `source`, a `null` anywhere in `icon`, a malformed source, a non-positive or non-finite `size`, a bad `color`, an unknown field. For example `nodes["a"].icon.source: must be "lucide:<name>" or an absolute https URL of a standalone SVG: ...` (the URL itself is never echoed), `nodes["a"].icon.source: required`, `nodes["a"].icon.source: must be a string, got JSON null`.
- **A well-formed source that is not available is not an error of the scene.** An unknown local name, an unreachable URL, a CORS refusal or a file that is not a valid standalone SVG leaves the scene valid; the card keeps the tone dot in the reserved icon column and the graph window's status area says which sources are loading or failed (the local name as written, the URL without query and userinfo). It retries only sources that are still referenced, at most once a minute, and drops work when the last user of a source goes away. A URL that passes the scene's syntax check but that the browser cannot parse (for example a port above 65535) is the same kind of per-icon failure with the notice, never a scene error. A broken icon never blocks the scene, layout or any action on the card. Known limit: an SVG that loads but draws nothing when used as an image shows an empty icon column and **no notice**, because the file did load; check your file.
- `get_render` returns the *declared* `icon` exactly as your program emitted it. It does not tell whether any browser loaded it: asset loading is per tab and is not saved.

Remote icons, what to know before using a URL:

- The **viewer's browser** contacts the URL's host when the icon is needed, not the platform. The request is anonymous (no cookies or credentials, no referrer); the host must allow it with CORS; the final URL must be HTTPS; the body is capped at 256 KiB, a download takes at most 10 s, and at most 4 run at once. The content is not pinned: it can change or disappear, and success or failure is per browser tab. A local `lucide:` name needs no remote contact at all and is the preferred choice.
- The existing A2UI `Image` of an info panel already contacts remote hosts, so this grants no new privilege, but an icon makes the contact earlier (when its node is drawn, not when a panel is opened). The main UI has no Content-Security-Policy and none was added for this.
- The browser reads the file only as an image: the SVG root is checked, the foreign SVG is never inserted into the page, and scripts or external resources inside it do not run or load (embedded `data:` images do). Draw it as a **monochrome shape on a transparent background**: the chosen colour is applied through the file's alpha, so its own colours are not shown, and multicolour illustrations are not promised.
- A browser tab opened before the graph UI was updated may need a reload to load the icon catalogue afterwards (no automatic reload), and a tab running a UI older than this capability does not know icons or the graphic forms: it keeps its text fallback and draws no graphic for a form it does not know. Fresh UI is needed to see the graphics.

### Graphic rows: bar, ring, pie

Three row forms next to `line`, `prose` and `packed`: `view.bar(id, amount, max, opts)`, `view.ring(id, amount, max, opts)` and `view.pie(id, segments, opts)`. A graphic row is a row like any other: list its ID in `card(rows, details)` details, so the same disclosure ladder (minimum → full) shows or hides it; an expanded region header keeps its graphic rows together with the parent's details. You can always replace a graphic row by a text row with the **same ID** without touching `details`. `bar` and `ring` carry their number in `amount`; the old text rows carry `text` (`packed` rows carry `chips`), and no row has a `value` field (a pie segment has its own `value`). Graphic-only fields are refused on old forms and form-specific fields on other graphic forms (`rows[0]: form "line" does not take amount`).

- **`bar` and `ring`**: `amount` is a finite number of **any sign**, or `null` when unknown; `max` is a finite number **≥ 0**, or `null` when the scale is unknown. **Both are required, pass `null` explicitly**; a missing one is an error. A known `max > 0` with a known `amount` fills `clamp(amount / max, 0, 1)`: an amount above `max` draws full and a negative amount draws empty. **Neither is an error** and the published values stay as given (the caption shows them). A `null` amount, a `null` max or `max` 0 (including 0/0) draws a **neutral indeterminate track with a visible dash**, never a fake 0 or a full bar. `bar` takes `width` (default 120) and `height` (default 8), `ring` takes `size` (default 48) and `thickness` (default `size / 8`, must satisfy `0 < thickness < size / 2`); the ring fills clockwise from 12 o'clock around a real hole. Sizes are unscaled card pixels, finite and greater than 0.
- **`pie`**: `size` (default 96, > 0) and an ordered `segments` list of `{value, color, label?}` with a finite `value ≥ 0` and a required `color`; pass `[]` for an empty pie. Segments run clockwise from 12 o'clock in array order; a zero-valued segment has no angle; an empty or all-zero list draws an empty neutral disc (no invented equal parts); a negative or `null` value is an error. Segments with a `label` produce a legend below the pie with a swatch of the segment's colour. There is no cap on the number of segments other than the 8 MiB scene cap and the browser's drawing cost: every segment and every legend entry adds drawn marks to its card.
- **Caption (bar and ring), when `label` is absent**: `<amount> / <max>` with each number as ECMAScript `String(number)` (no locale, grouping or rounding: `0.30000000000000004` stays, `1e21` shows `1e+21`, `-0` shows `0`); a `null` shows `—`; an unknown value adds ` · нет данных` and `max` 0 with a known amount adds ` · масштаб не задан`. **An explicit `label`, including `''`, replaces the whole caption**; an empty label hides the raw value (the dash of an indeterminate graphic stays), so readability is yours. `label` on a pie is its optional caption.
- **Colour**: for `bar` and `ring` an explicit `color` wins, then the row's `tone`, then the node's `tone`; the track is the theme's muted colour unless you set `trackColor`. A pie uses its segments' colours. Colours are opaque `'#RGB'`/`'#RRGGBB'`, the same rule as the Feed's.
- **Errors** name the path and fail the render, keeping the last good scene: `nodes["a"].card.rows[0].amount: must be a number or null, got JSON string` (an `amount: 'bad'`), `...rows[0].max: must be a finite number >= 0 or null, got -1`, `...rows[0].thickness: must satisfy 0 < thickness < size/2 (size 48), got 30`, `...rows[0].width: must be a finite number of pixels greater than 0, got 0`, `...rows[0].segments[1].value: must be a finite number >= 0, got -1`, `...rows[0].amount: required for form "bar" (a number, or null when it is unknown)`. A `null` for any other new number, string or object (`size`, `width`, `color`, `label`, `segment.color`, ...) is refused: `...rows[0].size: must be a number, got JSON null`.
- **Nullable positions: exactly three** in these features: `Feed icon source` (clears the icon), `bar/ring amount` and `bar/ring max`. Every other new position refuses `null`, and an omitted property is not the same as `null`: an omitted `amount` or `max` is an error, an omitted Feed icon `source` simply leaves the cascade as it was.
- Graphics move with their card (tree and regions, zoom and manual expansion) and take part in its measured size. Every graphic row and legend entry adds drawn marks; thousands of cards with several graphics each cost browser time in the same author-owned way as the card count.

```jsonnet
// Agents per namespace as graphics: a bar against an execution-parameter capacity, a ring of the ops share and a pie by team.
local view = import 'egregon.ai/view/v1.libsonnet';
{
  inputs(params):: { agents: view.input('egregon.ai', 'agents', { fields: ['/metadata/labels'] }) },
  render(ctx)::
    local agents = view.entries(ctx, 'agents');
    local team(a) = std.get(std.get(a.object.metadata, 'labels', {}), 'team', 'other');
    local capacity = std.get(ctx.params, 'agentsPerNamespace', 10);       // the scale is yours; null or 0 draws "unknown"
    local byNs = view.groupBy(agents, function(a) a.object.metadata.namespace);
    local count(list, t) = std.length([a for a in list if team(a) == t]);
    local nsNode(ns) =
      local list = byNs[ns];
      view.node('ns/' + ns, ns, {
        tone: 'info',
        icon: view.icon('lucide:server', { size: 16 }),               // tone colour, 16 px
        card: view.card(
          [
            view.bar('count', std.length(list), capacity, { label: 'Agents', width: 160 }),
            view.ring('ops', count(list, 'ops'), std.length(list), { size: 40, thickness: 6, color: '#16803c' }),   // amount 0 of N is an empty ring; max 0 or null would draw the dash
            view.pie('teams', [
              { value: count(list, 'ops'), color: '#16803c', label: 'ops' },
              { value: count(list, 'dev'), color: '#2563eb', label: 'dev' },
              { value: count(list, 'other'), color: '#9ca3af' },       // no label: no legend entry
            ], { size: 80 }),
          ],
          [['count'], ['count', 'ops', 'teams']]),
      });
    view.scene(
      ['group/all'],
      view.merge(
        [view.node('group/all', 'Agents by namespace', { children: ['ns/' + ns for ns in std.objectFields(byNs)] })] +
        [nsNode(ns) for ns in std.objectFields(byNs)]
      ),
      [],
      { zoom: view.zoom([view.step(1, [0, 1])]), display: view.display([], 'regions') }
    ),
}
```

### Feed icon

A feed style may carry `icon: view.icon(source, {size, color})`, drawn before the message body in a leading column. It goes through the same ordered cascade as the other style properties: `defaultStyle` first, then **every** matching rule in order, and a later rule overrides only the icon properties it names (`source`, `size`, `color` separately; no second matcher and no node metadata lookup).

- After the merge, a missing `source` or `source: null` means **no icon**. `view.icon(null)` is the explicit clear of an icon an earlier rule set; `size` and `color` stay available to later rules. This is one of the three nullable positions; `size: null`, `color: null` or `icon: null` are refused.
- `size` defaults to 14 when a source resolves; `size` or `color` without a `source` adds no space. The default colour is the resolved colour of the message body (current text colour), not a severity or role palette. The severity badge stays as it was. If a requested source is not available the reserved column stays as a placeholder and the window's status area names it (as for node icons); the message itself is unaffected.
- History and live messages use the same resolver, and the scene's current style applies to every record shown. Sources, loading, limits and the remote-host rules are those of the node icon above.

```jsonnet
// Every message gets a 16 px info icon; severity 4+ turns it into an amber warning icon (size kept);
// 7+ changes only the source (amber kept); quiet agents get no icon at all.
local view = import 'egregon.ai/view/v1.libsonnet';
{
  inputs(params):: { agents: view.input('egregon.ai', 'agents', { fields: ['/metadata/labels'] }) },
  render(ctx)::
    local agents = view.entries(ctx, 'agents');
    local quiet = [a.resourceRef for a in agents if std.get(std.get(a.object.metadata, 'labels', {}), 'team', '') == 'quiet'];
    view.scene(
      ['group/agents'],
      view.merge(
        [view.node('group/agents', 'Agents', { children: ['res/' + a.object.metadata.uid for a in agents] })] +
        [view.node('res/' + a.object.metadata.uid, a.object.metadata.name, { kind: 'Agent', resourceRef: a.resourceRef }) for a in agents]
      ),
      [],
      {
        zoom: view.zoom([view.step(1, [0, 0], { statusSeverity: 0 })]),
        feed: view.feed({ icon: view.icon('lucide:info', { size: 16 }) }, [
          view.feedRule({ severity: { min: 4 } }, { icon: view.icon('lucide:triangle-alert', { color: '#b7791f' }) }),
          view.feedRule({ severity: { min: 7 } }, { icon: view.icon('lucide:octagon-x') }),
          view.feedRule({ authors: quiet }, { icon: view.icon(null) }),
        ]),
      }
    ),
}
```

The default view is not changed by this: it gets no automatic icon or graphic, and an existing program keeps rendering as before.

# 7. Running and observing a View

- Rendering is on demand: while at least one viewer session is open (the graph window keeps its session alive every 20 s; a dead tab expires after 180 s) the leader schedules a render every `refreshInterval` (≥ 15 s after the previous one finished); when nobody watches, regular work stops. A render already running may finish.
- One render at a time per view; input changes coalesce into one follow-up. A changed definition (a newly installed revision, other `spec.parameters`, program path or interval) schedules a render of the new definition; the result of an older definition never overwrites a newer one.
- Success replaces the saved scene atomically. **The last good scene belongs to the View's lifetime**: a failure, a newly installed program revision, new parameters or a source that is not ready never remove it. It stays readable, labelled with its version, age and error, until a successful render of the *current* definition replaces it (`scene_origin` below says which definition made it, and the graph window labels a previous-definition scene as such). A deleted and recreated View is a new lifetime and starts without one. A View that has never succeeded shows its first error and no graph.
- The `View`/`ClusterView` status is concise: `status.conditions[Ready]`, `status.mcp` (the child MCP) and `status.render` (see below); the saved scene, freshness, error and sequence are read through the child MCP of the view, or by the graph window. Both return saved JSON, not a screenshot.
- Camera, selection, filters and local expansion are per-viewer browser state and never saved in the shared render.

## Status of the object

- `status.conditions[type=Ready]`: `True` with reason `ViewReady`; otherwise `ConfigurationInvalid` (the spec is invalid: `programPath`, `parameters` or `refreshInterval`), `SourceUnavailable` (the stamped provenance cannot be verified now: missing, forged, or the installing Run, Template or its repository access is gone or replaced), `McpConflict` (a foreign object occupies the child MCP's name; it is never adopted) or `BackendUnavailable` (a dependency of the controller did not answer; it recovers by itself). The message names the cause.
- `status.render`: `state` `Pending` | `Rendered` | `Failed`, `since`, `lastSuccessTime` and, when failed, `error: {reason, message, time}` where `reason` is one of the error codes below. It records transitions of the saved outcome, not every attempt: while the view keeps failing with the same `reason`, `error.message` and `error.time` still describe the first failure of that series, which can be an earlier attempt and even an earlier program or parameters. The current error of the saved result is the one `get_render` returns (below).
- `status.mcp`: `{kind: Mcp|ClusterMcp, namespace, name, uid}`, the child MCP of this exact View lifetime. A View has an `Mcp` in its namespace, a ClusterView a `ClusterMcp`; the name is `view-` plus the View's UID without dashes (UID `7c1f0a52-3b64-4d0e-9a85-5e2f4c1d8b36` gives `view-7c1f0a523b644d0e9a855e2f4c1d8b36`). A deleted and recreated View has a new UID and a new MCP: read `status.mcp` again, never reuse an old name.

## The child MCP: get_render and force_render

Find the MCP (`kubectl get view team-overview -n team-a -o jsonpath='{.status.mcp}'`), then call its two tools with the platform CLI; the function selector is `mcp/<namespace>/<name>/<tool>` for a View and `clustermcp/<name>/<tool>` for a ClusterView:

```
egregon mcp/team-a/view-7c1f0a523b644d0e9a855e2f4c1d8b36/get_render                          # whole answer with the scene
egregon mcp/team-a/view-7c1f0a523b644d0e9a855e2f4c1d8b36/get_render --args '{"scene":false}' # the state only: cheap
egregon mcp/team-a/view-7c1f0a523b644d0e9a855e2f4c1d8b36/force_render                        # one render now
egregon clustermcp/view-42a9037862254e21aabadfafae1929f5/get_render --args '{"scene":false}' # a ClusterView
```

The CLI prints the MCP `CallToolResult`: `content[0].text` is a readable summary and `structuredContent` the data below. A domain refusal is a result with `isError: true` and exit code 5; exit code 3 (`denied` / `not_found`) means you lack the native right (section 8) or the MCP does not exist (yet), and nothing was done. `get_render` and `force_render` accept only the documented arguments (`scene` boolean; none), an unknown field is `invalid_argument`.

`get_render` reads what is saved and renders nothing. `structuredContent`:

- `view`: `{kind, workspace, namespace, name, uid}`.
- `sequence`: counts the saved outcomes (successes and failures) of this view; compare, never interpret. `scene_sequence`: the sequence of the success that made `scene`, or null when no render ever succeeded. `sequence > scene_sequence` means the latest attempt failed and `scene` is the **last good** one. With `scene:false` the scene is left out but `scene_sequence` is still returned, so comparing it with your last value tells whether a newer scene exists.
- `scene`: the last good scene (scene v1) of this View lifetime, or null.
- `scene_origin`: `{definition_fingerprint, source_revision}` of the definition that produced `scene`, null when there is no scene; `source_revision` is the installed Git commit the program ran from. `current_definition_fingerprint`: the definition the view is scheduled with now (installed revision, program path, parameters, scope and lifetimes), null when it cannot be established (invalid spec, source refused or unavailable). Compare the two only for equality: when they differ, `scene` is the **previous definition's last good scene** (age: `freshness.rendered_at`), not the output of the program that is installed now, until a render of the current definition succeeds.
- `freshness`: `phase` is `inactive` (no viewer session and no forced render: not refreshed regularly; also while scheduling is suspended because the source is not ready), `idle` (nothing outstanding, waiting for `next_regular_at`), `queued`, `rendering`, or `backoff` (after a failure, waiting until `error.retry_at`). `rendered_at` is when the shown scene was made; `attempted_at` when the latest attempt finished (it may have failed); `next_regular_at` is null while inactive or rendering; `refresh_interval_seconds` is the effective interval.
- `error`: the failure of the latest attempt of the *current* definition, null when that attempt succeeded or the current definition has not been attempted yet; never cleared by time and never removes `scene`; else `{code, message, occurred_at, consecutive_failures, retry_at}` (`retry_at` is null while inactive). Codes: `source_unavailable`, `provenance_refused`, `checkout_failed`, `program_invalid` (the installed program could not be used); `inputs_invalid` (your `inputs()` returned a selection that is refused: a full Secret, a field projection of Secrets, another namespace for a View), `input_unavailable` (a selected API is not served or is forbidden), `inputs_not_ready` (the caches did not synchronise in time); `render_failed` (your `render()` raised: assertion, runtime error, **a failed telemetry call, whose message carries the telemetry error such as `resource_limit`**); `render_deadline_exceeded` (75 s); `scene_invalid` (the message names the violated path), `scene_too_large`; `definition_changed`, `lifetime_changed`, `lifetime_unverified` (the View, its namespace, Tenant or installing Run changed or could not be verified while rendering; the result was discarded); `attempt_expired` (the worker never reported); `internal_error`. The failure backoff is 30/60/120 s.
- `source`: `{ready, reason, message}`; `ready: false` means the installed program or spec is not usable, `reason` is the Ready reason above (`NotReconciled` before the first reconciliation) and `message` its detail. While it is false **nothing is scheduled or rendered** (`freshness.phase` is `inactive`), `force_render` is refused and the saved scene stays exactly as it is; scheduling resumes by itself when the source is usable again.

`force_render` takes no arguments and answers `{accepted, coalesced, sequence}` when the request is recorded; it does not wait. `coalesced: true` means it joined a render that was already queued or running. A forced render shares the queue, the one-render-at-a-time rule and the 15 s minimum spacing after the previous render, so it may start a little later. Read the outcome with `get_render`: `freshness.phase` goes `queued`, then `rendering`, then back to `idle`/`inactive`/`backoff`, and `sequence` advances (`scene_sequence` too on success). A failed forced render keeps the last good scene and reports its error.

Refusals (`structuredContent: {code, message}`, `isError: true`):

- `view_not_found`: the View this MCP was made for was deleted or replaced. Read `status.mcp` of the current object.
- `view_not_scheduled` (`force_render`): the view takes no work: no installed program is recorded yet, or the installed program or spec cannot be vouched for (`source.ready` is false in `get_render`; `source.reason` and `source.message` say why). Wait until `status.conditions[Ready]` is True and call again.
- `unavailable`: a dependency did not answer; the call had no effect, repeat it.
- `invalid_argument`: the arguments are not valid for the tool.

# 8. Who can see and call a view

**Installing a view grants nobody anything.** Neither the `default-view` ClusterTemplate/Run nor any other template binds graph data to `system:authenticated` or to any group (the one broad grant around views is the read of this skill's ConfigMap). A Workspace administrator deliberately grants native rights, per View or ClusterView, on top of the ordinary Workspace access every user and Agent already needs. Until then the view is invisible to others, and the scene is **shared, not per-viewer**: everybody who may `get` the view sees the same names and metadata, so choose the scope and content for the least-privileged person who will hold the right.

## The graph window and the viewer API: `get` on that exact View

- The graph service enumerates the Workspace's views itself and then keeps, one by one, those for which the caller holds the native verb `get` on that exact `View` or `ClusterView` (`apiGroups: [egregon.ai]`, `resources: [views]` or `[clusterviews]`, by its name). The same `get` on the exact live View authorises opening the render, the watch, viewer sessions (create, renew, release) and the window's force-render. No other verb is needed.
- Native `list` and `watch` on views are separate, optional permissions (for `kubectl get views`). The graph window needs neither, and holding them adds nothing to the window's picker. `get` on a view grants nothing on the resources it draws: opening an Agent's chat or an author from the graph is checked separately against the viewer's own rights.

```yaml
# a View: only the people of workers may open it
apiVersion: rbac.authorization.k8s.io/v1
kind: Role
metadata: {name: team-overview-viewer, namespace: team-a}
rules:
- {apiGroups: [egregon.ai], resources: [views], resourceNames: [team-overview], verbs: [get]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: RoleBinding
metadata: {name: team-overview-viewer, namespace: team-a}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: Role, name: team-overview-viewer}
subjects:
- {apiGroup: rbac.authorization.k8s.io, kind: Group, name: 'egregon:agentsgroup:root:team/team-a/workers'}   # a person, an Agent principal or a group
---
# a ClusterView of the Workspace: Workspace scope, so ClusterRole + ClusterRoleBinding
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata: {name: default-view-viewer}
rules:
- {apiGroups: [egregon.ai], resources: [clusterviews], resourceNames: [default], verbs: [get]}
---
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRoleBinding
metadata: {name: default-view-viewer}
roleRef: {apiGroup: rbac.authorization.k8s.io, kind: ClusterRole, name: default-view-viewer}
subjects:
- {apiGroup: rbac.authorization.k8s.io, kind: Group, name: 'egregon:agentsgroup:root:team/team-a/workers'}
```

The `resourceNames` entry is the object's name, so the grant survives a recreation of the View. A grant without `resourceNames` covers every view of that namespace (or Workspace): give that only deliberately.

## Agents calling the child MCP: Core's native authorization on the MCP

The MCP tools are authorised by Core on the **MCP's own resource name**, not through the parent View. Read that name from the object (`kubectl get view team-overview -n team-a -o jsonpath='{.status.mcp.name}'`, `kubectl get clusterview default -o jsonpath='{.status.mcp.name}'`); never construct it, because it contains the View's UID and changes when the View is recreated. An Agent needs native `get` on that MCP and the tool verb `get_render` to read the saved render (which includes the names and metadata of the resources shown). `force_render` is a separate verb that causes a render reading inputs and querying telemetry with the controller's own identity: grant it only to a subject who should be able to do that. `get` on the parent View is not an extra gate for the tools, and the MCP grant does not open the graph window; grant both if both are meant.

```yaml
rules:   # in the Role of the View's namespace (mcps) or in a ClusterRole (clustermcps)
- {apiGroups: [egregon.ai], resources: [mcps], resourceNames: [view-7c1f0a523b644d0e9a855e2f4c1d8b36], verbs: [get, get_render]}
# add force_render to verbs only for subjects that may cause a render
- {apiGroups: [egregon.ai], resources: [clustermcps], resourceNames: [view-42a9037862254e21aabadfafae1929f5], verbs: [get, get_render]}   # a ClusterView's MCP (ClusterRole)
```

- Do not grant every MCP verb or omit `resourceNames` on `mcps`/`clustermcps` unless every MCP of that namespace or Workspace is meant. After a View is recreated, read `status.mcp.name` again and update the grant.
- A refusal (CLI exit code 3, `denied`) shows that this subject lacks the right for this call; it does not show that the view, the tool or a scene does not exist, and the absence of a permission to read is not evidence that nothing is there.
- A View program cannot grant anything and a View has no principal of its own. Whoever administers the namespace (for a ClusterView the Workspace) writes these native RBAC objects. Only the ViewController can create the child MCP or change it; nobody else can add a tool or redirect it.

# 9. Checklist for a new view

1. Declare the smallest set of inputs: `metadata` unless you need spec/status fields; project `fields` for big objects (add `/metadata/labels` when you supply `resourceLabels`); constrain with `labelSelector`/`names`/`namespaces`.
2. Bind the schema and each telemetry result once; use 1–3 serial regional aggregate queries over a bounded window read through `view.telemetry.rangeFrom`.
3. Choose stable visual IDs; put each real resource once per appearance; set `resourceRef` only for real resources.
4. Give every card a minimum and a full details list; give the zoom ladder monotone steps with severity thresholds.
5. Icons and graphics: prefer a local `lucide:` name over a remote URL (the viewer's browser contacts that host), give every graphic row an explicit `amount`/`max` (`null` when unknown), mind that an empty `label` hides the raw value, and keep the number of drawn marks per card modest.
6. Evaluate it locally (recipe below) for syntax, logic and the shape of your scene, then deploy to a test namespace and read `get_render`: only the controller validates the scene contract, applies the Secret ceiling and the input errors, and runs the real telemetry.
7. Publish with the steps of section 1, wait for `Ready`, and check `error` is null and `scene_sequence` advanced.

## Local evaluation recipe (go-jsonnet v0.22.0, the version the controller embeds)

The author library is one file of the platform source repository, `services/egregon/view-runtime/eval/library/view-v1.libsonnet`; the controller embeds exactly that file, so take it from the revision your controller was built from. The `telemetry` natives exist only inside the controller; replace them with a stub in a thin wrapper that adds to the real library:

```
mkdir -p lib/egregon.ai/view
cp <platform checkout>/services/egregon/view-runtime/eval/library/view-v1.libsonnet lib/egregon.ai/view/real-v1.libsonnet
cat > lib/egregon.ai/view/v1.libsonnet <<'EOF'
(import 'real-v1.libsonnet') + {
  telemetry+:: {
    schema(collectionNamespaces=null):: {
      collection: { namespace_details: 'not_requested', workspace: { basis: 'default', policy: { capture: {}, content: {}, retention_days: {} } } },
      database: 'telemetry_test',
      tables: [{ name: 'otel_logs', columns: [], range: { name: 'otel_logs_range', time_column: 'Timestamp', start_parameter: 'start_ns', end_parameter: 'end_ns', parameter_type: 'Int64', parameter_unit: 'unix_nanoseconds' } }],
    },
    query(sql)::   // return the columns/rows (all numbers as strings, like the real service) your SQL would get
      { columns: [{ name: 'namespace', type: 'String' }, { name: 'events', type: 'UInt64' }], rows: [['team-a', '45']] },
  },
}
EOF
# which selections inputs() asks for (pure, no telemetry):
jsonnet -J lib --ext-str egregon.params='{"recentWindowMinutes":15}'   -e "(import 'egregon.ai/view/v1.libsonnet').runInputs(import 'view.jsonnet')"
# the scene render() builds from sample objects shaped like what those selections return:
jsonnet -J lib --ext-str egregon.params='{"recentWindowMinutes":15}'   --ext-str egregon.scope='{"kind":"ClusterView","workspace":"root:team","namespace":""}'   --ext-str egregon.inputs='{"namespaces":[{"apiVersion":"v1","kind":"Namespace","metadata":{"name":"team-a","uid":"1"}}]}'   --ext-str egregon.inputRefs='{"namespaces":[{"group":"","version":"v1","resource":"namespaces","name":"team-a","uid":"1"}]}'   -e "(import 'egregon.ai/view/v1.libsonnet').runRender(import 'view.jsonnet')"
```

Run the commands in the directory of `view.jsonnet`; its relative imports work as in the checkout. The sample `inputs` is your own JSON, so it proves your program handles objects of that shape, not that the Workspace has them; `egregon.inputRefs` must have the same input names and one reference per object in the same order (the runtime builds it from the real objects; pass `'{}'` only when the program uses neither `ctx.inputRefs` nor `view.entries`). The recipe was run exactly as written with go-jsonnet v0.22.0 on a small program (one input, one telemetry query, a scene), and with a stub answering its two queries it also evaluates the unmodified default view (`egregon-templates/default-view/view.jsonnet`) on sample objects of its five selections.
