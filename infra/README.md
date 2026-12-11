# IT Helpdesk AI Harness — Terraform

This folder deploys the whole architecture in `docs/IT_Helpdesk_AI_Harness_Architecture.pptx`:

```
Streamlit UI --(Cognito sign-in)--> Invoke Lambda --> AgentCore Harness
                                                        |- model: Google Gemini (direct API, key in AgentCore Identity)
                                                        |- system prompt   <- AI_Harness_Code/System_Prompt/System_Prompt.md
                                                        |- skill SKILL.md  <- s3://<artifacts>/skills/it-ticket/
                                                        '- Gateway (MCP, Cognito JWT)
                                                              |- search_knowledge_base -> KB Lambda -> Bedrock KB (S3 Vectors) <- s3://<artifacts>/kb/
                                                              '- create_jira_ticket    -> Jira Lambda -> Jira (token in Secrets Manager) + SNS email
```

No value is hardcoded. Account and region are looked up, every name is built from
`project_name` + `environment`, and every ARN is passed through environment variables.
Jira settings live in Secrets Manager.

## Files

| File | What it creates |
|---|---|
| `bootstrap/bootstrap_state.sh` | Creates the state bucket if missing (name from your account ID), turns on versioning + encryption, writes `backend.hcl`. Safe to run every time; CI runs it on every job |
| `github_oidc/` | One-time stack: GitHub OIDC provider + deploy role for GitHub Actions (no stored AWS keys) |
| `providers.tf` | Provider versions, S3 backend, default tags |
| `variables.tf` | All inputs (you set them in `terraform.tfvars`) |
| `locals.tf` | Account, region and resource-name prefix |
| `main.tf` | **Wires the modules together**: every module call and what flows between them |
| `outputs.tf` | Useful outputs, and writes `AI_Harness_Code/UI/ui_config.json` |

Modules (`modules/<name>/`, each with `main.tf`, `variables.tf`, `outputs.tf`):

| Module | What it creates |
|---|---|
| `storage` | Artifacts bucket + uploads `KBDocs/` → `kb/` and `skills/` → `skills/it-ticket/` |
| `knowledge_base` | S3 Vectors index + Bedrock Knowledge Base + S3 data source |
| `jira_secret` | Jira secret in Secrets Manager (write-only, not in state) |
| `notifications` | New-ticket SNS topic + optional email subscription |
| `ticket_dedup` | DynamoDB idempotency table: the same ticket is never created twice |
| `lambda_function` | One Python Lambda + its role + log group (used 3 times: Invoke, Jira tool, KB search) |
| `cognito` | User pool, UI sign-in, identity pool, M2M client for the Gateway |
| `gateway` | AgentCore Gateway + one target per tool Lambda |
| `harness` | AgentCore Harness (Gemini) + its role + Gemini API-key provider + OAuth provider (Cognito M2M) |

## Before you start

* Terraform **1.11 or newer** and the AWS CLI, signed in (`aws configure` or `aws sso login`).
* In the Bedrock console, **enable model access** for *Titan Text Embeddings V2* (used to index the KB). The chat model is Gemini, so no Bedrock chat model is needed.
* A Gemini API key from Google AI Studio.
* Fill in `terraform.tfvars`. See `SETUP.md` in the project root.

## Deploy

```powershell
# Easiest: let GitHub Actions do everything (see CI/CD below).
# From your laptop instead (Git Bash / WSL / Linux / macOS, AWS CLI logged in):

# 1. State bucket: created if missing, then writes infra/backend.hcl
bash infra/bootstrap/bootstrap_state.sh it-helpdesk dev us-east-1

# 2. Main stack
cd infra
terraform init -backend-config=backend.hcl
terraform plan
terraform apply

# 3. Index the knowledge-base documents (manual, first time + after changing KBDocs/).
#    Needs a Titan Text Embeddings V2 quota above 0 (see "Good to know").
terraform output -raw kb_sync_command      # copy and run the printed command

# 4. Create an employee login for the UI
terraform output create_user_commands      # replace EMPLOYEE_EMAIL / CHOOSE_A_PASSWORD and run both lines
```

If you set `alert_email`, click the confirmation link that AWS SNS sends you.

## Run the UI

```powershell
cd ../AI_Harness_Code/UI
python -m venv .venv
.\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
streamlit run streamlit_ui.py
```

Sign in with the employee email and password you created. The app reads `ui_config.json`,
which Terraform generated. The laptop needs no AWS keys.

## Everyday changes

| You want to… | Do this |
|---|---|
| Change the system prompt | Edit `System_Prompt.md` → `terraform apply` |
| Change the skill | Edit `skills/SKILL.md` → `terraform apply` (re-uploads to S3) |
| Add/replace KB documents | Put files in `KBDocs/` → `terraform apply` → run `kb_sync_command` |
| Change a tool's parameters | Edit its JSON schema (`inline_schema.json` / `tool_schema.json`) → `terraform apply` |
| Change Lambda code | Edit `lambda_function.py` → `terraform apply` |
| Change Jira settings or token | Edit `terraform.tfvars`, increase `jira_secret_version` by 1 → `terraform apply`. Running Lambda containers may use the old value for a few minutes |
| Change the Gemini key | Edit `gemini_api_key`, increase `gemini_api_key_version` by 1 → `terraform apply` |
| Change the Gemini model | Edit `gemini_model_id` → `terraform apply` |
| Second environment (prod) | Copy `backend.hcl` to `backend-prod.hcl` with `key = "it-helpdesk/prod/terraform.tfstate"`, set `environment = "prod"` in a `prod.tfvars`, then `terraform init -reconfigure -backend-config=backend-prod.hcl` and `terraform apply -var-file=prod.tfvars`. Note: `ui_config.json` always points at the environment applied last |

## Remove everything

```powershell
cd infra
terraform destroy
```

The state bucket (with all state and plan history) is not managed by Terraform, so it stays. Delete it by hand only
if you are finished with the project.

## Good to know

* **Tool names.** The Gateway exposes the tools as `<target>___<tool>`, e.g.
  `jira___create_jira_ticket` and `kb___search_knowledge_base`. The system prompt refers to them
  by their tool name and the model matches them.
* **KB indexing is manual.** The pipeline deploys the knowledge base and uploads `KBDocs/` to S3, but does not index it. Indexing calls Titan Text Embeddings V2, which needs an on-demand quota above 0 (Service Quotas → Amazon Bedrock; new accounts start at 0). Once you have it, run `kb_sync_command` or press *Sync* on the data source in the Bedrock console. Until then `search_knowledge_base` returns no results.
* **Region.** Pass the same region to `bootstrap_state.sh` as `aws_region` in `terraform.tfvars` (default `us-east-1`).
* **Secrets in state.** The Jira token and the Gemini key are write-only, so they are not in state. The Cognito M2M client
  secret is in state, because Cognito returns it as a normal attribute. The state bucket is
  private and encrypted, so keep access to it limited.
* **New users.** `create_user_commands` sets a permanent password on the command line (fine for dev). For real users, create them with a temporary password instead (Cognito console → Users → Create user, or `admin-create-user --temporary-password ...`). On first sign-in the app shows a *Set your password* page where they choose their own.
* **Costs.** Gemini usage is billed by Google on your API key. On AWS it is mostly pay-per-use (Lambda, Bedrock tokens, S3 Vectors, AgentCore). There are no
  always-on servers.

## CI/CD (GitHub Actions)

`.github/workflows/terraform.yml`. Automatic runs never change AWS:

| Trigger | Job | What it does |
|---|---|---|
| Push to `master` / PR | `check` | `terraform fmt -check`, `terraform validate`, unit tests (`tests/`, AWS mocked), JSON syntax |
| Push / PR to `master` | `plan` | `terraform plan` against the real state; summary on the run page |

**Changing AWS is manual:** Actions → *terraform* → **Run workflow** → choose `action`:

| Action | What it does |
|---|---|
| `plan` | Shows what would change |
| `apply` | Plans, then applies exactly that saved plan (waits for approval in `dev`) |
| `check` | Only the checks, no AWS |
| `destroy` | Deletes everything. Type `destroy` in the *confirm* box; waits for approval. The state bucket and its history are kept |

* **AWS login: GitHub OIDC.** The job gets a short-lived token from GitHub and swaps it for temporary credentials of the role created by `github_oidc/` (`AWS_ROLE_ARN` variable). No AWS key is stored in GitHub. The role trusts only this repository's jobs in the `dev` and `plan-only` environments. The role is named `github-deploy-it-helpdesk`, outside the project prefix, so it cannot edit itself. Every role it creates must carry the permissions boundary `boundary-it-helpdesk`, which caps that role to the few actions the app uses, even if a broader policy were attached. Lambda, SNS, DynamoDB, S3, S3 Vectors, Secrets Manager and log groups are limited to `it-helpdesk-*` names; Bedrock, AgentCore and Cognito use generated IDs, so those services are allowed account-wide.
* **Values:** `terraform.tfvars` is never committed, so CI passes the same values as `TF_VAR_*` from GitHub variables and secrets. The list is in `SETUP.md`.
* **State bucket:** created automatically on the first run (`it-helpdesk-tfstate-<account-id>`); no bucket name to configure.
* **History:** S3 versioning keeps every old version of `terraform.tfstate`. Every run also saves its plan in `it-helpdesk/dev/plans/<time>_run<id>_<action>/`: `tfplan` (the exact plan that was applied), `plan.txt` (readable), `info.txt` (commit, branch, who, link to the run) and `apply.txt` (apply output).
* **Restore an old state:** S3 console → state bucket → `terraform.tfstate` → *Show versions* → download the version you need.
* **Laptop and CI** use the same state and lock file.
