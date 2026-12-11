from unittest import mock

import pytest

from conftest import client_error, load_lambda

SUB = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
CONVERSATION = "0123456789abcdef0123456789abcdef"


@pytest.fixture
def fn(monkeypatch):
    monkeypatch.setenv("HARNESS_ARN", "arn:aws:bedrock-agentcore:us-east-1:111111111111:harness/test")
    module = load_lambda("InvokeHarness_lambda")
    module.cognito = mock.MagicMock()
    module.cognito.get_user.return_value = {"UserAttributes": [{"Name": "sub", "Value": SUB},
                                                               {"Name": "email", "Value": "ana@example.com"}]}
    module.agentcore = mock.MagicMock()
    module.agentcore.invoke_harness.return_value = {
        "stream": [
            {"contentBlockDelta": {"delta": {"text": "Try "}}},
            {"contentBlockDelta": {"delta": {"text": "restarting."}}},
        ]
    }
    return module


def event(**overrides):
    base = {"message": "VPN down", "access_token": "token", "conversation_id": CONVERSATION}
    base.update(overrides)
    return base


def test_reply_is_joined_from_the_stream(fn):
    assert fn.lambda_handler(event(), None) == {"reply": "Try restarting.", "conversation_id": CONVERSATION}


def test_session_is_bound_to_the_signed_in_user(fn):
    fn.lambda_handler(event(), None)
    session = fn.agentcore.invoke_harness.call_args.kwargs["runtimeSessionId"]
    assert session == f"{SUB}-{CONVERSATION}"
    assert len(session) >= 33  # AgentCore minimum


def test_agent_is_told_who_is_asking(fn):
    fn.lambda_handler(event(), None)
    text = fn.agentcore.invoke_harness.call_args.kwargs["messages"][0]["content"][0]["text"]
    assert text == "[Signed-in employee: ana@example.com]\nVPN down"


def test_someone_elses_session_id_cannot_be_used(fn):
    # A full session id of another user is not a valid conversation id.
    result = fn.lambda_handler(event(conversation_id=f"other-user-{CONVERSATION}"), None)
    assert result["code"] == "bad_request"
    fn.agentcore.invoke_harness.assert_not_called()


@pytest.mark.parametrize("missing", ["message", "access_token"])
def test_required_fields(fn, missing):
    result = fn.lambda_handler(event(**{missing: ""}), None)
    assert "error" in result
    fn.agentcore.invoke_harness.assert_not_called()


def test_expired_token_is_rejected(fn):
    fn.cognito.get_user.side_effect = client_error("NotAuthorizedException", "GetUser")
    assert fn.lambda_handler(event(), None)["code"] == "unauthorized"
    fn.agentcore.invoke_harness.assert_not_called()


def test_new_conversation_id_is_created_when_missing(fn):
    result = fn.lambda_handler(event(conversation_id=None), None)
    assert len(result["conversation_id"]) == 32


def test_harness_error_is_returned_not_raised(fn):
    fn.agentcore.invoke_harness.side_effect = client_error("ThrottlingException", "InvokeHarness")
    assert fn.lambda_handler(event(), None)["code"] == "agent_error"


def test_error_event_inside_the_stream(fn):
    fn.agentcore.invoke_harness.return_value = {"stream": [{"modelStreamErrorException": {"message": "boom"}}]}
    result = fn.lambda_handler(event(), None)
    assert result["code"] == "agent_error"
    assert "boom" in result["error"]
