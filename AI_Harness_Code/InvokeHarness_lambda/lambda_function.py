"""
Invoke Lambda - called by the Streamlit UI. Sends the user's message to the
AgentCore harness and returns the agent's full reply.

Input:   {"message": "My VPN won't connect",
          "access_token": "<Cognito access token of the signed-in user>",
          "conversation_id": "<32 hex chars, optional>"}
Output:  {"reply": "...", "conversation_id": "..."}
   or    {"error": "...", "code": "bad_request|unauthorized|agent_error"}

Chats are tied to the signed-in user: the harness session ID is
"<user's Cognito sub>-<conversation_id>". The user is taken from the access
token (checked by Cognito), never from the request, so a leaked or guessed
conversation ID cannot open another person's chat.

The agent is also told who is asking: the message starts with a line
"[Signed-in employee: <email>]" taken from the same token. The Jira tool
puts it on the ticket and uses it in its duplicate check.

Settings come from an environment variable set by Terraform:
  HARNESS_ARN  the AgentCore harness to run
"""

import os
import re
import uuid

import boto3
from botocore.exceptions import BotoCoreError, ClientError

agentcore = boto3.client("bedrock-agentcore")
cognito = boto3.client("cognito-idp")

CONVERSATION_ID = re.compile(r"^[A-Za-z0-9]{8,40}$")


def error(code, message):
    print(f"Error ({code}): {message}")
    return {"error": message, "code": code}


def signed_in_user(access_token):
    """Ask Cognito who owns this access token.

    Returns (sub, email): sub is a fixed UUID; email falls back to the sub if
    the user has none.
    """
    user = cognito.get_user(AccessToken=access_token)
    attributes = {a["Name"]: a["Value"] for a in user["UserAttributes"]}
    return attributes["sub"], attributes.get("email") or attributes["sub"]


def lambda_handler(event, context):
    # 1. Validate the input.
    message = (event.get("message") or "").strip()
    if not message:
        return error("bad_request", "'message' is required")
    access_token = event.get("access_token") or ""
    if not access_token:
        return error("unauthorized", "Missing sign-in token. Please sign in again.")

    conversation_id = event.get("conversation_id") or uuid.uuid4().hex
    if not CONVERSATION_ID.match(conversation_id):
        return error("bad_request", "'conversation_id' must be 8-40 letters or digits")

    # 2. Who is asking? (Cognito validates the token: signature, expiry, revoked.)
    try:
        user_sub, user_email = signed_in_user(access_token)
    except ClientError as e:
        if e.response["Error"]["Code"] == "NotAuthorizedException":
            return error("unauthorized", "Your sign-in expired. Please sign in again.")
        return error("agent_error", f"Could not check the sign-in: {e.response['Error']['Code']}")

    # 3. The session belongs to this user only. (AgentCore needs >= 33 characters.)
    session_id = f"{user_sub}-{conversation_id}"
    print(f"Session {session_id}: {message}")

    # 4. Run the agent. The reply arrives as a stream of small text pieces.
    text = f"[Signed-in employee: {user_email}]\n{message}"
    try:
        response = agentcore.invoke_harness(
            harnessArn=os.environ["HARNESS_ARN"],
            runtimeSessionId=session_id,
            messages=[{"role": "user", "content": [{"text": text}]}],
        )
        reply = ""
        for chunk in response["stream"]:
            if "contentBlockDelta" in chunk:
                reply += chunk["contentBlockDelta"]["delta"].get("text", "")
            # Errors inside the stream arrive as events named "...Exception".
            for name, body in chunk.items():
                if name.endswith("Exception"):
                    return error("agent_error", f"The assistant failed ({name}): {body.get('message', '')}")
    except (ClientError, BotoCoreError) as e:
        return error("agent_error", f"The assistant is unavailable right now ({e}). Please try again.")

    if not reply.strip():
        return error("agent_error", "The assistant returned an empty reply. Please try again.")

    print(f"Reply: {reply}")
    return {"reply": reply, "conversation_id": conversation_id}
