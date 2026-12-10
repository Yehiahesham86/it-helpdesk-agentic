"""
Knowledge-base search Lambda - called by the AgentCore Gateway as tool
"search_knowledge_base".

Input  (the tool arguments):  {"query": "vpn times out", "max_results": 5}
Output:                       {"results": [{"text": "...", "source": "s3://...", "score": 0.71}, ...]}
   or                         {"error": "..."}

Errors are returned as {"error": ...} instead of raised, so the agent can tell
the user what went wrong and carry on (e.g. offer to raise a ticket).

Settings come from an environment variable set by Terraform:
  KNOWLEDGE_BASE_ID  the Bedrock Knowledge Base to search
"""

import os

import boto3
from botocore.exceptions import BotoCoreError, ClientError

bedrock = boto3.client("bedrock-agent-runtime")

MAX_RESULTS = 10


def lambda_handler(event, context):
    print(f"Tool input: {event}")

    # 1. Validate what the agent sent.
    query = (event.get("query") or "").strip()
    if not query:
        return {"error": "'query' is required"}
    try:
        max_results = int(event.get("max_results") or 5)
    except (TypeError, ValueError):
        return {"error": "'max_results' must be a number"}
    max_results = max(1, min(max_results, MAX_RESULTS))

    # 2. Search the knowledge base (semantic search over the KB documents).
    try:
        response = bedrock.retrieve(
            knowledgeBaseId=os.environ["KNOWLEDGE_BASE_ID"],
            retrievalQuery={"text": query},
            retrievalConfiguration={"vectorSearchConfiguration": {"numberOfResults": max_results}},
        )
    except ClientError as e:
        code = e.response["Error"]["Code"]
        print(f"Retrieve failed: {code}: {e}")
        return {"error": f"Knowledge base search failed ({code}). Answer from general knowledge or offer a ticket."}
    except BotoCoreError as e:
        print(f"Retrieve failed: {e}")
        return {"error": "Knowledge base is unreachable. Answer from general knowledge or offer a ticket."}

    # 3. Return only what the agent needs: the text, where it came from, and the score.
    results = [
        {
            "text": item.get("content", {}).get("text", ""),
            "source": item.get("location", {}).get("s3Location", {}).get("uri", ""),
            "score": item.get("score"),
        }
        for item in response.get("retrievalResults", [])
    ]

    print(f"Found {len(results)} results")
    return {"results": results}
