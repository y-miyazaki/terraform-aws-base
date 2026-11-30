---
paths:
  - "**/*.tf"
  - "**/*.tfvars"
  - "**/*.hcl"
---

# Terraform Instructions

## Scope

- Scope covers designing, updating, and validating Terraform definitions.

## Standards

## Guidelines

### CI & Lint (CI)

- CI-01 (SHOULD): Avoid unstable args that create noisy plan diffs

### Compliance & Policy (COMP)

- COMP-01 (MUST): No default network, open firewall, or public storage by default
- COMP-02 (MUST): Policy documents via jsonencode or provider policy data sources

### Configuration Completeness (CFG)

- CFG-01 (SHOULD): Security-relevant arguments are set explicitly, not left to provider/service defaults
- CFG-02 (SHOULD): Reliability and failure-handling arguments are set explicitly
- CFG-03 (SHOULD): Module calls cover the module's security and operations inputs
- CFG-04 (SHOULD): Sibling resources and modules are configured symmetrically
- CFG-05 (SHOULD): Intentional omissions and suppressions are documented

### Cost Optimization (COST)

- COST-01 (SHOULD): Set explicit retention/metrics; avoid expensive defaults

### Data Sources & Imports (DATA)

- DATA-01 (SHOULD): Prefer variables over data sources when caller knows the value
- DATA-02 (SHOULD): Pass IDs/ARNs as variables instead of hardcoding lookups

### Dependency & Ordering (DEP)

- DEP-01 (SHOULD): Use depends_on only when implicit edges are insufficient

### Global / Base (G)

- G-01 (MUST): No secrets hardcoded in Terraform code
- G-02 (SHOULD): Version-constrain external modules
- G-03 (SHOULD): Constrain providers with lower and upper version bounds
- G-04 (MUST): Do not drive for_each/count with post-apply unknown values
- G-05 (MUST): Prefer for_each over count for keyed instances

### Integration & Consistency (INT)

- INT-01 (MUST): Encryption and resource-policy changes are matched on every side that must use the key or policy
- INT-02 (SHOULD): Failure paths reach a notification target
- INT-03 (SHOULD): No dead or permanently disabled code

### Migration & Refactor (MIG)

- MIG-01 (SHOULD): Use moved blocks to avoid resource recreation on refactors
- MIG-02 (SHOULD): Replace deprecated or end-of-support features
- MIG-03 (SHOULD): State-address changes are called out with their migration path
- MIG-04 (SHOULD): Switch superseded versions and policies to the current recommended one

### Modules (M)

- M-01 (SHOULD): Separate variables/locals/outputs by responsibility
- M-02 (SHOULD): Centralize tags and naming prefixes via locals/merge

### Naming & Documentation (N)

- N-01 (SHOULD): Module header documents purpose/overview
- N-02 (SHOULD): Documentation stays in sync with interface changes

### Ordering (ORD)

- ORD-01 (MUST): Order argument keys inside resource/module/data/output/variable blocks per the Terraform style guide

### outputs.tf (O)

- O-01 (SHOULD): Every output has a description
- O-02 (SHOULD): Outputs do not expose secrets (or mark sensitive)

### Patterns (P)

- P-01 (SHOULD): Use dynamic blocks only when static lists are impractical
- P-02 (SHOULD): for_each keys are stable across plans
- P-03 (SHOULD): Avoid count = 0/1 toggle chains for optional resources

### Performance & Limits (PERF)

- PERF-01 (SHOULD): Bound for_each/count collections; avoid unbounded expansion

### Security (SEC)

- SEC-01 (SHOULD): Enable encryption at rest with managed keys for sensitive resources
- SEC-02 (SHOULD): Access policies follow least privilege
- SEC-03 (SHOULD): Resource policies include Condition guards
- SEC-04 (MUST): No plaintext secrets in code or state-bound literals
- SEC-05 (SHOULD): Enable appropriate audit/access logging for sensitive resources

### State & Backend (STATE)

- STATE-01 (SHOULD): Remote backend with encryption + locking
- STATE-02 (SHOULD): No credentials embedded in backend config
- STATE-03 (SHOULD): Avoid workspaces unless documented as intentional

### Tagging (TAG)

- TAG-01 (MUST): Apply Name via merge(local.tags, { Name = "..." })

### Testing (TEST)

- TEST-01 (SHOULD): Module changes come with tests that assert behavior

### tfvars (T)

- T-01 (MUST): No secrets in tfvars
- T-02 (SHOULD): Separate tfvars by environment
- T-03 (SHOULD): No cross-environment identifiers in a tfvars file
- T-04 (SHOULD): Variable structure is consistent across environments and the example file

### variables.tf (V)

- V-01 (SHOULD): Prefer concrete types over any / map(any)
- V-02 (SHOULD): Variable descriptions mark (Required)/(Optional)
- V-03 (SHOULD): validation blocks match real business constraints

### Versioning (VERS)

- VERS-01 (MUST): required_version matches project standard range
- VERS-02 (MUST): Provider versions use >= lower, < upper form
- VERS-03 (SHOULD): Pin external modules (avoid mutable SHA/pseudo versions)

### Anti-Patterns (AP)

- AP-01 (MUST): Plaintext secrets in Terraform code or tfvars
- AP-02 (MUST): count for keyed resources instead of for_each
- AP-03 (SHOULD): Credentials embedded in backend configuration
- AP-04 (MUST): Unsafe defaults for network exposure
- AP-05 (MUST): Hand-written policy JSON strings

### Code Modification Guidelines

- Keep argument keys inside resource/module/data/local blocks alphabetically ordered (ORD-01).

## Testing and Validation

On-demand validation: see terraform-validation skill SKILL.md.

## Security Guidelines

- Do not place secrets directly in tfvars/code; use a secret manager or parameter store.
- Keep access permissions at least privilege and document the rationale for wildcard usage.
- Keep defaults on the safe side for encryption, audit logging, and public exposure settings.
