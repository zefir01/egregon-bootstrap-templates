// One adapter and one credential Secret, with a fixed listener/upstream for each configured AWS API.
// Separate ports preserve the AWS request path and avoid guessing a service from request headers.
local egregon = import '../libs/egregon.libsonnet';
local envoy = import '../libs/envoy.libsonnet';
local signing = import '../libs/aws-signing.libsonnet';

function(name, namespace, credentials_secret, services, replicas='2')
  local endpoints = std.parseJson(services);
  local upstreams = [
    envoy.config(endpoint.upstream_host, 443,
      signing.filters(endpoint.service, endpoint.region, endpoint.upstream_host), [], false,
      options={ listener_name: endpoint.name, listener_port: endpoint.port, cluster_name: endpoint.name })
    for endpoint in endpoints
  ];
  local config = {
    static_resources: {
      listeners: [upstream.static_resources.listeners[0] for upstream in upstreams] +
                 [upstreams[0].static_resources.listeners[1]],  // One private readiness listener on 8081.
      clusters: [upstream.static_resources.clusters[0] for upstream in upstreams],
    },
  };
  [egregon.protocolAdapter(name, namespace,
    envoy.adapterSpec(config, endpoints[0].upstream_host, 443, std.parseInt(replicas), [],
      [{ secretRef: { name: credentials_secret } }]) {
      ports: [{ name: endpoint.name, port: endpoint.port, target_port: endpoint.port } for endpoint in endpoints],
      network_policy: { external: { mode: 'Restricted', rules: [
        { fqdn: endpoint.upstream_host, ports: [{ port: 443, protocol: 'TCP' }] }
        for endpoint in endpoints
      ] } },
    })]
