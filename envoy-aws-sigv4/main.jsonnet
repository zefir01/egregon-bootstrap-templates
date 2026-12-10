// One fixed AWS service endpoint. Its existing parameters and rendered behaviour are unchanged.
local egregon = import '../libs/egregon.libsonnet';
local envoy = import '../libs/envoy.libsonnet';
local signing = import '../libs/aws-signing.libsonnet';

function(name, namespace, credentials_secret, service, region, upstream_host, upstream_port='443', unsigned_payload='false', replicas='2')
  local port = std.parseInt(upstream_port);
  local filters = signing.filters(service, region, upstream_host, unsigned_payload == 'true');
  local config = envoy.config(upstream_host, port, filters, [], false);
  [egregon.protocolAdapter(name, namespace,
    envoy.adapterSpec(config, upstream_host, port, std.parseInt(replicas), [], [{ secretRef: { name: credentials_secret } }]))]
