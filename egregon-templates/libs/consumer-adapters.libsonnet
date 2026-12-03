// Template declarations of the ready consumer sources, rendered by their owner
// (zefir01/egregon-bootstrap-templates consumer-templates.jsonnet) at the exact pinned commit. Derived config, do not
// edit; regenerate from a checkout of that repository at the new commit:
//   jsonnet -J . consumer-templates.jsonnet --tla-str revision=<commit> --tla-str namespace=development \
//     > <ai-platform>/egregon-templates/libs/consumer-templates.rendered.json
// Pinned commit: 9fefc0b0ace56966a6d4558382b7cc5857fa4aa2.
local rendered = import 'consumer-templates.rendered.json';

{
  // The owner's Template of one ready source, placed in `namespace` with its Argo sync wave.
  template(source, namespace, wave)::
    local matches = [t for t in rendered if t.metadata.name == source];
    matches[0] + { metadata+: { namespace: namespace, annotations+: { 'egregon.ai/sync-wave': std.toString(wave) } } },

  // A permanent ProtocolAdapter instance: a TemplateRun of the source, same name and namespace as the adapter it outputs.
  adapter(source, name, namespace, arguments, wave, annotations={}, creator=null):: {
    apiVersion: 'egregon.ai/v1alpha1',
    kind: 'TemplateRun',
    metadata: { name: name, namespace: namespace, annotations: { 'egregon.ai/sync-wave': std.toString(wave) } + annotations },
    spec: {
      template_kind: 'Template',
      template_namespace: namespace,
      template_name: source,
      [if creator != null then 'creator']: creator,
      parameters: { directory: { jsonnet: { tlas: [
        { name: a, value: ({ name: name, namespace: namespace } + arguments)[a], code: false }
        for a in std.objectFields({ name: name, namespace: namespace } + arguments)
      ] } } },
      syncPolicy: { automated: { enabled: true, prune: true, selfHeal: true } },
    },
  },
}
