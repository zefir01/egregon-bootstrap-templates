#!/usr/bin/env python3
"""Print a credential-free AWS CLI config for the adapter's actual Service DNS."""
import argparse
import json
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--services', type=Path, required=True)
parser.add_argument('--host', required=True, help='Current ProtocolAdapter status.service.dns_name')
parser.add_argument('--profile', default='aws-adapter')
parser.add_argument('--region', default='us-west-2')
args = parser.parse_args()
endpoints = json.loads(args.services.read_text())
print(f'[profile {args.profile}]\nregion = {args.region}\noutput = json\nservices = {args.profile}\ns3 =\n  addressing_style = path\n')
print(f'[services {args.profile}]')
for endpoint in endpoints:
    print(f"{endpoint['config_key']} =\n  endpoint_url = http://{args.host}:{endpoint['port']}")
