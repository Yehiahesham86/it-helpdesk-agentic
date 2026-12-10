"""
IT Service Desk Assistant — thin Streamlit client with the dark theme.

The app does NO processing: it signs the employee in with Amazon Cognito, then
sends each message to the Invoke Lambda and shows the reply. All agent logic
runs in AWS.

Sign-in flow (no AWS keys needed on the laptop):
  1. Email + password  -> Cognito user pool   -> ID token + access token
  2. ID token          -> Cognito identity pool -> temporary AWS credentials
  3. Those credentials can ONLY invoke the Invoke Lambda.
  4. Each message carries the access token; the Lambda asks Cognito who the
     user is and ties the chat session to that user.

Settings (region, pool IDs, Lambda name) are read from ui_config.json, which
`terraform apply` writes next to this file. Nothing is hardcoded here.

Run:
    pip install -r requirements.txt
    streamlit run streamlit_ui.py
"""

import json
import uuid
from datetime import datetime, timezone
from pathlib import Path

import boto3
import streamlit as st
from botocore import UNSIGNED
from botocore.config import Config
from botocore.exceptions import ClientError

CONFIG_FILE = Path(__file__).with_name("ui_config.json")

st.set_page_config(page_title="IT Service Desk — AgentCore", page_icon="🎫", layout="wide")


# ---------------------------------------------------------------------------
# Theme — dark navy + teal (matches the slide deck)
# ---------------------------------------------------------------------------
def inject_theme():
    st.markdown(
        """
        <style>
        :root {
            --bg:#0b1020; --panel:#16203f; --panel2:#1d2b52; --ink:#eaf0ff;
            --muted:#9fb0d6; --accent:#4f8cff; --accent2:#22d3ee; --good:#34d399;
            --line:rgba(255,255,255,0.10);
        }
        .stApp {
            background:
                radial-gradient(1200px 800px at 15% -10%, #1b2a55 0%, transparent 55%),
                radial-gradient(1000px 700px at 100% 0%, #0e2a3a 0%, transparent 50%),
                var(--bg);
            color: var(--ink);
        }
        #MainMenu, header[data-testid="stHeader"], footer { visibility: hidden; }
        .block-container { padding-top: 1.4rem; max-width: 1100px; }

        /* Sidebar */
        section[data-testid="stSidebar"] {
            background: linear-gradient(180deg, var(--panel), #0e1730);
            border-right: 1px solid var(--line);
        }
        section[data-testid="stSidebar"] * { color: var(--ink); }

        /* Hero header */
        .hero {
            background: linear-gradient(135deg, #16234a 0%, #0f2740 100%);
            border: 1px solid var(--line); border-radius: 18px;
            padding: 22px 26px; margin-bottom: 18px;
            box-shadow: 0 20px 60px rgba(0,0,0,0.45);
            display: flex; align-items: center; gap: 18px;
        }
        .hero .logo {
            width: 64px; height: 64px; border-radius: 16px; flex: none;
            background: linear-gradient(135deg, var(--accent), var(--accent2));
            display: grid; place-items: center; font-weight: 800; font-size: 1.3rem;
            color: #06122c;
        }
        .hero .kick { color: var(--accent2); font-size: .62rem; letter-spacing: .16em;
            text-transform: uppercase; font-weight: 600; margin-bottom: 4px; opacity: .9; }
        .hero h1 { color: var(--ink); font-size: 2.6rem; margin: 0; line-height: 1.05;
            letter-spacing: -0.02em; font-weight: 800; }
        .hero .sub { color: var(--muted); font-size: .95rem; margin-top: 6px; }
        .hero .badge { margin-left: auto; align-self: flex-start; color: var(--good);
            border: 1px solid rgba(52,211,153,.4); background: rgba(52,211,153,.1);
            padding: 5px 13px; border-radius: 999px; font-size: .78rem; font-weight: 600; }

        /* Chat bubbles (native chat_message, forced light text) */
        div[data-testid="stChatMessage"] { background: transparent !important; border: none; }
        div[data-testid="stChatMessageContent"] {
            background: linear-gradient(180deg, var(--panel), var(--panel2));
            border: 1px solid var(--line); border-radius: 14px; padding: 12px 16px;
        }
        div[data-testid="stChatMessage"], div[data-testid="stChatMessage"] *,
        div[data-testid="stChatMessageContent"], div[data-testid="stChatMessageContent"] * {
            color: var(--ink) !important;
        }

        /* Chat input — dark bg + light text */
        div[data-testid="stChatInput"],
        div[data-testid="stChatInput"] > div,
        div[data-testid="stChatInput"] div[data-baseweb="textarea"],
        div[data-testid="stChatInput"] div[data-baseweb="base-input"] {
            background: var(--panel2) !important; border-color: var(--line) !important;
            border-radius: 14px;
        }
        div[data-testid="stChatInput"] textarea {
            background: var(--panel2) !important;
            color: var(--ink) !important; -webkit-text-fill-color: var(--ink) !important;
        }
        div[data-testid="stChatInput"] textarea::placeholder {
            color: var(--muted) !important; -webkit-text-fill-color: var(--muted) !important; opacity: 1;
        }
        div[data-testid="stChatInput"] button svg { fill: var(--accent2) !important; }

        /* Starter chips */
        .chips { display: flex; gap: 10px; flex-wrap: wrap; margin: 2px 0 14px; }
        .chips span { padding: 7px 14px; border-radius: 999px; border: 1px solid var(--line);
            background: var(--panel); color: var(--muted); font-size: .85rem; }

        /* Help desk sidebar panel */
        .hd-head { display: flex; align-items: center; gap: 12px; margin: 2px 0 16px; }
        .hd-logo { width: 42px; height: 42px; border-radius: 12px; flex: none;
            background: linear-gradient(135deg, var(--accent), var(--accent2));
            display: grid; place-items: center; font-size: 1.25rem; }
        .hd-title { color: var(--ink); font-weight: 800; font-size: 1.15rem; line-height: 1.1; }
        .hd-sub { color: var(--muted); font-size: .8rem; }
        .hd-card { display: flex; gap: 12px; align-items: flex-start;
            background: linear-gradient(180deg, var(--panel), var(--panel2));
            border: 1px solid var(--line); border-radius: 12px;
            padding: 12px 14px; margin-bottom: 10px; text-decoration: none; }
        .hd-ic { font-size: 1.3rem; line-height: 1.4; flex: none; }
        .hd-k { color: var(--muted); font-size: .72rem; letter-spacing: .08em; text-transform: uppercase; }
        .hd-v { color: var(--ink); font-weight: 700; font-size: .98rem; }
        .hd-note { color: var(--muted); font-size: .76rem; margin-top: 2px; }
        .hd-sec { color: var(--accent2); font-size: .72rem; letter-spacing: .14em;
            text-transform: uppercase; font-weight: 700; margin: 6px 0 8px; }
        .hd-links { display: flex; flex-direction: column; gap: 6px; }
        .hd-links a { color: var(--ink); text-decoration: none; font-size: .9rem;
            padding: 8px 12px; border-radius: 10px; border: 1px solid var(--line); background: var(--panel); }
        .hd-links a:hover { border-color: rgba(34,211,238,.5); color: var(--accent2); }
        </style>
        """,
        unsafe_allow_html=True,
    )


inject_theme()


# ---------------------------------------------------------------------------
# Settings written by Terraform
# ---------------------------------------------------------------------------
if not CONFIG_FILE.exists():
    st.error(
        f"Missing {CONFIG_FILE.name}. Create it with `python fetch_ui_config.py` "
        "(reads the deployed settings from AWS), or run `terraform apply` in the infra folder."
    )
    st.stop()

CFG = json.loads(CONFIG_FILE.read_text())
REGION = CFG["region"]


# ---------------------------------------------------------------------------
# Sign-in with Cognito
# ---------------------------------------------------------------------------
# Cognito sign-in calls need no AWS credentials, so they are sent unsigned.
_unsigned = Config(signature_version=UNSIGNED)
cognito_idp = boto3.client("cognito-idp", region_name=REGION, config=_unsigned)
cognito_identity = boto3.client("cognito-identity", region_name=REGION, config=_unsigned)


def signed_in_session(tokens: dict) -> dict:
    """Cognito tokens -> what the app keeps: AWS credentials + the access token."""
    logins = {f"cognito-idp.{REGION}.amazonaws.com/{CFG['user_pool_id']}": tokens["IdToken"]}
    identity_id = cognito_identity.get_id(IdentityPoolId=CFG["identity_pool_id"], Logins=logins)["IdentityId"]
    creds = cognito_identity.get_credentials_for_identity(IdentityId=identity_id, Logins=logins)["Credentials"]
    # The access token proves to the Invoke Lambda who the user is.
    return {"aws_creds": creds, "access_token": tokens["AccessToken"]}


def sign_in(email: str, password: str):
    """Email + password -> Cognito answer.

    Returns ("ok", session) when signed in, or ("new_password", challenge)
    the first time, when Cognito asks the user to choose their own password.
    Raises ClientError for a wrong email/password.
    """
    auth = cognito_idp.initiate_auth(
        AuthFlow="USER_PASSWORD_AUTH",
        ClientId=CFG["user_pool_client_id"],
        AuthParameters={"USERNAME": email, "PASSWORD": password},
    )
    if "AuthenticationResult" in auth:
        return "ok", signed_in_session(auth["AuthenticationResult"])

    if auth.get("ChallengeName") == "NEW_PASSWORD_REQUIRED":
        return "new_password", {
            "session": auth["Session"],  # valid for about 3 minutes
            # Cognito's own user name (the pool signs in by email, but the
            # challenge must be answered with the internal user name).
            "username": auth["ChallengeParameters"].get("USER_ID_FOR_SRP", email),
        }

    raise RuntimeError(f"Sign-in needs a step this app does not support ({auth.get('ChallengeName')}). Ask IT for help.")


def set_new_password(challenge: dict, new_password: str):
    """Answer the first-sign-in challenge with the user's new password -> signed-in session."""
    auth = cognito_idp.respond_to_auth_challenge(
        ClientId=CFG["user_pool_client_id"],
        ChallengeName="NEW_PASSWORD_REQUIRED",
        Session=challenge["session"],
        ChallengeResponses={"USERNAME": challenge["username"], "NEW_PASSWORD": new_password},
    )
    return signed_in_session(auth["AuthenticationResult"])


def signed_in() -> bool:
    """True if we have AWS credentials that have not expired yet."""
    creds = st.session_state.get("aws_creds")
    return bool(creds) and creds["Expiration"] > datetime.now(timezone.utc)


def lambda_client():
    """Lambda client that uses the employee's temporary credentials."""
    creds = st.session_state.aws_creds
    return boto3.client(
        "lambda",
        region_name=REGION,
        aws_access_key_id=creds["AccessKeyId"],
        aws_secret_access_key=creds["SecretKey"],
        aws_session_token=creds["SessionToken"],
        # Agent replies can take a while; don't cut them off at the 60s default,
        # and don't retry: a retry would run the whole agent turn twice (slow and
        # costly). Duplicate tickets are blocked anyway by the Jira tool's idempotency key.
        config=Config(read_timeout=300, connect_timeout=10, retries={"max_attempts": 0}),
    )


def show_sign_in_page():
    st.markdown(
        """
        <div class="hero"><div class="logo">AC</div><div>
          <div class="kick">Amazon Cognito</div>
          <h1>🎫 Sign in</h1>
          <div class="sub">Use your company email and password.</div>
        </div></div>
        """,
        unsafe_allow_html=True,
    )
    with st.form("sign_in"):
        email = st.text_input("Email")
        password = st.text_input("Password", type="password")
        if st.form_submit_button("Sign in", width="stretch"):
            try:
                result, data = sign_in(email.strip(), password)
                st.session_state.user_email = email.strip()
                if result == "ok":
                    st.session_state.update(data)  # aws_creds + access_token
                else:
                    st.session_state.new_password_challenge = data  # show the "set password" page
                st.rerun()
            except ClientError as e:
                st.error(e.response["Error"].get("Message", "Sign-in failed."))
            except RuntimeError as e:
                st.error(str(e))


def show_new_password_page():
    """First sign-in: the employee replaces the temporary password from IT."""
    st.markdown(
        """
        <div class="hero"><div class="logo">AC</div><div>
          <div class="kick">Amazon Cognito · first sign-in</div>
          <h1>🔑 Set your password</h1>
          <div class="sub">Replace the temporary password you got from IT.</div>
        </div></div>
        """,
        unsafe_allow_html=True,
    )
    st.caption("At least 12 characters, with an uppercase letter, a lowercase letter and a number.")
    with st.form("new_password"):
        new_password = st.text_input("New password", type="password")
        repeat = st.text_input("Repeat new password", type="password")
        if st.form_submit_button("Set password and sign in", width="stretch"):
            if new_password != repeat:
                st.error("The two passwords are not the same.")
            else:
                try:
                    st.session_state.update(
                        set_new_password(st.session_state.new_password_challenge, new_password)
                    )
                    del st.session_state.new_password_challenge
                    st.rerun()
                except ClientError as e:
                    code = e.response["Error"].get("Code", "")
                    if code == "NotAuthorizedException":
                        # The challenge is only valid for a few minutes.
                        del st.session_state.new_password_challenge
                        st.error("This took too long - please sign in again with the temporary password.")
                    else:  # e.g. InvalidPasswordException: password too weak
                        st.error(e.response["Error"].get("Message", "Could not set the password."))
    if st.button("Back to sign in"):
        del st.session_state.new_password_challenge
        st.rerun()


if not signed_in():
    if "new_password_challenge" in st.session_state:
        show_new_password_page()
    else:
        show_sign_in_page()
    st.stop()


# ---------------------------------------------------------------------------
# Lambda call (all processing happens there)
# ---------------------------------------------------------------------------
def _get_conversation_id() -> str:
    """One id per chat, so the agent remembers earlier turns. Reset by
    'Start new chat'. The Lambda adds the user's identity in front of it, so
    it only ever opens this user's own conversations."""
    if "conversation_id" not in st.session_state:
        st.session_state.conversation_id = uuid.uuid4().hex
    return st.session_state.conversation_id


def ask_agent(message: str) -> str:
    if not signed_in():
        return "⚠️ Your sign-in expired. Click **Sign out** and sign in again."
    try:
        resp = lambda_client().invoke(
            FunctionName=CFG["invoke_function_name"],
            Payload=json.dumps({
                "message": message,
                "conversation_id": _get_conversation_id(),  # same id across the whole chat
                "access_token": st.session_state.access_token,  # who is asking
            }).encode(),
        )
    except ClientError as e:
        return f"⚠️ AWS error: {e.response['Error'].get('Message', str(e))}"

    data = json.loads(resp["Payload"].read() or b"{}")
    if resp.get("FunctionError"):
        return f"⚠️ The Lambda failed: {data.get('errorMessage', data)}"
    if not isinstance(data, dict):
        return str(data)
    if data.get("code") == "unauthorized":
        return f"⚠️ {data['error']} Click **Sign out** and sign in again."
    if "error" in data:
        return f"⚠️ {data['error']}"
    return data.get("reply", "")


# ---------------------------------------------------------------------------
# Sidebar — IT Help Desk panel
# The phone numbers, email and links below are DEMO placeholders - replace
# them with your real service-desk contacts.
# ---------------------------------------------------------------------------
with st.sidebar:
    st.markdown(
        """
        <div class="hd-head">
          <div class="hd-logo">🛟</div>
          <div><div class="hd-title">IT Help Desk</div><div class="hd-sub">We're here to help</div></div>
        </div>
        <a class="hd-card" href="tel:+18005551234">
          <div class="hd-ic">📞</div>
          <div><div class="hd-k">Call us</div><div class="hd-v">+1 (800) 555-1234</div>
          <div class="hd-note">Press 1 for urgent / outage</div></div>
        </a>
        <a class="hd-card" href="mailto:servicedesk@company.com">
          <div class="hd-ic">✉️</div>
          <div><div class="hd-k">Email</div><div class="hd-v">servicedesk@company.com</div>
          <div class="hd-note">Reply within 1 business hour</div></div>
        </a>
        <div class="hd-card">
          <div class="hd-ic">🕐</div>
          <div><div class="hd-k">Support hours</div><div class="hd-v">Mon–Fri · 8:00–20:00</div>
          <div class="hd-note">24/7 for Sev-1 incidents</div></div>
        </div>
        <div class="hd-card">
          <div class="hd-ic">🚨</div>
          <div><div class="hd-k">Security hotline</div><div class="hd-v">+1 (800) 555-0000</div>
          <div class="hd-note">Phishing · lost device · breach</div></div>
        </div>
        <div class="hd-sec">Self-service</div>
        <div class="hd-links">
          <a href="#">🔑 Reset your password</a>
          <a href="#">📶 VPN setup guide</a>
          <a href="#">🖨 Printer troubleshooting</a>
          <a href="#">🎫 View my tickets</a>
        </div>
        """,
        unsafe_allow_html=True,
    )
    st.divider()
    st.caption(f"Signed in as {st.session_state.get('user_email', '')}")
    if st.button("🔄 Start new chat", width="stretch"):
        st.session_state.messages = []
        st.session_state.conversation_id = uuid.uuid4().hex  # fresh conversation
        st.rerun()
    if st.button("🚪 Sign out", width="stretch"):
        st.session_state.clear()
        st.rerun()


# ---------------------------------------------------------------------------
# Main chat area
# ---------------------------------------------------------------------------
st.markdown(
    f"""
    <div class="hero">
      <div class="logo">AC</div>
      <div>
        <div class="kick">Powered by Amazon Bedrock AgentCore · Harness · Gemini</div>
        <h1>🎫 IT Service Desk Assistant</h1>
        <div class="sub">Search knowledge · guide troubleshooting · raise tickets</div>
      </div>
      <div class="badge">{CFG.get("environment", "")}</div>
    </div>
    """,
    unsafe_allow_html=True,
)

if "messages" not in st.session_state:
    st.session_state.messages = []

for m in st.session_state.messages:
    with st.chat_message(m["role"]):
        st.markdown(m["content"])

if not st.session_state.messages:
    st.markdown(
        """
        <div class="chips">
          <span>🔌 “Why can't I connect to the corporate VPN? It times out.”</span>
          <span>🔑 “I'm locked out of my account.”</span>
          <span>🖨 “Raise a Jira ticket for a broken printer in room 101.”</span>
        </div>
        """,
        unsafe_allow_html=True,
    )

if prompt := st.chat_input("Describe your IT issue…"):
    st.session_state.messages.append({"role": "user", "content": prompt})
    with st.chat_message("user"):
        st.markdown(prompt)

    with st.chat_message("assistant"):
        with st.spinner("Working on it…"):
            reply = ask_agent(prompt)
        st.markdown(reply)

    st.session_state.messages.append({"role": "assistant", "content": reply})