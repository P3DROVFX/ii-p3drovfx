"""Silent end-to-end checks for the automatic mixer's edge analysis and cue policy."""
import inspect
import itertools
import json
import re
import subprocess
import tempfile
import unittest
import wave
from pathlib import Path
from unittest import mock

import numpy as np

import mix_planner
from mix_analyzer import AnalysisWorker, analyze_audio_file, bass_hits
from mix_daemon import MixDaemon
from mix_dsp import DeckDSP, DualDeckEngine, SpecialFXUnit, WetTail
from mix_exporter import export_mixed_audio
from mix_storage import PlaylistMixStore
from mix_fx import EXTRA_FX
from mix_presets import (MIX_STYLES, PRESET_META, build_curves_from_macro, compute_auto_transition,
                         compute_smart_reorder,
                         evaluate_transition, pair_reorder_cost, transition_duration_sec)


def track(drive, *, bpm=120, vocal=0, fade=0):
    edge = dict(drive=drive, motion=drive, level=drive, bass=drive, vocal=vocal, fade=fade)
    return dict(bpm=bpm, camelot="8A", duration=180, lastActiveSec=178, firstActiveSec=0,
                energyIn=0.7, energyOut=0.7, energyAvg=0.7, introProfile=edge, outroProfile=edge,
                defaultInCue=16, downbeats=list(range(0, 180, 2)),
                phraseBoundaries=[dict(kind="drop", time=32, bar=16)])


def write_audio(path, audio, sr=22050):
    with wave.open(str(path), "wb") as out:
        out.setparams((1, 2, sr, 0, "NONE", ""))
        out.writeframes((audio * 32767).astype("<i2").tobytes())


def driving_pair():
    """Bright bars over a kick, then twelve seconds of bare chords; the next song opens on its bass."""
    a, b = track(0.13, bpm=160), track(0.95, bpm=154)
    a.update(duration=182, lastActiveSec=180, downbeats=[i * 1.5 for i in range(120)])
    b["downbeats"] = [i * 240 / 154 for i in range(110)]

    def cells(n, low, mid, high, hit, voice):
        return dict(lo=[low] * n, mi=[mid] * n, hi=[high] * n, hit=[hit] * n, voc=[voice] * n)
    body, coda = cells(208, -13, -13, -23, 75, 25), cells(48, -34, -17, -31, 0, 60)
    a["edges"] = dict(step=0.25, outro=dict(start=116, **{k: body[k] + coda[k] for k in body}))
    b["edges"] = dict(step=0.25, intro=dict(start=0, **cells(160, -12, -17, -34, 70, 5)))
    return a, b


class AutoMix(unittest.TestCase):
    def test_waveform_fade_quiet_section_and_pickup(self):
        with tempfile.TemporaryDirectory() as tmp:
            t = np.arange(24 * 22050) / 22050
            pad = 0.3 * np.sin(2 * np.pi * 180 * t)
            path = Path(tmp) / "edge.wav"
            write_audio(path, pad * np.minimum(1, (24 - t) / 10))
            fading = analyze_audio_file("fade", path)
            self.assertGreater(fading["outroProfile"]["fade"], 0.7)
            self.assertLess(fading["outroProfile"]["drive"], 0.2)
            self.assertLess(fading["introProfile"]["motion"], 0.1)
            self.assertTrue(4 < fading["outroProfile"]["spanSec"] < 7)
            write_audio(path, pad * np.exp(-14 * (t % 0.25)))
            fast = analyze_audio_file("fast", path)
            self.assertGreater(fast["outroProfile"]["motion"], 0.8)
            self.assertGreater(fast["introProfile"]["drive"], 0.7)
            write_audio(path, pad * np.where(t < 5, 0.004, np.where(t > 11, 0.1, 1)))
            quiet = analyze_audio_file("quiet", path)
            self.assertLess(quiet["outroProfile"]["level"], 0.2)
            self.assertLess(quiet["outroProfile"]["fade"], 0.2)
            self.assertGreater(quiet["firstActiveSec"], 4.8)
            self.assertLess(quiet["introProfile"]["level"], 0.05)
            self.assertEqual(quiet["defaultInCue"], 0, "preserve audio below the activity gate")
            self.assertEqual(compute_auto_transition("a", "b", fading, quiet)["in_start_sec"], 0)
            write_audio(path, pad * np.where(t < 3, 0, 1))
            silent = analyze_audio_file("silent", path)
            self.assertTrue(2.7 < silent["defaultInCue"] < 3)

    def test_saved_order_retains_ownership(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = PlaylistMixStore(Path(tmp))
            for manual in (False, True):
                store.save("pl", dict(customOrder=["b", "a", "b"], orderByHand=manual, autoOrder=not manual))
                saved = store.load("pl")
                self.assertEqual(saved["customOrder"], ["b", "a", "b"])
                self.assertEqual(saved["orderByHand"], manual)
                self.assertEqual(saved["autoOrder"], not manual)

    def test_directed_order_beats_whole_track_similarity(self):
        calm = track(0.08, bpm=90)
        loud = track(0.92, bpm=120, vocal=0.82)
        for current, expected in ((track(0.09, fade=0.95), "calm"), (track(0.91), "loud")):
            meta = {"now": current, "loud": loud, "calm": calm}
            plan = compute_smart_reorder([{"videoId": k} for k in meta], meta,
                                         anchor_video_id="now", multi_start=False)
            self.assertEqual(plan["videoIds"][:2], ["now", expected])
        self.assertGreater(pair_reorder_cost(calm, loud), pair_reorder_cost(calm, track(0.92)))

    def test_smooth_order_measures_raw_tempo_and_minimizes_the_full_path(self):
        meta = {str(bpm): track(0.7, bpm=bpm) for bpm in (172, 89, 154, 96, 163, 120, 133)}
        meta["172"]["outroProfile"] = track(0.06, fade=1)["outroProfile"]
        meta["163"]["introProfile"] = track(0.1)["introProfile"]
        manual = dict(from_track_id="172", to_track_id="89", mode="custom", preset_name="blend", bars=2)
        tracks = [dict(videoId=k) for k in meta]
        plan = compute_smart_reorder(tracks, meta, [manual], "172", False)
        self.assertEqual(plan["videoIds"][:2], ["172", "163"])
        self.assertEqual(plan["stats"]["preservedCustomCount"], 0)
        self.assertEqual(plan["stats"]["avgBpmJump"], 13.8)
        costs = {(a, b): pair_reorder_cost(meta[a], meta[b]) for a, b in itertools.permutations(meta, 2)}
        def cost(order):
            return sum(costs[a, b] for a, b in zip(order, order[1:]))
        self.assertAlmostEqual(cost(plan["videoIds"]),
                               min(cost(("172", *rest)) for rest in itertools.permutations(list(meta)[1:])))
        dense = track(0.6, bpm=140)
        dense["introProfile"].update(bodyDensity=0.9, bodyBass=0.9)
        sparse = track(0.6, bpm=140)
        sparse["introProfile"].update(bodyDensity=0.3, bodyBass=0.5)
        self.assertLess(pair_reorder_cost(dense, dense), pair_reorder_cost(dense, sparse))

    def test_a_frantic_song_is_not_put_next_to_a_calm_one(self):
        # The same tempo, key and quiet ends. Under its own compressor the frantic one used to
        # read as having fewer attacks than the calm one.
        sr, rng = 22050, np.random.default_rng(3)
        t = np.arange(40 * sr) / sr
        ends = np.minimum(1, np.minimum(t, 40 - t) / 6)
        beat, sixteenth = t % (60 / 150), t % (15 / 150)
        kick = np.sin(2 * np.pi * 55 * beat) * np.exp(-9 * beat)
        chord = sum(np.sin(2 * np.pi * f * t) for f in (220, 277, 330)) / 3
        noise = rng.standard_normal(t.size)
        calm = 0.25 * ends * (0.7 * kick + 0.3 * chord)
        frantic = 0.95 * ends * np.tanh(4 * (kick + 0.4 * chord + 0.8 * noise * np.exp(-30 * sixteenth) + 0.25 * noise))
        with tempfile.TemporaryDirectory() as tmp:
            path, songs = Path(tmp) / "song.wav", {}
            for name, audio in (("calm", calm), ("frantic", frantic)):
                write_audio(path, audio)
                songs[name] = analyze_audio_file(name, path)
        slow, fast = (songs[n]["introProfile"] for n in ("calm", "frantic"))
        self.assertLess(slow["bodyIntensity"], 0.3)
        self.assertGreater(fast["bodyIntensity"], 0.7)
        self.assertGreater(fast["bodyDensity"], slow["bodyDensity"])

        def song(value, bpm):
            meta = track(0.05, bpm=bpm)
            for side in ("introProfile", "outroProfile"):
                meta[side] = dict(meta[side], bodyDensity=0.5, bodyBass=0.9, bodyIntensity=value)
            return meta
        # The two closest in tempo are the two furthest apart in everything else.
        meta = {"calm": song(0.2, 150), "wild": song(0.9, 148), "calm2": song(0.25, 143), "wild2": song(0.85, 155),
                "mid": song(0.55, 146)}
        order = compute_smart_reorder([{"videoId": k} for k in meta], meta)["videoIds"]
        self.assertGreater(abs(order.index("calm") - order.index("wild")), 1, order)
        self.assertEqual(abs(order.index("calm") - order.index("calm2")), 1, order)
        self.assertEqual(order[2], "mid", order)

    def test_order_cost_is_the_same_in_the_app(self):
        def hard(meta, value):
            for side in ("introProfile", "outroProfile"):
                meta[side] = dict(meta[side], bodyDensity=1 - value, **({"bodyIntensity": value} if value < 0.6 else {}))
            return meta
        songs = [dict(hard(track(0.3 + 0.1 * i, bpm=bpm), 0.15 * i), camelot=key, keyConfidence=sure)
                 for i, (bpm, key, sure) in enumerate([(164, "8A", 0.9), (82, "2A", 0.9), (124, "9B", 0.3), (98, "10B", 0.6), (0, "", 0.0)])]
        pairs = [[a, b] for a, b in itertools.permutations(songs, 2)]
        script = ("const vm=require('vm'),fs=require('fs'),L={};"
                  "vm.runInNewContext(fs.readFileSync(process.argv[1],'utf8').replace('.pragma library',''),L);"
                  "console.log(JSON.stringify(JSON.parse(fs.readFileSync(0)).map(p=>L.pairReorderCost(p[0],p[1]))))")
        logic = Path(__file__).resolve().parents[2] / "apps/music/MusicMixLogic.js"
        out = subprocess.run(["node", "-e", script, str(logic)], input=json.dumps(pairs), capture_output=True, text=True, check=True)
        for (a, b), app in zip(pairs, json.loads(out.stdout)):
            self.assertAlmostEqual(pair_reorder_cost(a, b), app, places=6)

    def test_every_style_has_a_name_in_the_app(self):
        # The engine only sends ids: what they are called, in each language, is in MixNames.qml.
        root = Path(__file__).resolve().parents[2]
        named = set(re.findall(r'\{ id: "(\w+)", +label: Translation\.tr', (root / "apps/music/mix/MixNames.qml").read_text()))
        self.assertEqual(set(PRESET_META) - named, set())

    def test_vocal_pickup_is_heard_at_once(self):
        a, b = track(0.9, bpm=157), track(0.8, bpm=130, vocal=0.95)
        for style in MIX_STYLES:
            for i in range(12):
                tr = compute_auto_transition(f"a{i}", "b", a, b, style=style)
                seconds = transition_duration_sec(tr["bars"], 157, 130, tr["beatmatch_mode"])
                # B is either brought up within a second or held back until its own drop.
                began = max(0, -tr["in_start_sec"])
                self.assertGreater(evaluate_transition(tr, min(1, (began + 1.0) / seconds))["gainB"], 0.6, tr["resolved_preset"])
                self.assertLessEqual(tr["in_start_sec"], 0)

    def test_a_song_that_loses_its_drums_hands_over_before_the_coda(self):
        a, b = driving_pair()
        for style in MIX_STYLES:
            for i in range(8):
                tr = compute_auto_transition(f"one{i}", "two", a, b, style=style)
                seconds = transition_duration_sec(tr["bars"], 160, 154, tr["beatmatch_mode"])
                self.assertLess(tr["out_start_sec"], 170, tr["resolved_preset"])
                self.assertGreaterEqual(tr["out_start_sec"], 160)
                self.assertAlmostEqual(tr["out_start_sec"] % 1.5, 0, delta=0.05) if tr["beatmatch_mode"] == "ramp" else None
                lows = []
                for p in np.linspace(0.02, 0.98, 40):
                    now = evaluate_transition(tr, p)
                    # Power of the bass of each song at the moment, through fader, isolator and filter.
                    kick = 1.0 if tr["out_start_sec"] + p * tr["bars"] * 1.5 < 168 else 0.0
                    thin = 1 if now["filterYB"] < 0.6 else 0
                    on = 1 if p * seconds >= -tr["in_start_sec"] else 0
                    lows.append((kick * now["gainA"] * now["eqA"][0], on * thin * now["gainB"] * now["eqB"][0]))
                both = sum(min(x, y) > 0.7 for x, y in lows) / len(lows) * seconds
                none = sum(max(x, y) < 0.3 for x, y in lows) / len(lows) * seconds
                self.assertLess(both, 1.2, f"two basses at once in {tr['resolved_preset']}")
                self.assertLess(none, 1.6, f"no bass at all in {tr['resolved_preset']}")

    def test_a_returning_kick_is_not_cut(self):
        a, b = driving_pair()
        for key in ("lo", "mi", "hi", "hit"):
            a["edges"]["outro"][key][-24:] = a["edges"]["outro"][key][:24]
        for i in range(8):
            tr = compute_auto_transition(f"one{i}", "two", a, b, style="club")
            self.assertGreater(tr["out_start_sec"] + tr["bars"] * 1.5, 176, tr["resolved_preset"])

    def test_calm_music_gets_no_drums_noise_or_brakes(self):
        loud_fx = {"impact", "snare_build", "vinyl_brake", "spinback", "bitcrush", "gate_116", "roll_14", "roll_18", "noise_sweep"}
        for style in MIX_STYLES:
            for i in range(20):
                a, b = track(0.2, bpm=80, fade=0.8), track(0.15, bpm=92)
                tr = compute_auto_transition(f"a{i}", "b", a, b, style=style)
                self.assertLessEqual(tr["in_start_sec"], 0)
                used = {tr[k]["type"] for k in ("fx_a", "fx_b", "fx_a_2", "fx_b_2")}
                self.assertFalse(used & loud_fx, (tr["resolved_preset"], used))

    def slow_pair(self, silent_intro=0):
        """Two soft songs around 75 BPM; B may open with some seconds of next to nothing."""
        def cells(n, level, hit):
            return dict(lo=[level] * n, mi=[level] * n, hi=[level - 12] * n, hit=[hit] * n, voc=[10] * n)
        a, b = track(0.3, bpm=76), track(0.3, bpm=74)
        for meta in (a, b):
            beat = 60 / meta["bpm"]
            meta.update(beats=[i * beat for i in range(int(180 / beat))])
            meta["downbeats"] = meta["beats"][::4]
        a["edges"] = dict(step=0.25, outro=dict(start=114, **cells(256, -16, 8)))
        quiet, body = cells(silent_intro * 4, -48, 0), cells(160 - silent_intro * 4, -16, 8)
        b["edges"] = dict(step=0.25, intro=dict(start=0, **{k: quiet[k] + body[k] for k in body}))
        return a, b

    def test_slow_songs_get_time_to_change_places(self):
        a, b = self.slow_pair()
        for style in MIX_STYLES:
            for i in range(12):
                tr = compute_auto_transition(f"s{i}", "t", a, b, style=style)
                seconds = transition_duration_sec(tr["bars"], 76, 74, tr["beatmatch_mode"])
                self.assertGreater(seconds, 5, tr["resolved_preset"])
                self.assertLess(seconds, 33)

    def test_a_silent_intro_is_covered_by_the_song_before(self):
        a, b = self.slow_pair(silent_intro=9)
        for i in range(8):
            tr = compute_auto_transition(f"s{i}", "t", a, b, style="smooth")
            seconds = transition_duration_sec(tr["bars"], 76, 74, tr["beatmatch_mode"])
            self.assertGreater(seconds, 9, tr["resolved_preset"])
            self.assertLessEqual(tr["in_start_sec"], 0)
            for second in range(1, 8):
                self.assertGreater(evaluate_transition(tr, second / seconds)["gainA"], 0.6, tr["resolved_preset"])

    def test_beats_that_wander_are_not_locked(self):
        a, b = self.slow_pair()
        for style in MIX_STYLES:
            modes = {compute_auto_transition(f"s{i}", "t", a, b, style=style)["beatmatch_mode"] for i in range(12)}
            self.assertIn("ramp", modes)
        rng = np.random.default_rng(4)
        a["beats"] = np.cumsum(60 / 76 * (1 + 0.14 * rng.standard_normal(len(a["beats"])))).tolist()
        for style in MIX_STYLES:
            for i in range(12):
                self.assertEqual(compute_auto_transition(f"s{i}", "t", a, b, style=style)["beatmatch_mode"], "off")

    def test_fast_songs_get_dj_moves(self):
        from mix_planner import _craft
        a, b = track(0.9, bpm=128), track(0.9, bpm=132)
        for style in ("club", "wild"):
            moves = [compute_auto_transition(str(i), "b", a, b, style=style)["resolved_preset"] for i in range(40)]
            self.assertGreater(sum(_craft(m) >= 0.25 for m in moves), 32, moves)

    def test_a_bare_voice_is_in_front_from_its_first_word(self):
        a, b = self.slow_pair()
        edge = b["edges"]["intro"]
        cells = 48
        for key, value in (("voc", 85), ("hit", 0), ("lo", -60)):
            edge[key] = [value] * cells + list(edge[key][cells:])
        tr = compute_auto_transition("a", "b", a, b, style="smooth")
        points = tr["curves"]["vol_b"]
        self.assertEqual(tr["resolved_preset"], "voice_first", tr["resolved_preset"])
        self.assertGreaterEqual(max(y for t, y, *_ in points if t <= 0.1), 0.9)

    def test_a_bass_takes_the_place_of_another(self):
        # The strikes come from the waveform: sharp in time, silent under a steady bass.
        low = np.full(40 * 150, 0.02)
        for start, stop in ((0.1, 6), (30, 33), (36.38, 39)):
            low[round(start * 150):round(stop * 150)] = 0.9
        hits = bass_hits(low, 150)
        self.assertEqual(len(hits), 3)
        for (time, power, rest), (due, waited) in zip(hits, ((0.1, 0.1), (30, 24), (36.38, 3.38))):
            self.assertAlmostEqual(time, due, delta=0.011)
            self.assertAlmostEqual(rest, waited, delta=0.03)
            self.assertAlmostEqual(power, 0.9, delta=0.01)

        # A, like the song this move was made for: bass and drums rest for three seconds, one last bass
        # comes back off the grid and dies away. B opens on its own bass, two beats before the first
        # bar line of its grid, at a tempo that cannot be locked to A.
        a, b = track(0.95, bpm=150), track(0.95, bpm=124)
        a["downbeats"] = [i * 1.6 for i in range(110)]
        b["downbeats"] = [0.9 + i * 240 / 124 for i in range(100)]
        n, strike = 248, 213
        outro = dict(lo=[-7.0] * n, mi=[-9] * n, hi=[-22] * n, hit=[35] * n, voc=[15] * n)
        for i in range(strike - 13, n):
            down = 0 if strike <= i < strike + 8 else 25 if i < strike else 0.8 * (i - strike - 8)
            for band in ("lo", "mi", "hi"):
                outro[band][i] -= down
            outro["hit"][i] = 35 if strike <= i < strike + 8 else 0
        a["edges"] = dict(step=0.25, outro=dict(start=116, **outro))
        b["edges"] = dict(step=0.25, intro=dict(start=0, lo=[-9] * 160, mi=[-15] * 160, hi=[-28] * 160,
                                                hit=[70] * 160, voc=[5] * 160))
        a["bassHits"], b["bassHits"] = [[169.33, 0.95, 3.2]], [[0.107, 1.0, 0.1]]

        def only(name, style):
            """The plan when this move competes with nothing but the plain fade."""
            few = {k: mix_planner.RECIPES[k] for k in (name, "fade")}
            with mock.patch.object(mix_planner, "RECIPES", few):
                return compute_auto_transition("a", "b", a, b, style=style)

        def at(points, moment):
            return float(np.interp(moment, *zip(*[p[:2] for p in points])))

        for style in ("club", "wild"):
            t = only("bass_takeover", style)
            self.assertEqual(t["resolved_preset"], "bass_takeover")
            self.assertAlmostEqual(t["out_start_sec"] - t["in_start_sec"] + 0.107, 169.33, delta=0.005)
            # B is open at its strike, the bass of A is gone, and until then A was alone.
            hit = (169.33 - t["out_start_sec"]) / transition_duration_sec(t["bars"], 150, 124, "off")
            self.assertEqual((at(t["curves"]["vol_b"], hit), at(t["curves"]["a_low"], hit)), (1, 0))
            self.assertEqual((at(t["curves"]["vol_b"], hit - 0.06), at(t["curves"]["a_low"], hit - 0.06)), (0, 0.5))
        for missing in (a, b):
            kept = missing.pop("bassHits")
            self.assertEqual(only("bass_takeover", "club")["resolved_preset"], "fade")
            missing["bassHits"] = kept

        # Without that strike the drums of B still open the song, and its grid still starts two beats
        # late. They wait for A to leave, whatever the drop.
        b["bassHits"], b["beats"] = [], [0.1 + i * 60 / 124 for i in range(400)]
        for name in ("bass_tease", "muffle_drop"):
            t = only(name, "club")
            self.assertEqual(t["resolved_preset"], name)
            opens = next(p[0] for p in t["curves"]["vol_b"] if p[1] > 0.5)
            shut = next(m for m in np.arange(0, 1, 0.005) if at(t["curves"]["vol_a"], m) < 0.5)
            self.assertLess((shut - opens) * transition_duration_sec(t["bars"], 150, 124, "off"), 60 / 124 / 2)

    def test_variety_limits_and_repeatability(self):
        a, b = track(0.9), track(0.9, bpm=124)
        b["downbeats"] = [1.1 + x for x in b["downbeats"]]
        seen = {}
        for style in MIX_STYLES:
            moves = seen[style] = {}
            for i in range(60):
                tr = compute_auto_transition(str(i), "b", a, b, style=style)
                self.assertEqual(tr, compute_auto_transition(str(i), "b", a, b, style=style))
                self.assertLessEqual(tr["in_start_sec"], 0)
                self.assertLessEqual(transition_duration_sec(tr["bars"], 120, 124, tr["beatmatch_mode"]), 16.5)
                moves[tr["resolved_preset"]] = moves.get(tr["resolved_preset"], 0) + 1
            self.assertGreaterEqual(len(moves), 3 if style == "smooth" else 5, moves)
            self.assertLess(max(moves.values()), 45, moves)
            self.assertLess(moves.get("fade", 0) + moves.get("rise", 0), 10, moves)
        legacy = dict(b, introProfile=None, firstActiveSec=16)
        self.assertEqual(compute_auto_transition("a", "b", a, legacy)["in_start_sec"], 0)

    def test_every_recipe_on_paper_matches_the_real_curves(self):
        positions = mix_planner.P[::5]
        for name in mix_planner.RECIPES:
            curves = mix_planner._macro(name)["curves"]
            spec = {**build_curves_from_macro(name), "schema_version": 2, "mode": "custom"}
            for deck in "ab":
                fader = mix_planner._sample(curves[f"vol_{deck}"], curves["vol_interp"], positions)
                for p, value in zip(positions, fader):
                    self.assertAlmostEqual(evaluate_transition(spec, p)[f"gain{deck.upper()}"], value, places=3, msg=name)

    def test_new_effects_are_clean_and_their_tails_die(self):
        t = np.arange(3 * 48000) / 48000
        song = (0.2 * np.sin(2 * np.pi * 330 * t) + 0.4 * np.sin(2 * np.pi * 55 * t) * np.exp(-(t % 0.5) * 18))
        song = np.repeat(song[:, None], 2, axis=1).astype(np.float32)
        for name in EXTRA_FX + ("roll_build",):
            fx, out = SpecialFXUnit(), []
            for i in range(0, len(song), 64):
                p = i / len(song)
                amount = 1 - p if name == "downlifter" else min(1, p * 1.2)
                dry, wet = fx.process(song[i:i + 64], name, amount, 0.75, 120.0, return_wet_separate=True, beat_phase=p * 6)
                out.append(dry + wet)
            out = np.vstack(out)
            self.assertTrue(np.isfinite(out).all(), name)
            self.assertLess(np.abs(out).max(), 1.6, name)
            self.assertGreater(np.abs(out - song).max(), 0.02, f"{name} does nothing")
            tail = WetTail([fx], 120.0)
            rest = np.zeros((5 * 48000, 2), dtype=np.float32)
            tail.add_to(rest)
            self.assertLess(np.abs(rest[-48000:]).max(), 1e-4, name)
            fx.reset()
            self.assertFalse(fx.has_active_state(), name)

    def test_skipping_while_an_echo_still_rings(self):
        """The fade of a skipped song and the tail of an effect are two different things."""
        for name in ("_tail", "_fx_tail"):
            self.assertIn(f"self.{name}:", inspect.getsource(DualDeckEngine.__init__))
        engine = DualDeckEngine.__new__(DualDeckEngine)
        engine._src_a = engine._src_b = None
        engine._tail = np.ones((64, 2), dtype=np.float32)
        engine._close_decks()
        self.assertIsNotNone(engine._tail, "closing the decks for the next song keeps the old one fading")
        self.assertIsNone(engine._fx_tail)

    def test_echo_rings_past_the_handover(self):
        deck, t = DeckDSP(), np.arange(48000) / 48000
        song = np.repeat((0.4 * np.sin(2 * np.pi * 440 * t))[:, None], 2, axis=1).astype(np.float32)
        for i in range(0, 48000 - 63, 64):
            deck.pull_and_process(64, lambda n, i=i: song[i:i + n] if len(song[i:i + n]) == n else np.zeros((n, 2), "f"),
                                  1.0, 1.0, 1.0, (1, 1, 1), 0.5, "echo_34_out_end", 0.7, 0.75, 120.0)
        tail = deck.take_tail()
        self.assertIsNotNone(tail)
        self.assertFalse(deck.special.tail_active, "the deck starts clean")
        rest = np.zeros((96000, 2), dtype=np.float32)
        tail.add_to(rest)
        self.assertGreater(np.abs(rest[:24000]).max(), 0.05)
        deck.close()

    def test_export_and_editor_ignore_old_auto_seek_but_keep_manual(self):
        with tempfile.TemporaryDirectory() as folder:
            base = Path(folder)
            daemon = MixDaemon(silent=True, cache_dir=base / "audio", db_path=base / "db",
                               playlists_dir=base / "playlists")
            daemon.emit = lambda ev: None
            try:
                t = np.arange(8 * 22050) / 22050
                write_audio(base / "a.wav", 0.2 * np.sin(2 * np.pi * 160 * t))
                # This pitch only occurs in the very first 300 ms of B.
                write_audio(base / "b.wav", 0.2 * np.sin(2 * np.pi * np.where(t < 0.3, 880, 440) * t))
                tracks = [dict(videoId=k, localPath=str(base / f"{k}.wav")) for k in "ab"]
                for row in tracks:
                    data = daemon.analyzer.ensure_sync(row["videoId"], row["localPath"])
                    summary = daemon.store.get_summary(row["videoId"])
                    self.assertEqual(summary["introProfile"], data["introProfile"])
                    self.assertEqual(summary["outroProfile"], AnalysisWorker._strip_heavy(data)["outroProfile"])
                saved = dict(schema_version=2, from_track_id="a", to_track_id="b",
                             mode="auto", preset_name="auto", in_start_sec=15, bars=8)
                req = dict(op="getTransitionData", fromVideoId="a", toVideoId="b", transition=saved)
                result = daemon.handle(req)
                plan = result["transition"]
                self.assertEqual(plan["in_start_sec"], 0)
                self.assertEqual(plan["resolved_preset"], result["autoInfo"]["presetName"])
                found = daemon.handle(dict(op="compatible", videoId="a", ids=["b", "a", "never seen"], most=1000))["songs"]
                self.assertEqual([s["videoId"] for s in found], ["b"])
                self.assertEqual(daemon.handle(dict(op="compatible", videoId="a", ids=["b"], most=0.001))["songs"], [])
                shown = daemon.handle(dict(op="autoPlans", pairs=[["a", "b"]]))["plans"]["a->b"]
                for k in ("vol_a", "vol_b", "vol_interp"):
                    self.assertEqual(shown["curves"][k], plan["curves"][k])
                daemon.engine._tracks = tracks
                daemon.engine._transitions = {"a->b": saved}
                live = daemon.engine._transition_for(0, 1, result["analysisA"], result["analysisB"])
                self.assertEqual(live["in_start_sec"], 0)
                self.assertEqual(live["out_start_sec"], plan["out_start_sec"])
                dest = base / "mix.wav"
                export_mixed_audio("test", "test", tracks, [saved], daemon.cache, daemon.analyzer,
                                   target_path=str(dest), fmt="wav")
                with wave.open(str(dest), "rb") as src:
                    rate = src.getframerate()
                    src.setpos(round((plan["out_start_sec"] + 0.07) * rate))
                    window = np.frombuffer(src.readframes(rate // 6), "<i2")[::2] / 32768
                spectrum = np.abs(np.fft.rfft(window * np.hanning(len(window)))) / len(window)
                self.assertGreater(spectrum[round(880 * len(window) / rate)], 0.01)
                saved.update(mode="custom", preset_name="custom", in_start_sec=3)
                self.assertEqual(daemon.handle(req)["transition"]["in_start_sec"], 3)
            finally:
                daemon.close()


if __name__ == "__main__":
    unittest.main()
