"""
Knowledge-base search Lambda - called by the AgentCore Gateway as tool
"search_knowledge_base".

Input  (the tool arguments):  {"query": "vpn times out", "max_results": 5}
Output:                       {"results": [{"text": "...", "source": "s3://...", "score": 0.71}, ...]}

Settings come from an environment variable set by Terraform:
  KNOWLEDGE_BASE_ID  the Bedrock Knowledge Base to search
"""

import os

import boto3

bedrock = boto3.client("bedrock-agent-runtime")


def lambda_handler(event, context):
    print(f"Tool input: {event}")

    # 1. Read what the agent sent.
    query = (event.get("query") or "").strip()
    if not query:
        return {"error": "'query' is required"}
    max_results = min(int(event.get("max_results") or 5), 10)

    # 2. Search the knowledge base (semantic search over the KB documents).
    response = bedrock.retrieve(
        knowledgeBaseId=os.environ["KNOWLEDGE_BASE_ID"],
        retrievalQuery={"text": query},
        retrievalConfiguration={"vectorSearchConfiguration": {"numberOfResults": max_results}},
    )

    # 3. Return only what the agent needs: the text, where it came from, and the score.
    results = []
    for item in response.get("retrievalResults", []):
        results.append({
            "text": item.get("content", {}).get("text", ""),
            "source": item.get("location", {}).get("s3Location", {}).get("uri", ""),
            "score": item.get("score"),
        })

    print(f"Found {len(results)} results")
    return {"results": results}
