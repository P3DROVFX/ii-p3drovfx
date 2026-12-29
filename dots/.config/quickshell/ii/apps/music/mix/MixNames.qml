pragma Singleton
import QtQuick
import Quickshell
import qs.services
import "../MusicMixLogic.js" as MixLogic

// What the mixer calls things. The engine and MusicMixLogic only deal in ids ("echo_drop",
// "clash"); the names of those ids, in the language of the interface, are all here.
Singleton {
    id: root

    // The styles of a transition, in the order they are offered.
    readonly property var styles: [
        { id: "custom",        label: Translation.tr("By hand"), about: Translation.tr("The curves you drew") },
        { id: "auto",          label: Translation.tr("Auto"), about: Translation.tr("Chosen by listening to how A ends and B begins") },
        { id: "club_overlap",  label: Translation.tr("Club Overlap"), about: Translation.tr("Long overlap, bass swaps halfway, a touch of reverb") },
        { id: "blend",         label: Translation.tr("Blend"), about: Translation.tr("Soft three-band blend, no filter") },
        { id: "rise",          label: Translation.tr("Rise"), about: Translation.tr("B opens up while A thins out, bass swaps at the end") },
        { id: "afterglow",     label: Translation.tr("Afterglow"), about: Translation.tr("Even crossfade, bass swaps halfway") },
        { id: "echo_out",      label: Translation.tr("Echo Out"), about: Translation.tr("A leaves in an echo on the beat, bass cut fast") },
        { id: "drop_build",    label: Translation.tr("Drop Build"), about: Translation.tr("A loops, thins out and builds up to the drop") },
        { id: "stutter_tease", label: Translation.tr("Stutter Tease"), about: Translation.tr("Chopped volume with a zigzagging filter") },
        { id: "surge",         label: Translation.tr("Surge"), about: Translation.tr("Punchy entrance with echo and a noise sweep") },
        { id: "wave",          label: Translation.tr("Wave"), about: Translation.tr("The filter sways, with airy reverb") },
        { id: "melt",          label: Translation.tr("Melt"), about: Translation.tr("16 bars, A sinks into a deep filter and reverb") },
        { id: "voice_first",   label: Translation.tr("Voice First"), about: Translation.tr("For a B that opens singing: its voice in front, A muffled under it") },
        { id: "drift",         label: Translation.tr("Drift"), about: Translation.tr("For slow songs: B comes in from the treble down, its bass last") },
        { id: "bridge",        label: Translation.tr("Bridge"), about: Translation.tr("A chord of A is held and B grows out of it") },
        { id: "trail",         label: Translation.tr("Trail"), about: Translation.tr("The last phrase of A echoes away behind B") },
        { id: "dissolve",      label: Translation.tr("Dissolve"), about: Translation.tr("A thins out and washes away in reverb") },
        { id: "slam",          label: Translation.tr("Slam"), about: Translation.tr("One-bar cut with an echo tail") },
        { id: "echo_drop",     label: Translation.tr("Echo Drop"), about: Translation.tr("A leaves in an echo and B hits on the beat") },
        { id: "roll_drop",     label: Translation.tr("Beat Roll"), about: Translation.tr("The beat repeats faster until B drops") },
        { id: "riser_drop",    label: Translation.tr("Riser"), about: Translation.tr("Tension and noise until the bass of B arrives") },
        { id: "brake_drop",    label: Translation.tr("Vinyl Brake"), about: Translation.tr("A stops like a record and B starts") },
        { id: "pump_blend",    label: Translation.tr("Pump"), about: Translation.tr("A pumps with the beat while B comes in") },
        { id: "loop_out",      label: Translation.tr("Loop Out"), about: Translation.tr("The last bar of A loops and fades away") },
        { id: "loop_tease",    label: Translation.tr("Loop Tease"), about: Translation.tr("A loop of B teases before it is let go") },
        { id: "bass_swap",     label: Translation.tr("Bass Swap"), about: Translation.tr("Both songs stay up and only the bass changes hands") },
        { id: "muffle_out",    label: Translation.tr("Undertow"), about: Translation.tr("A sinks under water while B takes over the top") },
        { id: "muffle_drop",   label: Translation.tr("Muffle Drop"), about: Translation.tr("A is muffled more and more until B hits") },
        { id: "bass_tease",    label: Translation.tr("Bass Tease"), about: Translation.tr("The bass of A is pulled out and comes back with B") },
        { id: "bass_takeover", label: Translation.tr("Bass Takeover"), about: Translation.tr("The first bass of B hits in place of a bass of A") },
        { id: "door_open",     label: Translation.tr("Next Room"), about: Translation.tr("B plays muffled under A, then opens with its bass") },
        { id: "bass_trade",    label: Translation.tr("Bass Trade"), about: Translation.tr("The two songs take turns on the bass") },
        { id: "handoff",       label: Translation.tr("Handoff"), about: Translation.tr("A darkens and leaves in echoes while B comes in without bass") },
        { id: "dub_out",       label: Translation.tr("Dub Out"), about: Translation.tr("A leaves in dark echoes that feed on themselves") },
        { id: "phase_ride",    label: Translation.tr("Phaser"), about: Translation.tr("A phaser carries A away over the beat of B") },
        { id: "gate_out",      label: Translation.tr("Gate"), about: Translation.tr("A is chopped on the beat until B takes over") },
        { id: "radio_in",      label: Translation.tr("Radio In"), about: Translation.tr("B starts like a small radio and opens up") },
        { id: "crush_out",     label: Translation.tr("Crush"), about: Translation.tr("A breaks up into digital grit") },
        { id: "wash_out",      label: Translation.tr("Wash Out"), about: Translation.tr("A stops and its reverb rings under B") },
        { id: "freeze_out",    label: Translation.tr("Freeze"), about: Translation.tr("The last chord of A hangs while B comes in") },
        { id: "spinback_drop", label: Translation.tr("Spinback"), about: Translation.tr("The record is pulled back and B hits") },
        { id: "snare_drop",    label: Translation.tr("Snare Build"), about: Translation.tr("A snare roll builds up to the drop of B") },
        { id: "impact_drop",   label: Translation.tr("Impact"), about: Translation.tr("A cuts out and a deep hit brings B in") },
        { id: "swell_in",      label: Translation.tr("Swell"), about: Translation.tr("A reversed swell pulls B in") },
        { id: "fade",          label: Translation.tr("Fade"), about: Translation.tr("Plain fade, no beat matching") },
        { id: "no_transition", label: Translation.tr("Hard cut"), about: Translation.tr("B comes in the moment A ends") },
        { id: "no_mix",        label: Translation.tr("No mix"), about: Translation.tr("Both songs play in full") }
    ]

    // Ids of older saved mixes and of the live desk.
    readonly property var _aliases: ({ sonic: "club_overlap", echo: "echo_out", buildup: "drop_build", brake: "brake_drop", vinyl_brake: "brake_drop", by_hand: "custom" })
    readonly property var _byId: {
        const map = {};
        for (const s of root.styles) map[s.id] = s;
        return map;
    }

    function style(id: string): string {
        const key = String(id || "auto").toLowerCase();
        return (root._byId[root._aliases[key] ?? key] ?? root._byId.auto).label;
    }

    // `shown`: MixLogic.transitionDisplay()
    function transition(shown: var): string { return root.style(shown?.style ?? "auto"); }
    function detail(shown: var): string {
        if (shown?.kind === "nomix") return Translation.tr("Both play in full");
        if (shown?.kind === "cut") return Translation.tr("Cuts silence at the end");
        return root.bars(shown?.bars ?? 8);
    }
    function bars(n: int): string { return n === 1 ? Translation.tr("1 bar") : Translation.tr("%1 bars").arg(n); }

    // `harmony`: MixLogic.harmonyInfo() or pairHarmony()
    function harmony(id: string): string {
        switch (id) {
        case "harmonic": return Translation.tr("Harmonic");
        case "matched": return Translation.tr("Key matched");
        case "energy": return Translation.tr("Energy shift");
        case "drop": return Translation.tr("Tempo change");
        case "clash": return Translation.tr("Dissonant");
        default: return Translation.tr("No musical key");
        }
    }

    // `tempo`: MixLogic.bpmDiffInfo()
    function tempo(tempo: var): string {
        if (!tempo?.known) return "";
        return tempo.diff > 0 ? "Δ " + tempo.diff + " BPM" : Translation.tr("Same BPM");
    }

    // `mode`: from MixLogic.djFilterReadout()
    function filter(mode: string): string {
        return mode === "lpf" ? Translation.tr("Muffled") : mode === "hpf" ? Translation.tr("No bass") : Translation.tr("Normal");
    }
}
