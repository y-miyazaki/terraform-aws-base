# Ordering (ORD)

**ORD-01 (MUST): Order argument keys inside resource/module/data/output/variable blocks per the Terraform style guide**

Check: Within each resource, module, data, output, and variable block, are meta-arguments (`count`, `for_each`) first, then non-block arguments, nested blocks (blocks of one type adjacent), the `lifecycle` block, and `depends_on` last? Do `output` blocks start with type, description, value, sensitive and `variable` blocks with type, description, default, sensitive?
Why: Inconsistent ordering adds diff noise and makes change detection harder
Fix: Reorder the keys to the style guide order. Alphabetical order of the remaining arguments (also for `locals` blocks) and the `create`/`is_enabled`/`region` first rule are optional repository conventions, not required by this rule
Note: The companion validation's `--check-order` step (when its helper is available) checks only top-level arguments of `resource`, `data`, `module`, `output`, and `variable` blocks. When its output is supplied, take the status of those blocks from it and cite it; still evaluate `locals` blocks and nested blocks from source, because the step does not check them.
