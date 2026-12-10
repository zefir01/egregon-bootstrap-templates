# Multiple AWS APIs through one ProtocolAdapter

One stock Envoy deployment, one credential Secret and a fixed AWS upstream per published port. The native ProtocolAdapter publishes all service ports under the same `status.service.dns_name`. A consumer with `use` on this adapter can reach the entire configured set with the upstream IAM identity's permissions; ports are not separate authorization boundaries.

## Configuration

`main.jsonnet` takes `name`, `namespace`, `credentials_secret`, `services` (a JSON array encoded as a string) and optional `replicas` (default 2). Each endpoint has:

```json
{"name":"eks","port":8003,"service":"eks","region":"us-west-2","upstream_host":"eks.us-west-2.amazonaws.com","config_key":"eks","cli_service":"eks"}
```

`service` is the SigV4 signing name, not necessarily the CLI command or DNS prefix. `region` is its signing region. `config_key` and `cli_service` are client metadata; Envoy does not use them. For example ECR uses hostname `api.ecr.<region>.amazonaws.com` and signing name `ecr`; CloudWatch uses `monitoring`; IAM and Route53 use global hosts with signing region `us-east-1`.

`services.example.jsonnet` gives 24 EKS-oriented control-plane APIs for commercial AWS: STS, IAM, EC2 (including VPC/EBS), EKS, ECR, S3, ELBv2, Auto Scaling, CloudFormation, CloudWatch, Logs, Route53, ACM, KMS, Secrets Manager, SSM, RDS, ElastiCache, EFS, Service Quotas, SQS, SNS, CloudTrail and WAFv2. Endpoint/signing/config-key conventions were checked against the service models bundled with AWS CLI 2.27.3. The regional example uses `us-west-2`; IAM/Route53 are global.

Use distinct ports and names. The current ProtocolAdapter schema allows up to 32 published ports; port 8081 is reserved for the private readiness listener and is not published. The example uses 8000–8023.

The operator supplies an existing Secret in the same namespace with `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`; `AWS_SESSION_TOKEN` is needed only for temporary credentials. The template never reads host profiles, IMDS or an ambient credential chain. Secret changes roll the adapter Pods through the platform's input digest.

## Install

Render `consumer-templates.jsonnet` at an exact commit and select the `envoy-aws-sigv4-multi` declaration. Invoke that source through its MCP using current help and the native Run contract; do not create a Run through a raw API. Pass the complete JSON array as the string TLA `services`.

```sh
jsonnet envoy-aws-sigv4-multi/services.example.jsonnet --tla-str region=us-west-2 > services.json
# Use services.json as the services string TLA; it contains endpoints, not credentials.
```

The writer needs native rights for the source/output and `use` on the input Secret. Consumers need native `use protocoladapters` on the resulting adapter. Ready is not an AWS permission check: verify the intended caller identity and required operations.

## AWS CLI without credential bytes

After readiness, read the actual `status.service.dns_name` and verify published port numbers. Generate a separate client profile:

```sh
python3 envoy-aws-sigv4-multi/client-config.py --services services.json \
  --host "$ADAPTER_DNS" --profile egregon_prod_pa > aws-adapter.config
AWS_CONFIG_FILE="$PWD/aws-adapter.config" AWS_EC2_METADATA_DISABLED=true \
  aws --profile egregon_prod_pa --no-sign-request sts get-caller-identity
AWS_CONFIG_FILE="$PWD/aws-adapter.config" AWS_EC2_METADATA_DISABLED=true \
  aws --profile egregon_prod_pa --no-sign-request eks list-clusters
```

Always use `--no-sign-request`: Envoy supplies the credential and signature. The client config contains only public endpoint mappings; it must not contain keys. Do not overwrite a host's existing direct-AWS profile. Refresh the DNS after an adapter replacement instead of guessing it from the logical name.

## Boundaries

Each listener strips caller authentication headers, buffers the request up to 16 MiB, signs for its fixed service/region/host and refuses unsigned forwarding. AWS TLS/SNI and certificate validation remain enabled. Egress is restricted to the configured exact hosts on TCP 443. Separate listeners preserve original request paths without service-detection heuristics or path-prefix rewriting. There is no Envoy admin endpoint or arbitrary forward proxy.

This is a set of **AWS APIs**, not every protocol associated with those products. EKS Kubernetes API, ECR Docker registry, database connections and SMTP require their own connections. Streaming/chunk signatures, SigV4a and payloads above 16 MiB are not supported here. S3 clients must use path-style addressing; buckets outside the configured region and redirects to other hosts are not handled by this fixed upstream. Changing the client's `--region` alone does not retarget a listener. Add an explicit endpoint for another region when needed.

Deleting the owning Run removes this adapter, not the operator-owned credential Secret. Keep a serving production connection; do not treat it as a temporary acceptance fixture.
