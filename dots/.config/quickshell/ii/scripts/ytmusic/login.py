#!/usr/bin/env -S uv run --script
# /// script
# requires-python = ">=3.11"
# dependencies = ["ytmusicapi==1.12.4", "google-auth-oauthlib==1.6.0"]
# ///
"""Independent browser login for the music app."""

import sys
import time
from pathlib import Path

from google_auth_oauthlib.flow import InstalledAppFlow
from oauthlib.oauth2 import AccessDeniedError

from account import Failure, keyring

SCOPE = "https://www.googleapis.com/auth/youtube"


def login():
    sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "google"))
    from google_config import get_credentials

    client_id, secret = get_credentials()
    if not client_id or not secret:
        raise Failure("Configure o cliente Google Desktop do shell no .env.")
    config = {
        "installed": {
            "client_id": client_id,
            "client_secret": secret,
            "auth_uri": "https://accounts.google.com/o/oauth2/v2/auth",
            "token_uri": "https://oauth2.googleapis.com/token",
        }
    }
    flow = InstalledAppFlow.from_client_config(
        config, scopes=[SCOPE], autogenerate_code_verifier=True
    )
    credentials = flow.run_local_server(
        host="127.0.0.1",
        port=0,
        timeout_seconds=300,
        prompt="consent",
        authorization_prompt_message="Aguardando autorização no navegador por até 5 minutos.",
        success_message="Resposta recebida. Pode fechar esta aba e voltar ao player.",
    )
    if not credentials.refresh_token or not credentials.token:
        raise Failure("O Google não retornou uma sessão renovável.")
    expires = int(flow.oauth2session.token["expires_in"])
    token = {
        "access_token": credentials.token,
        "refresh_token": credentials.refresh_token,
        "expires_in": expires,
        "expires_at": int(time.time()) + expires,
        "scope": SCOPE,
        "token_type": "Bearer",
    }
    keyring(
        "store",
        {
            "client_id": client_id,
            "client_secret": secret,
            "token": token,
            "mode": "desktop",
        },
    )
    print("Sessão do player salva no chaveiro.")


if __name__ == "__main__":
    try:
        login()
    except Failure as exc:
        sys.exit(str(exc))
    except (AccessDeniedError, KeyboardInterrupt):
        sys.exit("Autorização cancelada.")
    except Exception as exc:  # noqa: BLE001
        sys.exit(f"Falha na autorização ({type(exc).__name__}).")
