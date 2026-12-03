// Only this file is rendered by the Template (memory_queue and task: see ../memory-worker/README.md). The deployment itself is
// ../memory-worker/worker.libsonnet; this file names what is specific to the worker.
local worker = import '../memory-worker/worker.libsonnet';

function(memory_queue, task, sandbox='memory-workers')
  worker({ short: 'extraction', input: 'extraction', role: importstr 'prompts/role.md' }, memory_queue, std.parseJson(task), sandbox=sandbox)
