from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[2]


class BarAutohideSyncContractTest(unittest.TestCase):
    """The bar's widgets and the Wrapped Frame must share one animation clock.

    hiddenAmount already carries the autohide animation (elementMoveFast). The
    frame reads that animated value directly, so a second Behavior on the bar
    content's anchor margins makes the widgets chase a moving target and lag
    behind the frame on both show and hide.
    """

    def read(self, relative_path: str) -> str:
        return (ROOT / relative_path).read_text(encoding="utf-8")

    def autohide_block(self, source: str, marker: str) -> str:
        """The whole barContent item, including its bottom/right State."""
        return source.split(marker, 1)[1].split("Round decorators", 1)[0]

    def test_horizontal_bar_uses_the_hidden_amount_clock(self):
        source = self.read("modules/ii/bar/core/BarWindow.qml")
        block = self.autohide_block(source, "id: barContent")

        self.assertIn("topMargin: -barRoot.hiddenAmount", block)
        self.assertIn("anchors.bottomMargin: -barRoot.hiddenAmount", block)
        self.assertNotIn("Behavior on anchors.topMargin", block)
        self.assertNotIn("Behavior on anchors.bottomMargin", block)

        # The frame and the widgets read the same animated property.
        self.assertIn("hBarHiddenAmount: barRoot.hiddenAmount", source)
        hidden_behavior = source.split("property real hiddenAmount:", 1)[1].split("exclusionMode", 1)[0]
        self.assertIn("Behavior on hiddenAmount", hidden_behavior)
        self.assertIn("elementMoveFast.numberAnimation", hidden_behavior)

    def test_vertical_bar_uses_the_hidden_amount_clock(self):
        source = self.read("modules/ii/verticalBar/VerticalBar.qml")
        block = self.autohide_block(source, "id: barContent")

        self.assertIn("leftMargin: -barRoot.hiddenAmount", block)
        self.assertIn("anchors.rightMargin: -barRoot.hiddenAmount", block)
        self.assertNotIn("Behavior on anchors.leftMargin", block)
        self.assertNotIn("Behavior on anchors.rightMargin", block)

        self.assertIn("vBarHiddenAmount: barRoot.hiddenAmount", source)
        hidden_behavior = source.split("property real hiddenAmount:", 1)[1].split("exclusionMode", 1)[0]
        self.assertIn("Behavior on hiddenAmount", hidden_behavior)
        self.assertIn("elementMoveFast.numberAnimation", hidden_behavior)

    def test_wrapped_frame_has_no_second_autohide_animation(self):
        source = self.read("modules/ii/wrappedFrame/WrappedFrameVisuals.qml")
        self.assertIn("property real hBarHiddenAmount: 0", source)
        self.assertIn("property real vBarHiddenAmount: 0", source)
        self.assertNotIn("Behavior on hBarHiddenAmount", source)
        self.assertNotIn("Behavior on vBarHiddenAmount", source)


if __name__ == "__main__":
    unittest.main()
