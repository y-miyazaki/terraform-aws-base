# Terraform Validation - Troubleshooting Guide

## terraform fmt Failures

**Issue**: Code not formatted

**Fix**: `bash <skill-dir>/scripts/validate.sh --fix`

## terraform validate Failures

**Common issues**:

- Missing required arguments
- Invalid resource references
- Type mismatches

**Fix**: Read error message and correct configuration

## tflint Failures

**Common issues**:

- Deprecated syntax
- Best practice violations

**Fix**: Update code according to suggestions

## trivy Findings

**Common security issues**:

- Unencrypted storage
- Overly permissive access policies
- Missing encryption at rest
- Public access enabled

**Fix**: Add security controls as recommended
