"""Where the sound of an age-restricted song is, asked with the listener's own web session.

YouTube only delivers these to a signed-in account that is old enough. The session is the one
saved by web-login.py; it stays in memory and goes to youtube.com alone. Prints the same lines
as `worker --audio`. Exit codes: 3 when there is no session, 1 when YouTube refused.
"""

import re
import subprocess
import sys
from http.cookiejar import Cookie

from yt_dlp import YoutubeDL
from yt_dlp.extractor.youtube import YoutubeIE

NO_SESSION = 3


def web_session():
    result = subprocess.run(
        ["secret-tool", "lookup", "application", "ii-ytmusic", "type", "web"],
        timeout=12,
        check=False,
        capture_output=True,
        text=True,
    )
    return "" if result.returncode else result.stdout.strip()


def cookies(session):
    for pair in session.split(";"):
        name, found, value = pair.strip().partition("=")
        if found and name:
            yield Cookie(0, name, value, None, False, ".youtube.com", True, True, "/", True,
                         True, None, False, None, None, {})


class SignedYoutubeIE(YoutubeIE):
    # yt-dlp takes a session without the LOGIN_INFO cookie for a signed-out one. The login window
    # does not keep that cookie, and YouTube accepts the session without it.
    _has_auth_cookies = True

    @classmethod
    def ie_key(cls):
        return "Youtube"


def lines(info):
    artist = info.get("artist") or ", ".join(info.get("artists") or []) or info.get("uploader")
    values = (info["url"], info.get("title"), artist, info.get("duration"), info.get("thumbnail"))
    return ["NA" if v is None else " ".join(str(v).split()) for v in values]


def main(video):
    session = web_session()
    if not session:
        return NO_SESSION
    options = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "format": "ba[ext=webm]/ba/b",
        "js_runtimes": {"node": {}},
        "socket_timeout": 8,
        "retries": 1,
        "extractor_retries": 1,
    }
    with YoutubeDL(options, auto_init=False) as ydl:
        ydl.add_info_extractor(SignedYoutubeIE())
        for cookie in cookies(session):
            ydl.cookiejar.set_cookie(cookie)
        try:
            info = ydl.extract_info("https://www.youtube.com/watch?v=" + video, download=False)
        except Exception as exc:  # noqa: BLE001
            # Without addresses: they may be signed.
            print(re.sub(r"\S+://\S+", "", str(exc)), file=sys.stderr)
            return 1
    print("\n".join(lines(info)))
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2 or not re.fullmatch(r"[A-Za-z0-9_-]{11}", sys.argv[1]):
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
