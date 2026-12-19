"""Read-only YouTube Data API fallback for accounts rejected by Music."""

from account import BoundedSession, Failure


class YouTube:
    def __init__(self, api):
        self.api = api
        self.session = BoundedSession()

    def fetch(self, endpoint, **params):
        response = self.session.get(
            "https://www.googleapis.com/youtube/v3/" + endpoint,
            headers={"Authorization": self.api.headers["authorization"]},
            params={"part": "snippet", "maxResults": 50, **params},
        )
        data = response.json()
        if response.status_code == 401:
            raise Failure("login_required")
        if not response.ok:
            reasons = {e.get("reason") for e in data.get("error", {}).get("errors", [])}
            if "accessNotConfigured" in reasons:
                raise Failure("youtube_api_disabled")
            if "quotaExceeded" in reasons:
                raise Failure("youtube_quota_exceeded")
            raise Failure("youtube_request_failed")
        return data.get("items", [])

    def profile(self):
        channels = self.fetch("channels", mine="true")
        if not channels:
            raise Failure("no_channel")
        info = channels[0]["snippet"]
        return {
            "accountName": info["title"],
            "channelHandle": info.get("customUrl"),
            "accountPhotoUrl": cover(info),
        }

    def playlists(self, limit):
        return [
            {
                "type": "playlist",
                "playlistId": row["id"],
                "title": row["snippet"]["title"],
                "thumbnail": cover(row["snippet"]),
            }
            for row in self.fetch("playlists", mine="true")[:limit]
        ]

    def liked(self, limit):
        rows = self.fetch("videos", myRating="like")
        return [
            song(row["id"], row["snippet"], True)
            for row in rows
            if row["snippet"].get("categoryId") == "10"
        ][:limit]

    def playlist(self, identifier, limit):
        rows = self.fetch("playlistItems", playlistId=identifier)
        return [
            song(row["snippet"]["resourceId"]["videoId"], row["snippet"], None)
            for row in rows
            if row["snippet"].get("thumbnails")
        ][:limit]


def cover(info):
    sizes = info.get("thumbnails", {})
    return next(
        (sizes[k]["url"] for k in ("high", "medium", "default") if k in sizes), None
    )


def song(identifier, info, liked):
    artist = info.get("videoOwnerChannelTitle") or info.get("channelTitle")
    return {
        "type": "song",
        "videoId": identifier,
        "title": info["title"],
        "artists": [artist] if artist else [],
        "thumbnail": cover(info),
        "liked": liked,
        "album": None,
        "duration": None,
    }
