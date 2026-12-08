# -*- coding: utf-8 -*-
"""卡片库导入回归：只使用合成 PDF 文本夹具。"""
import contextlib
import io
import json
import os
import tempfile
import unittest

import xrd_cards


SYNTHETIC_JADE = """PDF#00-0000: QM=Common(+); d=Diffractometer; I=(Unknown)
Synthetic example, syn
X
Radiation=CuKa1  Lambda=1.5406
2-Theta    d(A)   I(f)  ( h k l)
 30.000  3.0000  100.0  ( 1 1 1)
"""


class CardDatabaseTests(unittest.TestCase):
    def test_first_import_creates_database_and_parent_directories(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = os.path.join(tmp, "card.txt")
            target = os.path.join(tmp, "nested", "local", "cards.json")
            with open(source, "w", encoding="utf-8", newline="\n") as f:
                f.write(SYNTHETIC_JADE)
            with contextlib.redirect_stdout(io.StringIO()):
                code = xrd_cards.main(["--cards-json", target, "--import", source,
                                       "--key", "Synthetic"])
            self.assertEqual(code, 0)
            with open(target, encoding="utf-8") as f:
                db = json.load(f)
            self.assertEqual(db["Synthetic"]["peaks"], [[30.0, 100.0, "111"]])

    def test_missing_read_database_has_readable_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            target = os.path.join(tmp, "missing", "cards.json")
            with self.assertRaises(FileNotFoundError) as caught:
                xrd_cards.load_db(target)
            self.assertIn("请先用 --import 创建", str(caught.exception))


if __name__ == "__main__":
    unittest.main()
