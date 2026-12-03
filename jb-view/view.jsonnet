local view = import 'egregon.ai/view/v1.libsonnet';

{
  inputs(params)::
    if params.mode == 'small' then
      { maps: view.input('', 'configmaps', { names: ['kube-root-ca.crt'] }) }
    else
      { maps: view.input('', 'configmaps', { representation: 'full' }) },

  render(ctx)::
    local burn = std.foldl(function(a, i) a + (i % 7), std.range(1, ctx.params.loops), 0);
    local objs = ctx.inputs.maps;
    local failure = if ctx.params.mode == 'fail' && burn > 0 then error 'jb deliberate failure after %d steps' % burn else 0;
    local items = view.merge([
      view.node('cm-' + o.metadata.uid, o.metadata.name, { kind: 'ConfigMap' })
      for o in objs
    ]);
    local root = view.node('probe', 'probe %d' % (burn + failure), { kind: 'Probe', children: std.sort(std.objectFields(items)) });
    view.scene(['probe'], items + root, []),
}
