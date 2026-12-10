"""
Creates ui_config.json (next to this file) from the deployed infrastructure.

Use it when the deploy ran in GitHub Actions, so terraform apply did not write
the file on this machine. It reads the "ui_config" output from the Terraform
state in S3. Needs an AWS login for the account you deployed to
(aws configure / aws sso login). Nothing is hardcoded: the state bucket name
comes from your account ID.

    python fetch_ui_config.py                       # it-helpdesk / dev / us-east-1
    python fetch_ui_config.py --env prod --region eu-west-1
"""

import argparse
import json
from pathlib import Path

import boto3

parser = argparse.ArgumentParser(description="Create ui_config.json from the Terraform state.")
parser.add_argument("--project", default="it-helpdesk")
parser.add_argument("--env", default="dev")
parser.add_argument("--region", default="us-east-1")
args = parser.parse_args()

# Same bucket and key that infra/bootstrap/bootstrap_state.sh created.
account_id = boto3.client("sts").get_caller_identity()["Account"]
bucket = f"{args.project}-tfstate-{account_id}"
key = f"{args.project}/{args.env}/terraform.tfstate"

s3 = boto3.client("s3", region_name=args.region)
state = json.loads(s3.get_object(Bucket=bucket, Key=key)["Body"].read())

outputs = state.get("outputs", {})
if "ui_config" not in outputs:
    raise SystemExit("No 'ui_config' output in the state yet - deploy the latest code first (workflow action: apply).")

config = outputs["ui_config"]["value"]
target = Path(__file__).with_name("ui_config.json")
target.write_text(json.dumps(config, indent=2))
print(f"Wrote {target}")
print(json.dumps(config, indent=2))
