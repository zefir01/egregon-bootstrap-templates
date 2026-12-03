// Probe views for the billing acceptance of the View work-unit meter: one small, one heavy and one failing render.
function(ns='jb-ui-1', heavy_loops='1500000', fail_loops='1500000')
  local view(name, mode, loops) = {
    apiVersion: 'egregon.ai/v1alpha1',
    kind: 'View',
    metadata: { name: name, namespace: ns },
    spec: { programPath: 'view.jsonnet', parameters: { mode: mode, loops: std.parseInt(loops) }, refreshInterval: '15s' },
  };
  [view('jb-small', 'small', '0'), view('jb-heavy', 'heavy', heavy_loops), view('jb-fail', 'fail', fail_loops)]
