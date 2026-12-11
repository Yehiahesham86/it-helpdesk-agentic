# Setup

Everything else (account ID, bucket names, ARNs, Cognito IDs, Lambda names) is
created or looked up by Terraform. These are the only values you provide.

## 1. Values

| Value | What it is | Where to get it |
|---|---|---|
| `gemini_api_key` | API key for the agent's model (Google Gemini) | [Google AI Studio → API keys](https://aistudio.google.com/apikey) |
| `gemini_model_id` | Gemini model, default `gemini-2.5-flash` | Model list in Google AI Studio |
| `jira_base_url` | Your Jira site, e.g. `https://your-site.atlassian.net` | Jira |
| `jira_email` | Account that creates the tickets | Jira |
| `jira_project_key` | Project for new tickets, e.g. `SCRUM` | Jira → project settings |
| `jira_api_token` | API token of that account | [Atlassian → API tokens](https://id.atlassian.com/manage-profile/security/api-tokens) |
| `alert_email` *(optional)* | Gets an email for every new ticket | — |

Secrets (`gemini_api_key`, `jira_api_token`) are sent to AWS as **write-only**
values: they are stored in AgentCore Identity / Secrets Manager and never in
Terraform state or in code. To change one, update it and increase
`gemini_api_key_version` or `jira_secret_version` by 1.

**Where they go**

* **GitHub Actions** (recommended): repository → *Settings → Secrets and variables → Actions*
  * Secrets: `GEMINI_API_KEY`, `JIRA_API_TOKEN`
  * Variables: `AWS_ROLE_ARN` (step 2), `JIRA_BASE_URL`, `JIRA_EMAIL`, `JIRA_PROJECT_KEY`
  * Optional variables: `AWS_REGION` (default `us-east-1`), `GEMINI_MODEL_ID`, `ALERT_EMAIL`,
    `JIRA_SECRET_VERSION`, `GEMINI_API_KEY_VERSION`
* **Laptop**: copy `infra/terraform.tfvars.example` to `infra/terraform.tfvars`
  (git-ignored) and fill it in.

## 2. CI/CD login to AWS (GitHub OIDC, no stored keys)

GitHub Actions logs in with a short-lived OIDC token, so no AWS key is stored
in GitHub. Create the role once, from a laptop with an admin AWS login:

```powershell
cd infra/github_oidc
$acct = aws sts get-caller-identity --query Account --output text
terraform init -backend-config="bucket=it-helpdesk-tfstate-$acct"
terraform apply -var github_repo="YOUR-USER/YOUR-REPO"
```

1. Put the output `role_arn` in the GitHub variable `AWS_ROLE_ARN`.
2. *Settings → Environments*: create `dev` with **Required reviewers** (approval for apply/destroy)
   and `plan-only` (no protection).

The role only trusts jobs of your repository running in those two environments.
The role is named `github-deploy-it-helpdesk`, outside the project prefix, so it cannot edit itself.
Every role it creates must carry the permissions boundary `boundary-it-helpdesk`, which caps that role to the few actions the app uses, even if a broader policy were attached.
Lambda, SNS, DynamoDB, S3, S3 Vectors, Secrets Manager and log groups are limited to `it-helpdesk-*` names; Bedrock, AgentCore and Cognito use generated IDs, so those services are allowed account-wide.

**Upgrading from the old role** (`it-helpdesk-github-deploy`): run the `terraform apply`
above again. It creates `github-deploy-it-helpdesk` and the boundary and deletes the old
role. Put the new `role_arn` in `AWS_ROLE_ARN`. The next pipeline `apply` adds the boundary
to the existing app roles.

The state bucket must exist before `terraform init` above: run
`bash infra/bootstrap/bootstrap_state.sh` once, or run the workflow once (it creates it).

## 3. Deploy

GitHub → *Actions → terraform → Run workflow* → action **apply** (waits for approval).

| Action | What it does |
|---|---|
| `plan` | Shows what would change (also runs on every push to `master` and every pull request) |
| `apply` | Plans, then applies exactly that plan |
| `check` | fmt, validate, unit tests (no AWS) |
| `destroy` | Deletes everything; type `destroy` in the confirm box |

## 4. After the first deploy

1. **Users.** Cognito console → user pool `it-helpdesk-dev-users` → *Create user*
   (email as user name, temporary password). On first sign-in the app asks the
   user to choose their own password.
2. **Knowledge base.** Indexing is manual. It needs a Titan Text Embeddings V2
   on-demand quota above 0 (*Service Quotas → Amazon Bedrock*; new accounts
   start at 0). Then run `terraform output -raw kb_sync_command`, or press
   *Sync* on the data source in the Bedrock console. Repeat after changing `KBDocs/`.
3. **Run the UI.** `AI_Harness_Code/UI/run_ui.bat` (see `AI_Harness_Code/UI/STEPS.md`).

## Security notes

* Never put tokens or keys in code or committed files; `.gitignore` excludes
  `terraform.tfvars`, `backend.hcl` and `*tokens*.txt`.
* If a token was ever committed to git, **revoke it** (Atlassian → API tokens)
  and create a new one; removing it from the code does not remove it from git history.
