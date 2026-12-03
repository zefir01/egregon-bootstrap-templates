local egregon = import '../libs/egregon.libsonnet';
// The deployment of one shipped memory worker (docs/egregon/tasks/queue-controller-and-agent-memory.md §8, §10.7): prompts,
// exact RBAC and the input Agent of a Run of a memory queue. The Agent references a Sandbox owned by namespace init.
// The Templates differ only in their role text, the
// `queue-input` label they are selected by and the lifetime of their Run; this file owns everything else.
//
// Instance-owned values are Template extVars (never Run parameters): workspace and app_name come from the render context,
// sandbox_image from the Template's own source (see template.libsonnet). The worker's model, route and effort are fixed here.
local workspace = std.extVar('workspace');
local appName = std.extVar('app_name');

// worker: { short: '<DNS label part of the names>', input: '<value of the queue-input label>', role: <prompt text> }
// memoryQueue: the `memory_queue` TLA, as the Memory-controller produced it.
// operation: { operation_id, kind } of the `task` TLA: every memory worker Run serves exactly one task.
function(worker, memoryQueue, operation, sandbox='memory-workers')
  assert std.startsWith(workspace, 'root:') : 'workspace must be the injected root:<tenant slug> path';
  local mq = std.parseJson(memoryQueue);
  local namespace = mq.namespace;
  local bank = mq.bank;
  local mcp = mq.mcp;
  // A TemplateRun owns only namespaced outputs of its own namespace, so the Queue, its Mcp, the bank and every output of this Run
  // are in one namespace. The Queue's own namespace is carried when the Memory-controller reports it.
  assert mq.queue.kind == 'Queue' : 'memory_queue.queue.kind must be Queue: this template is the namespaced worker, got ' + mq.queue.kind;
  assert mcp.kind == 'Mcp' : 'memory_queue.mcp.kind must be Mcp: this template is the namespaced worker, got ' + mcp.kind;
  assert bank.namespace == namespace : 'memory_queue.bank.namespace (' + bank.namespace + ') must equal memory_queue.namespace (' + namespace + ')';
  assert std.get(mcp, 'namespace') == namespace : 'memory_queue.mcp.namespace (' + std.toString(std.get(mcp, 'namespace')) + ') must equal memory_queue.namespace (' + namespace + ')';
  assert std.get(mq.queue, 'namespace', namespace) == namespace : 'memory_queue.queue.namespace (' + mq.queue.namespace + ') must equal memory_queue.namespace (' + namespace + ')';

  // The names of one Run: the engine's application name carries the Run's UID, so two Runs of one queue get disjoint names.
  local name = 'mw-' + worker.short + '-' + std.substr(std.sha256(appName), 0, 12);
  // See services/egregon/core/agentprincipal: the identity is known before CREATE, by names alone.
  local principal = egregon.principal(workspace, namespace, name);
  local lifetime = (importstr 'lifecycle-temporary.md') % operation;

  [
    egregon.promptConfig(name + '-prompts', namespace, name, { '00-role': worker.role, '10-protocol': importstr 'protocol.md', '15-task-input': importstr '../libs/prompts/task-input-file.md', '20-lifetime': lifetime }),
  ] +
  // Exact grants of this one principal. The kcp Workspace entry right is not here: the Agent joins the AgentsGroup memory-workers
  // through its label, and that group's binding carries it (infra/argo/egregon-customer-users/memory-worker-access.libsonnet).
  egregon.grant(name + '-submit', namespace, principal, egregon.memoryPermissions(bank, ['get', 'submit_result'])) +
  egregon.grant(name + '-finish', namespace, principal, [egregon.permission(['mcps'], [mcp.name], ['get', 'finish_replies'])]) +
  egregon.grant(name + '-control', namespace, principal, [egregon.permission(['agents'], [name], ['Complete', 'Wait'])]) + egregon.agent(
      name,
      namespace,
      model=std.get(worker, 'model', if worker.input == 'extraction' then 'claude-sonnet-5-5' else 'claude-opus-5-5'),
      // The Workspace owner provides the Route; this template only references it.
      route={ kind: 'Route', namespace: 'development', name: 'anthropic' },
      effort='low',
      autostart=false,
      complete_protection={ enabled: true },
      smart_compaction=if worker.input == 'extraction' then false else null,
      prompts_selectors={
        'memory-worker': egregon.promptSelector(namespace, name),
      },
      sandbox_name=sandbox,
      wave=0,
      annotations=(if worker.input == 'extraction' then { 'egregon.ai/show-in-ui': 'true' } else {}) + std.get(worker, 'annotations', {}),
      labels={ 'queue-input': worker.input, 'app.kubernetes.io/instance': name, 'memory.egregon.ai/worker': 'true' },
    )
