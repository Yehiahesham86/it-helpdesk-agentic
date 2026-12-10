"""
Invoke Lambda - called by the Streamlit UI. Sends the user's message to the
AgentCore harness and returns the agent's full reply.

Input:   {"message": "My VPN won't connect", "session_id": "ticket-session-<32 hex>"}
Output:  {"reply": "...", "session_id": "..."}

The same session_id across a chat keeps the conversation together.

Settings come from an environment variable set by Terraform:
  HARNESS_ARN  the AgentCore harness to run
"""

import os
import uuid

import boto3

client = boto3.client("bedrock-agentcore")


def lambda_handler(event, context):
    # 1. Read the message and session id from the event.
    message = (event.get("message") or "").strip()
    if not message:
        return {"error": "'message' is required"}

    # AgentCore session IDs must be at least 33 characters; make one if missing.
    session_id = event.get("session_id") or f"ticket-session-{uuid.uuid4().hex}"
    print(f"Session {session_id}: {message}")

    # 2. Invoke the harness.
    response = client.invoke_harness(
        harnessArn=os.environ["HARNESS_ARN"],
        runtimeSessionId=session_id,
        messages=[{"role": "user", "content": [{"text": message}]}],
    )

    # 3. The reply arrives as a stream of small text pieces - join them.
    reply = ""
    for chunk in response["stream"]:
        if "contentBlockDelta" in chunk:
            reply += chunk["contentBlockDelta"]["delta"].get("text", "")

    print(f"Reply: {reply}")

    # 4. Return the reply and the session id used.
    return {"reply": reply, "session_id": session_id}
