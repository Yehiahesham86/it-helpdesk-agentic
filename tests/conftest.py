"""Shared helpers: load a Lambda's lambda_function.py with AWS mocked out.

The three Lambdas all live in files called lambda_function.py, so each is
loaded under its own module name. boto3.client is patched while loading, so
no AWS credentials or network are needed.
"""

import importlib.util
import os
from pathlib import Path
from unittest import mock

from botocore.exceptions import ClientError

CODE = Path(__file__).resolve().parents[1] / "AI_Harness_Code"

os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")


def load_lambda(folder):
    path = CODE / folder / "lambda_function.py"
    spec = importlib.util.spec_from_file_location(f"{folder.lower()}_handler", path)
    module = importlib.util.module_from_spec(spec)
    with mock.patch("boto3.client"):
        spec.loader.exec_module(module)
    return module


def client_error(code, operation="Operation"):
    return ClientError({"Error": {"Code": code, "Message": code}}, operation)
