import json
import urllib.error
from io import BytesIO
from unittest import mock

import pytest

from conftest import client_error, load_lambda

TICKET = {"summary": "Printer broken", "description": "Room 101 printer jams", "priority": "Low"}


@pytest.fixture
def fn(monkeypatch):
    monkeypatch.setenv("JIRA_SECRET_ARN", "arn:secret")
    monkeypatch.setenv("SNS_TOPIC_ARN", "arn:topic")
    monkeypatch.setenv("DEDUP_TABLE", "dedup")
    module = load_lambda("Jira_Tool_Lambda_code")
    module._jira = {"base_url": "https://example.atlassian.net", "email": "bot@example.com",
                    "api_token": "t", "project_key": "SCRUM"}
    module.dynamodb = mock.MagicMock()
    module.sns = mock.MagicMock()
    return module


def jira_answers(body):
    response = mock.MagicMock()
    response.__enter__.return_value.read.return_value = json.dumps(body).encode()
    return response


def test_creates_ticket_and_remembers_it(fn):
    with mock.patch.object(fn.urllib.request, "urlopen", return_value=jira_answers({"key": "SCRUM-7"})) as urlopen:
        result = fn.lambda_handler(dict(TICKET), None)
    assert result == {"issue_key": "SCRUM-7", "url": "https://example.atlassian.net/browse/SCRUM-7"}
    urlopen.assert_called_once()
    fn.dynamodb.put_item.assert_called_once()   # key claimed first
    fn.dynamodb.update_item.assert_called_once()  # result stored
    fn.sns.publish.assert_called_once()


def test_same_ticket_twice_is_not_created_again(fn):
    fn.dynamodb.put_item.side_effect = client_error("ConditionalCheckFailedException", "PutItem")
    fn.dynamodb.get_item.return_value = {"Item": {"issue_key": {"S": "SCRUM-7"}, "url": {"S": "https://x/browse/SCRUM-7"}}}
    with mock.patch.object(fn.urllib.request, "urlopen") as urlopen:
        result = fn.lambda_handler(dict(TICKET), None)
    assert result == {"issue_key": "SCRUM-7", "url": "https://x/browse/SCRUM-7", "duplicate": True}
    urlopen.assert_not_called()


def test_ticket_still_being_created(fn):
    fn.dynamodb.put_item.side_effect = client_error("ConditionalCheckFailedException", "PutItem")
    fn.dynamodb.get_item.return_value = {"Item": {}}
    with mock.patch.object(fn.urllib.request, "urlopen") as urlopen:
        assert "error" in fn.lambda_handler(dict(TICKET), None)
    urlopen.assert_not_called()


def test_jira_failure_frees_the_key_for_a_retry(fn):
    error = urllib.error.HTTPError("u", 400, "Bad Request", {}, BytesIO(b'{"errors":{}}'))
    with mock.patch.object(fn.urllib.request, "urlopen", side_effect=error):
        result = fn.lambda_handler(dict(TICKET), None)
    assert result["error"] == "Jira returned 400"
    fn.dynamodb.delete_item.assert_called_once()


def test_sns_failure_does_not_hide_the_ticket(fn):
    fn.sns.publish.side_effect = Exception("SNS down")
    with mock.patch.object(fn.urllib.request, "urlopen", return_value=jira_answers({"key": "SCRUM-8"})):
        assert fn.lambda_handler(dict(TICKET), None)["issue_key"] == "SCRUM-8"


def test_summary_is_required(fn):
    assert "error" in fn.lambda_handler({"summary": " "}, None)
    fn.dynamodb.put_item.assert_not_called()


def test_idempotency_key_ignores_case_and_spaces(fn):
    a = fn.idempotency_key("SCRUM", "Printer  broken", "Room 101")
    b = fn.idempotency_key("scrum", "printer broken ", " room 101")
    assert a == b
    assert a != fn.idempotency_key("SCRUM", "Printer broken", "Room 102")
