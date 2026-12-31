# Node.js Modules

This directory contains development and validation instructions for Lambda-oriented Node.js modules.

## Target Modules

- `s3_notification_s3_object_created_for_athena`
- `kinesis_data_firehose_cloudwatch_logs_processor`

## Security Fix Policy

To address vulnerabilities reported by `npm audit` (including `fast-xml-parser`), the following controls are applied:

- Pin AWS SDK clients (`@aws-sdk/*`) to explicit versions.
- Force a patched parser version (`fast-xml-parser`) with `overrides`.

The pinned versions are defined in each project's `package.json`.

## Validation Steps

### 1. Run Full Validation

```bash
/workspace/scripts/nodejs/validate.sh -f
```

Expected result:

- `Projects passed: 2`
- `Projects failed: 0`

### 2. Run Local Tests (`test-local.js`)

The tests make no AWS call (mock S3 client; the Kinesis sample event needs no re-ingestion), so AWS credentials are not needed.
Do not commit profile names, account IDs, or credential values into this repository.

#### kinesis_data_firehose_cloudwatch_logs_processor

```bash
cd /workspace/nodejs/kinesis_data_firehose_cloudwatch_logs_processor
npm test
```

#### s3_notification_s3_object_created_for_athena

```bash
cd /workspace/nodejs/s3_notification_s3_object_created_for_athena
npm test
```

`npm test` runs the `node:test` suite (`test/move-objects.test.mjs`, mock S3 client) and then `test-local.js` (sample event). A failed copy or delete makes the handler throw so the asynchronous invocation is retried; `NoSuchKey` on copy (object already moved by an earlier attempt) is not an error.

### 3. Run Local Tests in Docker

Without a local Node.js, `scripts/nodejs/test_local.sh` builds an image from `nodejs/Dockerfile` (dependencies installed with `npm ci` from `package-lock.json`) and runs the module's `test-local.js` in the container. Only Docker is required. The default module is `kinesis_data_firehose_cloudwatch_logs_processor`.

```bash
/workspace/scripts/nodejs/test_local.sh s3_notification_s3_object_created_for_athena
```

## Packaging

Terraform builds the deployment zips in `terraform/monitor`; you do not commit them.

- **Lambda** (`kinesis_data_firehose_cloudwatch_logs_processor`, `s3_notification_s3_object_created_for_athena`):
  `terraform-aws-modules/lambda` runs `npm ci --omit=dev` and zips the project during `terraform apply`.
  The zip file name is derived from the source content, so the function updates only when the code or `package-lock.json` changes.
- **Synthetics Canary** (`synthetics_canary_heartbeat`, `synthetics_canary_linkcheck`):
  `data.archive_file` zips `index.js` at the zip root.

Prerequisites: `node`, `npm` and `python3` on the machine that runs `terraform apply` (the `ubuntu-26.04` GitHub-hosted runner has them).
Output goes to `terraform/monitor/builds/` (gitignored).

## Notes

- Run `npm audit --audit-level=high` after dependency changes.
- Update `package-lock.json` whenever `package.json` changes.
