"""Tests for src/make_pptx.py. Run with: python3 -m unittest discover tests"""

import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image
from pptx import Presentation

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "src"))
import make_pptx  # noqa: E402


class FitTests(unittest.TestCase):
    def test_wide_image_fills_width(self):
        left, top, w, h = make_pptx.fit(2000, 500, 1600, 900)
        self.assertEqual((left, w), (0, 1600))
        self.assertEqual(h, 400)
        self.assertEqual(top, 250)

    def test_tall_image_fills_height(self):
        left, top, w, h = make_pptx.fit(500, 1000, 1600, 900)
        self.assertEqual((top, h), (0, 900))
        self.assertEqual(w, 450)
        self.assertEqual(left, 575)


class BuildDeckTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def make_image(self, name, size, mode="RGB", fmt=None, exif_orientation=None):
        path = self.tmp / name
        im = Image.new(mode, size, "red" if mode == "RGB" else None)
        kwargs = {}
        if exif_orientation:
            exif = Image.Exif()
            exif[make_pptx.EXIF_ORIENTATION] = exif_orientation
            kwargs["exif"] = exif
        im.save(path, format=fmt, **kwargs)
        return path

    def assert_centred_and_inside(self, prs):
        sw, sh = prs.slide_width, prs.slide_height
        for slide in prs.slides:
            (pic,) = slide.shapes
            self.assertGreaterEqual(pic.left, 0)
            self.assertGreaterEqual(pic.top, 0)
            self.assertLessEqual(pic.left + pic.width, sw)
            self.assertLessEqual(pic.top + pic.height, sh)
            self.assertLessEqual(abs(pic.left * 2 + pic.width - sw), 2)
            self.assertLessEqual(abs(pic.top * 2 + pic.height - sh), 2)

    def test_one_slide_per_image_on_16_by_9(self):
        images = [
            self.make_image("wide.png", (1600, 400)),
            self.make_image("tall.jpg", (300, 900)),
            self.make_image("alpha.png", (500, 500), mode="RGBA"),
        ]
        out = self.tmp / "deck.pptx"
        self.assertEqual(make_pptx.build_deck(images, out), 3)

        prs = Presentation(str(out))
        self.assertEqual(len(prs.slides), 3)
        self.assertAlmostEqual(prs.slide_width / prs.slide_height, 16 / 9, places=2)
        self.assert_centred_and_inside(prs)

    def test_aspect_ratio_is_kept(self):
        out = self.tmp / "deck.pptx"
        make_pptx.build_deck([self.make_image("a.png", (1000, 250))], out)
        (pic,) = Presentation(str(out)).slides[0].shapes
        self.assertAlmostEqual(pic.width / pic.height, 4.0, places=2)

    def test_webp_is_reencoded(self):
        out = self.tmp / "deck.pptx"
        make_pptx.build_deck([self.make_image("a.webp", (400, 300), fmt="WEBP")], out)
        self.assertEqual(len(Presentation(str(out)).slides), 1)

    def test_exif_rotation_is_applied(self):
        # Orientation 6 = rotate 90 degrees, so a 400x200 photo shows as 200x400.
        img = self.make_image("rotated.jpg", (400, 200), fmt="JPEG", exif_orientation=6)
        out = self.tmp / "deck.pptx"
        make_pptx.build_deck([img], out)
        (pic,) = Presentation(str(out)).slides[0].shapes
        self.assertLess(pic.width, pic.height)

    def test_cli_reports_missing_file(self):
        code = make_pptx.main(["-o", str(self.tmp / "x.pptx"), str(self.tmp / "nope.png")])
        self.assertEqual(code, 1)

    def test_cli_writes_deck(self):
        img = self.make_image("a.png", (10, 10))
        out = self.tmp / "sub" / "x.pptx"
        self.assertEqual(make_pptx.main(["-o", str(out), str(img)]), 0)
        self.assertTrue(out.is_file())


if __name__ == "__main__":
    unittest.main()
