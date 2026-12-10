// Shared fixed-upstream SigV4 filter chain. Credentials come only from the adapter's environment.
local envoy = import 'envoy.libsonnet';
local callerAuthHeaders = ['authorization', 'x-amz-date', 'x-amz-security-token', 'x-amz-content-sha256'];
{
  filters(service, region, upstream_host, unsigned_payload=false):: [
    {
      name: 'envoy.filters.http.header_mutation',
      typed_config: envoy.typed('envoy.extensions.filters.http.header_mutation.v3.HeaderMutation', {
        mutations: { request_mutations: [{ remove: header } for header in callerAuthHeaders] },
      }),
    },
  ] + (if unsigned_payload then [] else [{
    name: 'envoy.filters.http.buffer',
    typed_config: envoy.typed('envoy.extensions.filters.http.buffer.v3.Buffer', { max_request_bytes: 16 * 1024 * 1024 }),
  }]) + [{
    name: 'envoy.filters.http.aws_request_signing',
    typed_config: envoy.typed('envoy.extensions.filters.http.aws_request_signing.v3.AwsRequestSigning', {
      service_name: service,
      region: region,
      signing_algorithm: 'AWS_SIGV4',
      host_rewrite: upstream_host,
      use_unsigned_payload: unsigned_payload,
      credential_provider: { custom_credential_provider_chain: true, environment_credential_provider: {} },
    }),
  }, {
    // With no credentials the signer passes through unsigned. Refuse that case instead of forwarding it to AWS.
    name: 'envoy.filters.http.rbac',
    typed_config: envoy.typed('envoy.extensions.filters.http.rbac.v3.RBAC', {
      rules: { action: 'ALLOW', policies: { signed: {
        permissions: [{ any: true }],
        principals: [{ header: { name: 'authorization', present_match: true } }],
      } } },
    }),
  }],
}
