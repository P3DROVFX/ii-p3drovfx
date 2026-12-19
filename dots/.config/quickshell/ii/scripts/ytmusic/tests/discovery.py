"""Live read-only catalogue checks using the connected web session and silent mpv."""

from features import Backend


def run(c):
    call = c.request
    home = call("home", rows=4)
    print(
        "filters",
        len(home["filters"]),
        "feedback",
        sum("feedbackId" in item for row in home["sections"] for item in row["items"]),
    )
    filtered = call("home", filter=home["filters"][0]["params"], rows=3)
    assert filtered["sections"]
    assert call("home", filter="", rows=2)["filters"]
    print("filtered", len(filtered["sections"]))
    for section in ("albums", "videos", "episodes"):
        cur = None
        items = []
        for _ in range(10):
            page = call("releases", section=section, cursor=cur, limit=50)
            items.extend(page["items"])
            cur = page["cursor"]
            if cur is None:
                break
        print(
            section,
            len(items),
            len({x.get("videoId") or x.get("browseId") for x in items}),
        )
        assert items and not cur
    print("recap", call("recap")["available"])
    print("uploads", len(call("uploads")))
    print("podcasts", len(call("podcasts")))
    assert not call("downloads")["available"]
    assert not call("playlistPermissions", playlistId="LM")["canEdit"]
    for country in ("BR", "ZZ"):
        charts = call("charts", country=country)
        print(country, len(charts["countries"]["options"]), len(charts["sections"]))
        assert charts["sections"]
    groups = call("moods")
    assert call("mood", params=groups[0]["items"][0]["params"])
    episode = call("episode", videoId=items[0]["videoId"])
    show = call("podcast", browseId=episode["browseId"])
    print("episodes in show", len(show["episodes"]))
    assert not call("status")["historySync"]
    call("play", videoId=show["episodes"][0]["videoId"])
    assert c.event() == "loaded"
    call("stop")
    print("OK")


if __name__ == "__main__":
    b = Backend()
    try:
        run(b)
    finally:
        b.close()
