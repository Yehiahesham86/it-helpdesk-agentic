"""
Jira tool Lambda - called by the AgentCore Gateway as tool "create_jira_ticket".

Input  (the tool arguments):  {"summary": "...", "description": "...", "priority": "High|Medium|Low"}
Output:                       {"issue_key": "SCRUM-12", "url": "https://.../browse/SCRUM-12"}

Nothing is hardcoded. Settings come from environment variables set by Terraform:
  JIRA_SECRET_ARN  Secrets Manager secret with JSON:
                   {"base_url", "email", "api_token", "project_key"}
  SNS_TOPIC_ARN    topic that gets a message for every new ticket
"""

import base64
import json
import os
import urllib.error
import urllib.request

import boto3

secrets = boto3.client("secretsmanager")
sns = boto3.client("sns")

# Cached secret: read once per Lambda container, not on every call.
# After changing the secret, running containers keep the old value for a few
# minutes until AWS recycles them (or redeploy the function to force it).
_jira = None


def get_jira_settings():
    """Read the Jira settings from Secrets Manager (cached)."""
    global _jira
    if _jira is None:
        value = secrets.get_secret_value(SecretId=os.environ["JIRA_SECRET_ARN"])["SecretString"]
        _jira = json.loads(value)
        _jira["base_url"] = _jira["base_url"].rstrip("/")
    return _jira


def lambda_handler(event, context):
    print(f"Tool input: {event}")

    # 1. Read what the agent sent.
    summary = (event.get("summary") or "").strip()
    if not summary:
        return {"error": "'summary' is required"}
    description = (event.get("description") or "").strip()

    # Priority is written at the top of the description. (Jira priority
    # fields differ per project, so text is the safe, simple option.)
    priority = (event.get("priority") or "").strip()
    if priority:
        description = f"Priority: {priority}. {description}".strip()

    jira = get_jira_settings()

    # 2. Build the Jira issue. Jira rejects an empty text node, so only add a
    #    paragraph when there is a description.
    content = [{"type": "paragraph", "content": [{"type": "text", "text": description}]}] if description else []
    issue = {
        "fields": {
            "project": {"key": jira["project_key"]},
            "summary": summary[:255],
            "issuetype": {"name": "Task"},
            "description": {"type": "doc", "version": 1, "content": content},
        }
    }

    # 3. Basic auth = base64("email:api_token").
    login = base64.b64encode(f"{jira['email']}:{jira['api_token']}".encode()).decode()
    request = urllib.request.Request(
        f"{jira['base_url']}/rest/api/3/issue",
        data=json.dumps(issue).encode(),
        headers={
            "Authorization": f"Basic {login}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
        method="POST",
    )

    # 4. Send it to Jira.
    try:
        with urllib.request.urlopen(request, timeout=10) as resp:
            result = json.loads(resp.read())
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")
        print(f"Jira error {e.code}: {detail}")
        return {"error": f"Jira returned {e.code}", "detail": detail}
    except urllib.error.URLError as e:
        print(f"Could not reach Jira: {e.reason}")
        return {"error": "Could not reach Jira", "detail": str(e.reason)}

    key = result["key"]
    url = f"{jira['base_url']}/browse/{key}"
    print(f"Created {key}")

    # 5. Notify the IT team. A failed notification must not hide the ticket.
    try:
        sns.publish(
            TopicArn=os.environ["SNS_TOPIC_ARN"],
            Subject="New IT ticket",
            Message=f"{key}: {summary}\n{url}",
        )
    except Exception as e:  # noqa: BLE001 - log and continue
        print(f"SNS publish failed: {e}")

    # 6. Return the new issue key and link to the agent.
    return {"issue_key": key, "url": url}
