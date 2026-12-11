# IT Help Desk AI Agent on Amazon Bedrock AgentCore

An AI service-desk assistant that troubleshoots IT problems with employees and
opens Jira tickets for them. It is built on **Amazon Bedrock AgentCore**
(Harness + Gateway), uses **Google Gemini** as its model, and is deployed
end-to-end with **Terraform** and **GitHub Actions**.

* Employees sign in with **Amazon Cognito** and chat in a **Streamlit** app.
* The agent searches a **Bedrock Knowledge Base** and creates **Jira** tickets
  through tools on an **AgentCore Gateway** (MCP), protected by Cognito JWTs.
* Every chat is tied to the signed-in user; ticket creation is **idempotent**.
* No secrets in code or Terraform state, no AWS keys in CI (**GitHub OIDC**).

![Architecture](docs/architecture.png)

## Request flow

```mermaid
sequenceDiagram
    actor U as Employee
    participant UI as Streamlit UI
    participant C as Cognito
    participant L as Invoke Lambda
    participant H as AgentCore Harness
    participant G as Gemini (Google)
    participant GW as AgentCore Gateway
    participant KB as KB search Lambda + Bedrock KB
    participant J as Jira tool Lambda
    U->>UI: Ask an IT question
    UI->>C: Sign in (email + password)
    C-->>UI: Tokens + invoke-only AWS credentials
    UI->>L: message, access token, conversation id
    L->>C: Who owns this token?
    L->>H: invoke_harness (session = user id + conversation id)
    H->>G: Plan the reply (skill SKILL.md loaded from S3)
    H->>C: M2M token (client credentials)
    H->>GW: search_knowledge_base (JWT checked)
    GW->>KB: Retrieve troubleshooting steps
    H->>GW: create_jira_ticket
    GW->>J: Idempotency key (requester + ticket) in DynamoDB, then Jira REST API, SNS alert
    J-->>H: SCRUM-42
    H-->>L: Reply (streamed)
    L-->>UI: Reply + ticket key
```

The numbered version of this flow is on slide 3 of
[docs/IT_Helpdesk_AI_Harness_Architecture.pptx](docs/IT_Helpdesk_AI_Harness_Architecture.pptx).

## Design decisions

| Topic | Decision |
|---|---|
| Tools | All tools sit behind one AgentCore Gateway (MCP). The harness authenticates with a Cognito M2M token; the Gateway verifies it (`CUSTOM_JWT`). |
| Chat ownership | The Invoke Lambda asks Cognito who owns the caller's access token and builds the session ID as `<user sub>-<conversation id>`. A leaked conversation ID cannot open someone else's chat. |
| Duplicate tickets | The Jira tool writes an idempotency key (hash of requester + ticket) to DynamoDB with a conditional write before calling Jira. The key is reserved for 60 s, so a run that dies frees it quickly; once the ticket exists it is kept 15 min and a repeated call returns the first ticket. Two employees with the same complaint get separate tickets. Keys expire via TTL. |
| Secrets | Gemini key and Jira token are Terraform **write-only** arguments: stored in AgentCore Identity / Secrets Manager, never in state or code. |
| CI/CD | GitHub OIDC role (no stored keys). Every role it creates must carry a permissions boundary, and the role itself sits outside the project prefix, so the pipeline cannot grant itself admin. Push to `master` and PRs run checks, tests and `plan`; `apply`/`destroy` are manual with an approval gate. |
| State | S3 backend with native lock file, created automatically; versioning keeps every state, and each run's plan is archived next to it. |
| Infrastructure | Terraform modules per building block (`infra/modules/*`), wired in `infra/main.tf`. Nothing hardcoded: account, region and names come from data sources and variables. |

## Repository

```
AI_Harness_Code/        application code
  InvokeHarness_lambda/   UI -> harness (user-bound sessions)
  Jira_Tool_Lambda_code/  Gateway tool create_jira_ticket (+ tool schema)
  KB_Search_Lambda/       Gateway tool search_knowledge_base (+ tool schema)
  System_Prompt/          agent system prompt
  skills/                 SKILL.md (how to write a good ticket)
  KBDocs/                 knowledge-base documents
  UI/                     Streamlit app, run_ui.bat
infra/                  Terraform (modules, bootstrap, GitHub OIDC role)
tests/                  unit tests for the Lambdas (AWS and Jira mocked)
docs/                   architecture deck and image
.github/workflows/      CI/CD
```

## Getting started

1. Provide the values and create the CI role: **[SETUP.md](SETUP.md)**.
2. Deploy: GitHub → Actions → *terraform* → Run workflow → `apply`.
3. Create a user in Cognito and start the app with `AI_Harness_Code/UI/run_ui.bat`.

Infrastructure details: [infra/README.md](infra/README.md).

## Tests

```bash
pip install -r tests/requirements.txt
python -m pytest tests -q
```

They cover input validation, user-bound sessions, error handling and the
idempotency logic of all three Lambdas. CI runs them on every push to `master` and every pull request.

## Tech stack

Amazon Bedrock AgentCore (Harness, Gateway, Identity, Memory) · Bedrock Knowledge
Bases + S3 Vectors · Google Gemini · AWS Lambda (Python 3.13) · Amazon Cognito ·
DynamoDB · Secrets Manager · SNS · S3 · Terraform · GitHub Actions · Streamlit
