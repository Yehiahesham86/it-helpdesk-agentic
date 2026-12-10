"""
Jira tool Lambda - called by the AgentCore Gateway as tool "create_jira_ticket".

Input  (the tool arguments):  {"summary": "...", "description": "...", "priority": "High|Medium|Low"}
Output:                       {"issue_key": "SCRUM-12", "url": "https://.../browse/SCRUM-12"}
                              (+ "duplicate": true if the same ticket was already created)

No duplicate tickets (idempotency):
  Each ticket gets a key = SHA-256 of project + summary + description. Before
  calling Jira, the key is written to DynamoDB with a condition "only if it is
  not there yet". So if the agent (or a retry) sends the same ticket twice
  within IDEMPOTENCY_TTL seconds, the second call returns the first ticket
  instead of creating a new one. Entries expire automatically (DynamoDB TTL).

Nothing is hardcoded. Settings come from environment variables set by Terraform:
  JIRA_SECRET_ARN  Secrets Manager secret with JSON:
                   {"base_url", "email", "api_token", "project_key"}
  SNS_TOPIC_ARN    topic that gets a message for every new ticket
  DEDUP_TABLE      DynamoDB table for the idempotency keys
"""

import base64
import hashlib
import json
import os
import time
import urllib.error
import urllib.request

import boto3
from botocore.exceptions import ClientError

secrets = boto3.client("secretsmanager")
sns = boto3.client("sns")
dynamodb = boto3.client("dynamodb")

IDEMPOTENCY_TTL = 15 * 60  # seconds: same ticket within 15 minutes = duplicate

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


def idempotency_key(project_key, summary, description):
    """Same ticket content -> same key (case and extra spaces ignored)."""
    text = "|".join(" ".join(part.lower().split()) for part in (project_key, summary, description))
    return hashlib.sha256(text.encode()).hexdigest()


def claim(key):
    """Reserve this ticket. Returns None if we may create it, or the earlier result."""
    now = int(time.time())
    try:
        dynamodb.put_item(
            TableName=os.environ["DEDUP_TABLE"],
            Item={"pk": {"S": key}, "expires_at": {"N": str(now + IDEMPOTENCY_TTL)}},
            # New key, or an old entry that has expired (TTL deletes lazily).
            ConditionExpression="attribute_not_exists(pk) OR expires_at < :now",
            ExpressionAttributeValues={":now": {"N": str(now)}},
        )
        return None
    except ClientError as e:
        if e.response["Error"]["Code"] != "ConditionalCheckFailedException":
            raise
    item = dynamodb.get_item(TableName=os.environ["DEDUP_TABLE"], Key={"pk": {"S": key}}, ConsistentRead=True).get("Item", {})
    if "issue_key" in item:
        return {"issue_key": item["issue_key"]["S"], "url": item["url"]["S"], "duplicate": True}
    return {"error": "This exact ticket is being created right now. Do not create it again."}


def remember(key, issue_key, url):
    dynamodb.update_item(
        TableName=os.environ["DEDUP_TABLE"],
        Key={"pk": {"S": key}},
        UpdateExpression="SET issue_key = :k, #u = :u",
        ExpressionAttributeNames={"#u": "url"},
        ExpressionAttributeValues={":k": {"S": issue_key}, ":u": {"S": url}},
    )


def release(key):
    """Jira failed: free the key so the agent may try again."""
    dynamodb.delete_item(TableName=os.environ["DEDUP_TABLE"], Key={"pk": {"S": key}})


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

    try:
        jira = get_jira_settings()
    except (ClientError, KeyError, ValueError) as e:
        print(f"Could not read the Jira settings: {e}")
        return {"error": "Ticket system is not configured correctly. Tell the user to contact IT directly."}

    # Stop here if the same ticket was already created (or is being created).
    key = idempotency_key(jira["project_key"], summary, description)
    try:
        earlier = claim(key)
    except ClientError as e:
        print(f"Idempotency check failed: {e}")
        return {"error": "Ticket system is busy. Try again in a moment."}
    if earlier:
        print(f"Duplicate ticket request: {earlier}")
        return earlier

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
        release(key)
        return {"error": f"Jira returned {e.code}", "detail": detail}
    except (urllib.error.URLError, TimeoutError) as e:
        reason = getattr(e, "reason", e)
        print(f"Could not reach Jira: {reason}")
        release(key)
        return {"error": "Could not reach Jira", "detail": str(reason)}

    issue_key = result["key"]
    url = f"{jira['base_url']}/browse/{issue_key}"
    print(f"Created {issue_key}")
    try:
        remember(key, issue_key, url)
    except ClientError as e:  # the ticket exists; only the duplicate check is weaker
        print(f"Could not store the idempotency result: {e}")

    # 5. Notify the IT team. A failed notification must not hide the ticket.
    try:
        sns.publish(
            TopicArn=os.environ["SNS_TOPIC_ARN"],
            Subject="New IT ticket",
            Message=f"{issue_key}: {summary}\n{url}",
        )
    except Exception as e:  # noqa: BLE001 - log and continue
        print(f"SNS publish failed: {e}")

    # 6. Return the new issue key and link to the agent.
    return {"issue_key": issue_key, "url": url}
