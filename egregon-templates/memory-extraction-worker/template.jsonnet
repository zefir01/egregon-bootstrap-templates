// Register in the customer kcp Workspace (see ../memory-worker/README.md for the arguments).
local template = import '../memory-worker/template.libsonnet';

template('memory-extraction-worker', ['memory_queue', 'task'])
