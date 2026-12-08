# -*- coding: utf-8 -*-
"""MATLAB 入口回归：不依赖 MATLAB 安装也能检查复跑脚本与安全命名。"""
import unittest

import matlab_backend as backend
import xrd_core as core


class MatlabBackendTests(unittest.TestCase):
    def test_runner_name_is_valid_for_measured_stem(self):
        self.assertEqual(core.runner_name({"stem": "20261023-1"}),
                         "xrd_run_20261023_1")

    def test_runner_embeds_spec_and_defaults_to_no_overwrite(self):
        spec = {"stem": "sample", "sample_x": [1, 2], "cards": []}
        source = backend.runner_source(spec, "figures", force=False)
        self.assertIn("if nargin < 1\n    force = false;", source)
        self.assertIn("jsondecode('", source)
        self.assertIn('"sample_x":[1,2]', source)
        self.assertIn("xrd_matlab_draw(spec, force)", source)

    def test_runner_escapes_single_quotes(self):
        source = backend.runner_source({"stem": "a'b"}, "figures")
        self.assertIn("a''b", source)


if __name__ == "__main__":
    unittest.main()
