import json
import urllib.error
from io import BytesIO
from unittest import mock

import pytest

from conftest import client_error, load_lambda

TICKET = {"summary": "Printer broken", "description": "Room 101 printer jams", "priority": "Low",
          "requester": "ana@example.com"}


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
    sent = json.loads(urlopen.call_args.args[0].data)
    assert "Reported by: ana@example.com" in sent["fields"]["description"]["content"][0]["content"][0]["text"]


def test_key_is_reserved_briefly_then_kept_for_the_full_window(fn):
    jira = jira_answers({"key": "SCRUM-7"})
    with mock.patch.object(fn.time, "time", return_value=1000), \
            mock.patch.object(fn.urllib.request, "urlopen", return_value=jira):
        fn.lambda_handler(dict(TICKET), None)
    reserved = fn.dynamodb.put_item.call_args.kwargs["Item"]["expires_at"]["N"]
    kept = fn.dynamodb.update_item.call_args.kwargs["ExpressionAttributeValues"][":e"]["N"]
    assert int(reserved) == 1000 + fn.RESERVATION_TTL  # a run that dies frees the key quickly
    assert int(kept) == 1000 + fn.IDEMPOTENCY_TTL       # an existing ticket blocks duplicates longer
    assert fn.RESERVATION_TTL < fn.IDEMPOTENCY_TTL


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


@pytest.mark.parametrize("missing", ["summary", "requester"])
def test_required_fields(fn, missing):
    assert "error" in fn.lambda_handler(dict(TICKET, **{missing: " "}), None)
    fn.dynamodb.put_item.assert_not_called()


def test_idempotency_key_ignores_case_and_spaces(fn):
    a = fn.idempotency_key("SCRUM", "ana@example.com", "Printer  broken", "Room 101")
    b = fn.idempotency_key("scrum", "Ana@Example.com ", "printer broken ", " room 101")
    assert a == b
    assert a != fn.idempotency_key("SCRUM", "ana@example.com", "Printer broken", "Room 102")


def test_same_complaint_from_two_employees_gets_two_keys(fn):
    text = ("Password/MFA: locked out", "not provided")
    assert fn.idempotency_key("SCRUM", "ana@example.com", *text) != fn.idempotency_key("SCRUM", "bo@example.com", *text)
