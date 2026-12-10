from unittest import mock

import pytest

from conftest import client_error, load_lambda


@pytest.fixture
def fn(monkeypatch):
    monkeypatch.setenv("KNOWLEDGE_BASE_ID", "KB123")
    module = load_lambda("KB_Search_Lambda")
    module.bedrock = mock.MagicMock()
    module.bedrock.retrieve.return_value = {
        "retrievalResults": [
            {"content": {"text": "Restart the VPN client."}, "location": {"s3Location": {"uri": "s3://b/kb/guide.pdf"}}, "score": 0.8},
            {"content": {}, "location": {}},  # non-text chunk must not crash
        ]
    }
    return module


def test_results_are_mapped(fn):
    result = fn.lambda_handler({"query": "vpn"}, None)
    assert result["results"][0] == {"text": "Restart the VPN client.", "source": "s3://b/kb/guide.pdf", "score": 0.8}
    assert result["results"][1]["text"] == ""


def test_query_is_required(fn):
    assert "error" in fn.lambda_handler({"query": "  "}, None)
    fn.bedrock.retrieve.assert_not_called()


@pytest.mark.parametrize("asked, used", [(50, 10), (0, 5), (-3, 1), ("3", 3)])
def test_max_results_is_limited(fn, asked, used):
    fn.lambda_handler({"query": "vpn", "max_results": asked}, None)
    config = fn.bedrock.retrieve.call_args.kwargs["retrievalConfiguration"]
    assert config["vectorSearchConfiguration"]["numberOfResults"] == used


def test_bad_max_results(fn):
    assert "error" in fn.lambda_handler({"query": "vpn", "max_results": "lots"}, None)


def test_bedrock_error_is_returned_not_raised(fn):
    fn.bedrock.retrieve.side_effect = client_error("ResourceNotFoundException", "Retrieve")
    assert "ResourceNotFoundException" in fn.lambda_handler({"query": "vpn"}, None)["error"]
