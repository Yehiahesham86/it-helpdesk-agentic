# Run the IT Service Desk Streamlit App

## 0. Deploy first, then get ui_config.json
Deploy with GitHub Actions (or `terraform apply` in `infra`). The app reads all its
settings (region, Cognito IDs, Lambda name) from `ui_config.json` next to this file.

- Deployed with `terraform apply` on this machine: the file is already there.
- Deployed with GitHub Actions: create it once with your AWS login
  (`aws configure` / `aws sso login`, the same account you deploy to):

      python fetch_ui_config.py

  It reads the settings from the Terraform state in S3. Run it again after a deploy
  that re-created Cognito or the Lambda.

Create your login with the two commands from `terraform output create_user_commands`.

## Quick start
Double-click `run_ui.bat` (or run it from a terminal in this folder). It does
steps 1-4 below for you: creates `.venv`, installs the requirements, creates
`ui_config.json` if it is missing, and starts the app.

## Manual steps (what run_ui.bat does)

## 1. Create a virtual environment
python -m venv .venv

## 2. Activate it
.\.venv\Scripts\Activate.ps1
The prompt should show `(.venv)`.

## 3. Install dependencies
pip install -r requirements.txt

## 4. Run the app
streamlit run streamlit_ui.py

It opens at http://localhost:8501. Sign in with your employee email and password.
No `aws configure` is needed on this machine.

## 5. Sample questions
- "Why can't I connect to the corporate VPN? It times out."
- "I'm locked out of my account."
- "Raise a Jira ticket for a broken printer in room 101."
