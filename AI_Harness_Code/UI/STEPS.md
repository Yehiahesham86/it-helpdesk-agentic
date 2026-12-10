# Run the IT Service Desk Streamlit App

## 0. Deploy first
Run `terraform apply` in the `infra` folder (see `infra/README.md`).
It creates `ui_config.json` next to this file. The app reads all its settings from there.

Create your login with the two commands from `terraform output create_user_commands`.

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
