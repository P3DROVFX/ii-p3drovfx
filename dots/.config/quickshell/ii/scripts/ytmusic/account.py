"""Device OAuth. Only the verification URL and user code cross the QML boundary."""

import json
import locale
import subprocess
import threading
import time
from getpass import getpass

from requests import Session
from ytmusicapi import OAuthCredentials, YTMusic
from ytmusicapi.constants import SUPPORTED_LANGUAGES, SUPPORTED_LOCATIONS

import region


class Failure(Exception):
    """Only fixed, public error codes may be raised here."""


class BoundedSession(Session):
    def request(self, *args, **kwargs):
        if not kwargs.get("timeout"):
            kwargs["timeout"] = (5, 15)
        return super().request(*args, **kwargs)


def keyring(action, value=None):
    command = ["secret-tool", action]
    if action == "store":
        command.append("--label=II YouTube Music")
    command.extend(["application", "ii-ytmusic", "type", "oauth"])
    try:
        result = subprocess.run(
            command,
            check=False,
            input=json.dumps(value) if value else "",
            text=True,
            capture_output=True,
            timeout=20,
        )
        if action == "lookup" and result.returncode == 1 and not result.stderr:
            raise Failure("setup_required")
        result.check_returncode()
        if action == "lookup":
            return json.loads(result.stdout)
    except (OSError, subprocess.SubprocessError, ValueError):
        raise Failure("keyring_unavailable") from None


def configure():
    client = input("Client ID (TV): ").strip()
    secret = getpass("Client secret: ").strip()
    if not client or not secret:
        raise Failure("missing_credentials")
    keyring("store", {"client_id": client, "client_secret": secret})


locale_lock = threading.Lock()


def music_client(language=None, **kwargs):
    # YTMusic changes LC_ALL on construction. libmpv requires LC_NUMERIC=C.
    with locale_lock:
        try:
            return YTMusic(
                requests_session=BoundedSession(),
                language=language or region.language(SUPPORTED_LANGUAGES),
                location=region.country(SUPPORTED_LOCATIONS),
                **kwargs,
            )
        finally:
            locale.setlocale(locale.LC_NUMERIC, "C")


class Account:
    def __init__(self):
        self.pending = None
        self.api = self.identity = None
        self.session = BoundedSession()

    def credentials(self, data):
        return OAuthCredentials(
            data["client_id"], data["client_secret"], session=self.session
        )

    def login(self):
        data = keyring("lookup")
        if data.get("mode") == "desktop":
            raise Failure("use_browser_login")
        code = self.credentials(data).get_code()
        if "device_code" not in code:
            raise Failure("oauth_client_error")
        now = time.monotonic()
        self.pending = (data, code["device_code"], now + code["expires_in"])
        self.interval = code.get("interval", 5)
        self.next_poll = now + self.interval
        return {
            "url": code["verification_url"],
            "userCode": code["user_code"],
            "expiresIn": code["expires_in"],
            "retryAfter": self.interval,
        }

    def poll(self):
        now = time.monotonic()
        if not self.pending or now >= self.pending[2]:
            self.pending = None
            raise Failure("login_expired")
        if now < self.next_poll:
            return {"pending": True, "retryAfter": int(self.next_poll - now) + 1}
        data, device_code, _ = self.pending
        self.next_poll = now + self.interval
        token = self.credentials(data).token_from_code(device_code)
        if token.get("error") in ("authorization_pending", "slow_down"):
            if token["error"] == "slow_down":
                self.interval += 5
            self.next_poll = time.monotonic() + self.interval
            return {"pending": True, "retryAfter": self.interval}
        self.pending = None
        if not token.get("refresh_token"):
            raise Failure("login_failed")
        token["expires_at"] = int(time.time()) + token["expires_in"]
        data["token"] = token
        keyring("store", data)
        self.api = self.identity = None
        return {"signedIn": True}

    def client(self, required=False):
        try:
            data = keyring("lookup")
        except Failure as exc:
            if str(exc) != "setup_required":
                raise
            data = {}
        token = data.get("token")
        if (
            token
            and token.get("scope") == "https://www.googleapis.com/auth/youtube.readonly"
        ):
            if required:
                raise Failure("insufficient_scope")
            token = None
        if not token:
            self.api = self.identity = None
            if required:
                raise Failure("login_required")
            return None
        if self.identity != token["refresh_token"]:
            self.api = music_client(
                auth=token, oauth_credentials=self.credentials(data)
            )
            self.identity = token["refresh_token"]
        return self.api

    def library(self, limit):
        return self.client(required=True).get_library_songs(
            limit=limit, validate_responses=True
        )

    def logout(self):
        self.pending = self.api = self.identity = None
        try:
            data = keyring("lookup")
        except Failure as exc:
            if str(exc) != "setup_required":
                raise
            return {"signedIn": False}
        data.pop("token", None)
        keyring("store", data)
        return {"signedIn": False}
