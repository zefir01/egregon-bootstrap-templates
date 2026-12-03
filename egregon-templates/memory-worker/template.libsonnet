local egregon = import '../libs/egregon.libsonnet';
// Registration of a shipped memory worker as a ClusterTemplate of the customer Workspace (a ClusterTemplate is a source that serves
// both Run kinds; the namespaced Queues of the memory workers use it for their TemplateRuns). Git credentials stay in a Secret named by repository_secret_ref. sandbox_image belongs to the instance owner: it is the
// Template's own extVar, which parameters_schema does not let a Run override. The worker's model, route and effort are fixed in worker.libsonnet.
//
// source: the directory of the worker under egregon-templates/ (its main.jsonnet is rendered).
// tlas: the TLA names the Memory-controller supplies, each exactly once: ['memory_queue', 'task'] (see README.md).
// optional_tlas: the names of tlas that may be absent (at most once); every other name of tlas is required.
// name: the ClusterTemplate's name, the one memoryQueue(template, ...) refers to. The namespaced form is registered as
// <source>-namespaced; the ClusterQueue form of the same source keeps its old name, pinned to its own revision, until its queues have drained.

function(source, tlas, optional_tlas=[])
  function(sandbox_image, revision='main', repository_secret_namespace='default', repository_secret_name='ai-platform-templates', name=source + '-namespaced')
    egregon.clusterTemplate(
      name,
      repository_secret_ref={ namespace: repository_secret_namespace, name: repository_secret_name },
      parameters_schema=egregon.parameters(
        { [arg]: { type: 'string', minLength: 2 } for arg in tlas } + {
          sandbox: { type: 'string', minLength: 1, default: 'memory-workers', description: 'Existing Sandbox in the worker namespace; owned by namespace init, not this Run.' },
        },
        order=tlas + ['sandbox'], optional=optional_tlas + ['sandbox']),
      revision=revision,
      path='egregon-templates/' + source,
      ext_vars=[
        { name: 'workspace', value: '$EGREGON_TEMPLATE_WORKSPACE', code: false },
        // The engine's name of the Run: unique per Run lifetime, it makes the names of the outputs disjoint.
        { name: 'app_name', value: '$EGREGON_TEMPLATE_APP_NAME', code: false },
        { name: 'sandbox_image', value: sandbox_image, code: false },
      ],
    )
