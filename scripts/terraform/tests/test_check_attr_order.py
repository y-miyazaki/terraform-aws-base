#!/usr/bin/env python3
"""Tests for check_attr_order.py. Run: python3 -m unittest discover -s scripts/terraform/tests"""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import check_attr_order as tao  # noqa: E402


def run(text: str, meta_keys: bool = False, alphabetical: bool = True) -> tuple[str, list[str], list[str]]:
    return tao.process_text(text, meta_keys, alphabetical)


class ResourceOrderTest(unittest.TestCase):
    def test_meta_keys_option_keeps_region_first(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  region = "r"\n  alpha = 2\n  tags = {}\n  mid = 3\n}\n'
        out, changed, _ = run(src, meta_keys=True)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  region = "r"\n  alpha = 2\n  mid = 3\n  tags = {}\n  zeta = 1\n}\n',
        )
        self.assertEqual(len(changed), 1)

    def test_region_is_an_ordinary_argument_by_default(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  region = "r"\n  alpha = 2\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\n  alpha = 2\n  region = "r"\n  zeta = 1\n}\n')

    def test_already_sorted_is_untouched(self) -> None:
        src = 'resource "a" "b" {\n  region = "r"\n  alpha = 2\n  tags = {}\n  zeta = 1\n}\n'
        out, changed, skipped = run(src, meta_keys=True)
        self.assertEqual(out, src)
        self.assertEqual((changed, skipped), ([], []))

    def test_nested_blocks_keep_order_and_follow_arguments(self) -> None:
        src = (
            'resource "a" "b" {\n  provisioner "local-exec" {\n    command = "x"\n  }\n  zeta = 1\n'
            '  lifecycle {\n    ignore_changes = [a]\n  }\n  alpha = 2\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  alpha = 2\n  zeta = 1\n\n  provisioner "local-exec" {\n    command = "x"\n  }\n\n'
            '  lifecycle {\n    ignore_changes = [a]\n  }\n}\n',
        )

    def test_tags_is_an_ordinary_argument(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  tags = {}\n  alpha = 1\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\n  alpha = 1\n  tags = {}\n  zeta = 1\n}\n')

    def test_lifecycle_then_depends_on_go_last(self) -> None:
        src = (
            'resource "a" "b" {\n  depends_on = [x]\n  lifecycle {\n    prevent_destroy = true\n  }\n'
            '  ebs {\n    size = 1\n  }\n  alpha = 1\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  alpha = 1\n\n  ebs {\n    size = 1\n  }\n\n'
            '  lifecycle {\n    prevent_destroy = true\n  }\n\n  depends_on = [x]\n}\n',
        )

    def test_blocks_are_separated_except_consecutive_same_type(self) -> None:
        src = (
            'resource "a" "b" {\n  zeta = 1\n  provisioner "x" {\n    a = 1\n  }\n  provisioner "y" {\n    a = 2\n  }\n'
            '  ebs {\n    size = 1\n  }\n  alpha = 1\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  alpha = 1\n  zeta = 1\n\n  provisioner "x" {\n    a = 1\n  }\n'
            '  provisioner "y" {\n    a = 2\n  }\n\n  ebs {\n    size = 1\n  }\n}\n',
        )

    def test_blocks_already_ordered_get_normalized_separators(self) -> None:
        src = 'resource "a" "b" {\n  a = 1\n\n  ebs {\n    s = 1\n  }\n  nic {\n    s = 1\n  }\n}\n'
        out, changed, _ = run(src)
        self.assertEqual(len(changed), 1)
        self.assertIn("  }\n\n  nic {", out)
        src = 'resource "a" "b" {\n  provisioner "x" {\n    a = 1\n  }\n\n  provisioner "y" {\n    a = 2\n  }\n}\n'
        out, changed, _ = run(src)
        self.assertEqual(out, src.replace("}\n\n  provisioner", "}\n  provisioner"))

    def test_section_comment_block_with_correct_order_is_ok_despite_separators(self) -> None:
        src = (
            'resource "a" "b" {\n  # section\n\n  a = 1\n\n  provisioner "x" {\n    a = 1\n  }\n\n'
            '  provisioner "y" {\n    a = 2\n  }\n}\n'
        )
        out, changed, skipped = run(src)
        self.assertEqual((out, changed, skipped), (src, [], []))

    def test_correct_block_layout_is_untouched(self) -> None:
        src = (
            'resource "a" "b" {\n  a = 1\n\n  provisioner "x" {\n    a = 1\n  }\n  provisioner "y" {\n    a = 2\n  }\n\n'
            '  ebs {\n    s = 1\n  }\n}\n'
        )
        out, changed, _ = run(src)
        self.assertEqual((out, changed), (src, []))

    def test_same_type_blocks_are_grouped_keeping_their_order(self) -> None:
        src = (
            'resource "a" "b" {\n  a = 1\n\n  provisioner "x" {\n    a = 1\n  }\n\n  ebs {\n    s = 1\n  }\n\n'
            '  provisioner "y" {\n    a = 2\n  }\n}\n'
        )
        out, changed, _ = run(src)
        self.assertEqual(len(changed), 1)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  a = 1\n\n  provisioner "x" {\n    a = 1\n  }\n  provisioner "y" {\n    a = 2\n  }\n\n'
            '  ebs {\n    s = 1\n  }\n}\n',
        )

    def test_comment_above_block_keeps_separator_stable(self) -> None:
        src = 'resource "a" "b" {\n  a = 1\n\n  # about ebs\n  ebs {\n    s = 1\n  }\n}\n'
        out, changed, _ = run(src)
        self.assertEqual((out, changed), (src, []))

    def test_head_meta_arguments_in_fixed_order(self) -> None:
        src = (
            'resource "a" "b" {\n  alpha = 1\n  providers = p\n  provider = q\n'
            '  # about count\n  count = 1\n  for_each = y\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  # about count\n  count = 1\n  for_each = y\n  provider = q\n  providers = p\n'
            '\n  alpha = 1\n}\n',
        )

    def test_provider_is_a_meta_argument_and_goes_first(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  provider = aws.west\n  alpha = 2\n  count = 1\n}\n'
        out, _, _ = run(src)
        self.assertEqual(
            out, 'resource "a" "b" {\n  count = 1\n  provider = aws.west\n\n  alpha = 2\n  zeta = 1\n}\n'
        )

    def test_leading_comment_travels_with_argument(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  # about alpha\n  alpha = 2\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\n  # about alpha\n  alpha = 2\n  zeta = 1\n}\n')

    def test_resource_source_and_version_are_ordinary_arguments(self) -> None:
        src = 'resource "a" "b" {\n  version = 1\n  alpha = 2\n  source = "s"\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\n  alpha = 2\n  source = "s"\n  version = 1\n}\n')

    def test_block_header_with_trailing_comment_is_reordered(self) -> None:
        src = 'resource "a" "b" { # note\n  zeta = 1\n  alpha = 2\n}\n'
        out, changed, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" { # note\n  alpha = 2\n  zeta = 1\n}\n')
        self.assertEqual(len(changed), 1)

    def test_section_comment_block_is_skipped(self) -> None:
        src = 'resource "a" "b" {\n  # --- group ---\n\n  zeta = 1\n  alpha = 2\n}\n'
        out, changed, skipped = run(src)
        self.assertEqual(out, src)
        self.assertEqual(changed, [])
        self.assertEqual(len(skipped), 1)

    def test_duplicate_argument_block_is_skipped(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  alpha = 2\n  zeta = 3\n}\n'
        out, changed, skipped = run(src)
        self.assertEqual(out, src)
        self.assertEqual(changed, [])
        self.assertEqual(len(skipped), 1)

    def test_other_block_types_are_untouched(self) -> None:
        src = 'terraform {\n  zeta = 1\n  alpha = 2\n}\nprovider "p" {\n  region = "r"\n  alias = "a"\n}\n'
        out, changed, _ = run(src)
        self.assertEqual(out, src)
        self.assertEqual(changed, [])


class ModuleLayoutTest(unittest.TestCase):
    def test_module_layout(self) -> None:
        src = (
            'module "m" {\n  zeta = 1\n  region = "r"\n  version = "1"\n  providers = { aws = aws.west }\n'
            '  source = "s"\n  is_enabled = true\n  alpha = 2\n  for_each = x\n}\n'
        )
        out, _, _ = run(src, meta_keys=True)
        self.assertEqual(
            out,
            'module "m" {\n  for_each = x\n  providers = { aws = aws.west }\n\n  source = "s"\n  version = "1"\n\n'
            '  is_enabled = true\n  region = "r"\n\n  alpha = 2\n  zeta = 1\n}\n',
        )


    def test_module_lifecycle_and_depends_on_go_last(self) -> None:
        src = (
            'module "m" {\n  depends_on = [x]\n  zeta = 1\n  lifecycle {\n    prevent_destroy = true\n  }\n'
            '  source = "s"\n  alpha = 2\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'module "m" {\n  source = "s"\n\n  alpha = 2\n  zeta = 1\n\n'
            '  lifecycle {\n    prevent_destroy = true\n  }\n\n  depends_on = [x]\n}\n',
        )


class OutputLayoutTest(unittest.TestCase):
    def test_output_follows_style_guide_order(self) -> None:
        src = (
            'output "o" {\n  depends_on = [x]\n  sensitive = true\n  value = v\n  extra = 1\n  description = "d"\n'
            '  type = string\n  precondition {\n    condition = true\n  }\n}\n'
        )
        out, changed, _ = run(src)
        self.assertEqual(len(changed), 1)
        self.assertEqual(
            out,
            'output "o" {\n  type = string\n  description = "d"\n  value = v\n  sensitive = true\n  extra = 1\n\n'
            '  precondition {\n    condition = true\n  }\n\n  depends_on = [x]\n}\n',
        )

    def test_correct_output_is_untouched(self) -> None:
        src = 'output "o" {\n  description = "d"\n  value = v\n  sensitive = true\n}\n'
        out, changed, skipped = run(src)
        self.assertEqual((out, changed, skipped), (src, [], []))

    def test_output_does_not_treat_count_or_region_specially(self) -> None:
        src = 'output "o" {\n  value = v\n  region = r\n  description = "d"\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'output "o" {\n  description = "d"\n  value = v\n  region = r\n}\n')

    def test_output_with_duplicate_argument_is_skipped(self) -> None:
        src = 'output "o" {\n  value = a\n  value = b\n}\n'
        _, changed, skipped = run(src)
        self.assertEqual(changed, [])
        self.assertEqual(len(skipped), 1)


class VariableLayoutTest(unittest.TestCase):
    def test_variable_follows_style_guide_order(self) -> None:
        src = (
            'variable "v" {\n  sensitive = true\n  validation {\n    condition = true\n  }\n  default = 1\n'
            '  nullable = false\n  description = "d"\n  type = number\n}\n'
        )
        out, changed, _ = run(src)
        self.assertEqual(len(changed), 1)
        self.assertEqual(
            out,
            'variable "v" {\n  type = number\n  description = "d"\n  default = 1\n  sensitive = true\n  nullable = false\n\n'
            '  validation {\n    condition = true\n  }\n}\n',
        )

    def test_correct_variable_is_untouched(self) -> None:
        src = 'variable "v" {\n  type = string\n  description = "d"\n  default = "x"\n}\n'
        out, changed, skipped = run(src)
        self.assertEqual((out, changed, skipped), (src, [], []))

    def test_multiple_validation_blocks_stay_together(self) -> None:
        src = (
            'variable "v" {\n  description = "d"\n  type = number\n  validation {\n    condition = true\n  }\n'
            '  validation {\n    condition = false\n  }\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'variable "v" {\n  type = number\n  description = "d"\n\n  validation {\n    condition = true\n  }\n'
            '  validation {\n    condition = false\n  }\n}\n',
        )

    def test_variable_with_duplicate_argument_is_skipped(self) -> None:
        _, changed, skipped = run('variable "v" {\n  type = a\n  type = b\n}\n')
        self.assertEqual((changed, len(skipped)), ([], 1))


class LocalsTest(unittest.TestCase):
    def test_locals_are_sorted_with_alphabetical(self) -> None:
        src = 'locals {\n  zeta = 1\n  depends_on = 2\n  alpha = {\n    b = 1\n  }\n}\n'
        out, changed, _ = run(src)
        self.assertEqual(len(changed), 1)
        self.assertEqual(out, 'locals {\n  alpha = {\n    b = 1\n  }\n  depends_on = 2\n  zeta = 1\n}\n')

    def test_locals_header_without_space_is_sorted_as_locals(self) -> None:
        out, _, _ = run('locals{\n  zeta = 1\n  depends_on = 2\n  alpha = 3\n}\n')
        self.assertEqual(out, 'locals{\n  alpha = 3\n  depends_on = 2\n  zeta = 1\n}\n')

    def test_meta_keys_do_not_apply_to_locals(self) -> None:
        out, _, _ = run('locals {\n  zeta = 1\n  region = 2\n  alpha = 3\n}\n', meta_keys=True)
        self.assertEqual(out, 'locals {\n  alpha = 3\n  region = 2\n  zeta = 1\n}\n')

    def test_locals_are_untouched_by_default(self) -> None:
        src = 'locals {\n  zeta = 1\n  alpha = 2\n}\n'
        out, changed, _ = run(src, alphabetical=False)
        self.assertEqual((out, changed), (src, []))

    def test_locals_with_section_comment_are_skipped(self) -> None:
        src = 'locals {\n  # network\n\n  zeta = 1\n  alpha = 2\n}\n'
        out, changed, skipped = run(src)
        self.assertEqual((out, changed, len(skipped)), (src, [], 1))

    def test_locals_with_duplicate_name_are_skipped(self) -> None:
        _, changed, skipped = run('locals {\n  a = 1\n  a = 2\n}\n')
        self.assertEqual((changed, len(skipped)), ([], 1))

    def test_sorted_locals_are_untouched(self) -> None:
        src = 'locals {\n  alpha = 1\n  zeta = 2\n}\n'
        out, changed, _ = run(src)
        self.assertEqual((out, changed), (src, []))


class OptionDefaultTest(unittest.TestCase):
    def test_source_and_version_stay_after_meta_arguments_by_default(self) -> None:
        src = 'module "m" {\n  zeta = 1\n  version = "1"\n  source = "s"\n  count = 2\n  alpha = 2\n}\n'
        out, _, _ = run(src, alphabetical=False)
        self.assertEqual(
            out, 'module "m" {\n  count = 2\n\n  source = "s"\n  version = "1"\n\n  zeta = 1\n  alpha = 2\n}\n'
        )

    def test_order_of_ordinary_arguments_is_kept_without_alphabetical(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  alpha = 2\n  lifecycle {\n    prevent_destroy = true\n  }\n  count = 1\n}\n'
        out, _, _ = run(src, alphabetical=False)
        self.assertEqual(
            out, 'resource "a" "b" {\n  count = 1\n\n  zeta = 1\n  alpha = 2\n\n  lifecycle {\n    prevent_destroy = true\n  }\n}\n'
        )

    def test_unsorted_arguments_are_not_a_violation_without_alphabetical(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1\n  alpha = 2\n}\n'
        out, changed, _ = run(src, alphabetical=False)
        self.assertEqual((out, changed), (src, []))

    def test_cli_alphabetical_option(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "main.tf"
            target.write_text('resource "a" "b" {\n  zeta = 1\n  alpha = 1\n}\n', encoding="utf-8")
            self.assertEqual(tao.main([str(target)]), 0)
            self.assertEqual(tao.main([str(target), "--alphabetical"]), 1)
            self.assertEqual(tao.main([str(target), "--alphabetical", "--fix"]), 0)
            self.assertEqual(target.read_text(encoding="utf-8"), 'resource "a" "b" {\n  alpha = 1\n  zeta = 1\n}\n')


class ParsingTest(unittest.TestCase):
    def test_braces_in_strings_and_interpolation(self) -> None:
        src = 'resource "a" "b" {\n  zeta = "{ ${var.x} }"\n  alpha = "}"\n  mid = { a = "${b}" }\n}\n'
        out, _, _ = run(src)
        self.assertEqual(
            out, 'resource "a" "b" {\n  alpha = "}"\n  mid = { a = "${b}" }\n  zeta = "{ ${var.x} }"\n}\n'
        )

    def test_escaped_interpolation_does_not_open_interpolation(self) -> None:
        src = 'resource "a" "b" {\n  zeta = "$${literal"\n  alpha = 1\n}\nresource "c" "d" {\n  y = 1\n  x = 2\n}\n'
        out, changed, _ = run(src)
        self.assertEqual(len(changed), 2)
        self.assertIn('resource "c" "d" {\n  x = 2\n  y = 1\n}', out)

    def test_heredoc_body_is_opaque(self) -> None:
        src = (
            'resource "a" "b" {\n  zeta = <<-EOT\n    { not = "a block" }\n    alpha = 1\n  EOT\n  alpha = 2\n}\n'
        )
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  alpha = 2\n  zeta = <<-EOT\n    { not = "a block" }\n    alpha = 1\n  EOT\n}\n',
        )

    def test_multiline_values_move_as_a_unit(self) -> None:
        src = 'resource "a" "b" {\n  zeta = [\n    1,\n    2,\n  ]\n  alpha = {\n    k = "v"\n  }\n}\n'
        out, _, _ = run(src)
        self.assertEqual(
            out,
            'resource "a" "b" {\n  alpha = {\n    k = "v"\n  }\n  zeta = [\n    1,\n    2,\n  ]\n}\n',
        )

    def test_comment_containing_braces(self) -> None:
        src = 'resource "a" "b" {\n  zeta = 1 # {\n  alpha = 2 // }\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\n  alpha = 2 // }\n  zeta = 1 # {\n}\n')

    def test_crlf_preserved(self) -> None:
        src = 'resource "a" "b" {\r\n  zeta = 1\r\n  alpha = 2\r\n}\r\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\r\n  alpha = 2\r\n  zeta = 1\r\n}\r\n')

    def test_condition_operators_are_not_attributes(self) -> None:
        src = 'resource "a" "b" {\n  zeta = a == b ? 1 : 2\n  alpha = c\n}\n'
        out, _, _ = run(src)
        self.assertEqual(out, 'resource "a" "b" {\n  alpha = c\n  zeta = a == b ? 1 : 2\n}\n')


class VerifyAndCliTest(unittest.TestCase):
    def test_rewrite_is_idempotent(self) -> None:
        src = 'module "m" {\n  zeta = 1\n  source = "s"\n  alpha = 2\n  depends_on = [x]\n}\n'
        once, _, _ = run(src)
        twice, changed, _ = run(once)
        self.assertEqual(once, twice)
        self.assertEqual(changed, [])
        self.assertIsNone(tao.verify(src, once))

    def test_verify_detects_lost_line(self) -> None:
        self.assertIsNotNone(tao.verify("a = 1\nb = 2\n", "a = 1\n"))

    def test_cli_check_and_fix(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "main.tf"
            target.write_text('resource "a" "b" {\n  zeta = 1\n  alpha = 2\n}\n', encoding="utf-8")
            self.assertEqual(tao.main([str(target), "--alphabetical"]), 1)
            self.assertIn("zeta = 1\n  alpha", target.read_text(encoding="utf-8"))
            self.assertEqual(tao.main([str(target), "--alphabetical", "--fix"]), 0)
            self.assertEqual(
                target.read_text(encoding="utf-8"), 'resource "a" "b" {\n  alpha = 2\n  zeta = 1\n}\n'
            )
            self.assertEqual(tao.main([str(target), "--alphabetical"]), 0)

    def test_cli_skips_terraform_cache_dir(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cached = Path(tmp) / ".terraform" / "modules" / "x"
            cached.mkdir(parents=True)
            (cached / "main.tf").write_text('resource "a" "b" {\n  z = 1\n  a = 2\n}\n', encoding="utf-8")
            self.assertEqual(tao.main([tmp, "--alphabetical"]), 0)


class AtomicWriteTest(unittest.TestCase):
    def test_fix_keeps_file_mode_and_leaves_no_temporary_files(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "main.tf"
            target.write_text('resource "a" "b" {\n  zeta = 1\n  alpha = 2\n}\n', encoding="utf-8")
            target.chmod(0o640)
            self.assertEqual(tao.main([str(target), "--alphabetical", "--fix"]), 0)
            self.assertEqual(target.stat().st_mode & 0o777, 0o640)
            self.assertEqual([entry.name for entry in Path(tmp).iterdir()], ["main.tf"])

    def test_failed_write_leaves_original_untouched_and_cleans_up(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            target = Path(tmp) / "main.tf"
            original = 'resource "a" "b" {\n  zeta = 1\n  alpha = 2\n}\n'
            target.write_text(original, encoding="utf-8")
            with mock.patch.object(os, "replace", side_effect=OSError("disk full")):
                with self.assertRaises(OSError):
                    tao.write_atomically(target, "rewritten\n")
            self.assertEqual(target.read_text(encoding="utf-8"), original)
            self.assertEqual([entry.name for entry in Path(tmp).iterdir()], ["main.tf"])


if __name__ == "__main__":
    unittest.main()
