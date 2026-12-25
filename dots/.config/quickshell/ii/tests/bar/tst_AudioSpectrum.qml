import QtQuick
import QtTest
import "../../modules/ii/bar/widgets/audioVisualizer/Spectrum.js" as Spectrum

TestCase {
    name: "AudioSpectrum"

    function test_all_bins_reach_their_column() {
        const bands = new Array(16).fill(0);
        for (let bin = 0; bin < 32; ++bin) {
            const points = new Array(32).fill(0);
            points[bin] = 250;
            Spectrum.sample(points, bands, 1, true);
            for (let i = 0; i < bands.length; ++i)
                compare(bands[i], i === Math.floor(bin / 2) ? 0.5 : 0);
        }
    }

    function test_sensitivity_and_short_frames() {
        const bands = new Array(16).fill(1);
        verify(Spectrum.sample([100, 125, 850, 0, -20], bands, 2, true));
        compare(bands[0], 0.5);
        compare(bands[1], 1);
        for (let i = 2; i < bands.length; ++i)
            compare(bands[i], 0);
    }

    function test_release_settles_and_silence_stops_updates() {
        const bands = new Array(16).fill(0);
        verify(!Spectrum.sample([], bands, 1, false));
        verify(Spectrum.sample([1000], bands, 1, false));
        const attack = bands[0];
        verify(attack > 0.75 && attack < 1);
        verify(Spectrum.sample([], bands, 1, false));
        verify(bands[0] > attack / 2 && bands[0] < attack);
        for (let i = 0; i < 18; ++i)
            Spectrum.sample([], bands, 1, false);
        compare(bands[0], 0);
        verify(!Spectrum.sample([], bands, 1, false));
    }

    function test_reduced_motion_skips_interpolation() {
        const bands = new Array(16).fill(0);
        verify(Spectrum.sample([1000], bands, 1, true));
        compare(bands[0], 1);
        verify(!Spectrum.sample([1000], bands, 1, true));
        verify(Spectrum.sample([], bands, 1, true));
        compare(bands[0], 0);
    }
}
