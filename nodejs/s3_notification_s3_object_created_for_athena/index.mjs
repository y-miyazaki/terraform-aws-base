import { S3, CopyObjectCommand, DeleteObjectCommand } from "@aws-sdk/client-s3";
const s3 = new S3({ apiVersion: "2006-03-01" });

// prefix to copy partitioned data to w/o leading but w/ trailing slash
const targetKeyPrefix = process.env.TARGET_KEY_PREFIX;

// regex for filenames by Amazon CloudFront access logs. Groups:
// - 1. year
// - 2. month
// - 3. day
// - 4. hour
const datePattern = "[^\\d](\\d{4})-(\\d{2})-(\\d{2})-(\\d{2})[^\\d]";
const filenamePattern = "[^/]+$";

// Moves every notified object to <keyPrefix>YYYY/MM/DD/<filename>. Exported (with the client and prefix injected) for tests.
// A failed copy or delete is reported to the caller by throwing after all records are processed, so that the asynchronous
// invocation is retried instead of silently leaving the object un-partitioned (or present at both keys).
export const moveObjects = async (event, client, keyPrefix) => {
    const moves = event.Records.map(async (record) => {
        const bucket = record.s3.bucket.name;
        // S3 event notification keys are URL-encoded (spaces become "+"), so decode them before using them as object keys.
        const sourceKey = decodeURIComponent(
            record.s3.object.key.replace(/\+/g, " "),
        );

        const sourceRegex = new RegExp(datePattern, "g");
        const match = sourceRegex.exec(sourceKey);
        if (!match) {
            console.log(
                `Object key ${sourceKey} does not look like an access log file, so it will not be moved.`,
            );
            return;
        }
        const [, year, month, day] = match;

        const filenameRegex = new RegExp(filenamePattern, "g");
        const filename = filenameRegex.exec(sourceKey)[0];

        const targetKey = `${keyPrefix}${year}/${month}/${day}/${filename}`;

        // The partitioned prefix is also notified (the S3 notification prefix covers it): an object that already sits at its target key is
        // not moved. Copying it onto itself would fail, or, on a versioned bucket, succeed and be followed by the delete below.
        if (sourceKey === targetKey) {
            console.log(
                `Object key ${sourceKey} is already partitioned, so it will not be moved.`,
            );
            return;
        }

        const copyObjectCommand = new CopyObjectCommand({
            CopySource: `${bucket}/${sourceKey.split("/").map(encodeURIComponent).join("/")}`,
            Bucket: bucket,
            Key: targetKey,
        });

        try {
            await client.send(copyObjectCommand);
        } catch (err) {
            // A retried invocation finds the source already moved by the previous attempt: nothing left to do.
            if (err?.name === "NoSuchKey") {
                console.log(
                    `Object ${bucket}/${sourceKey} no longer exists, so it was already moved.`,
                );
                return;
            }
            throw new Error(`Error copying ${bucket}/${sourceKey}: ${err}`);
        }

        const deleteObjectCommand = new DeleteObjectCommand({
            Bucket: bucket,
            Key: sourceKey,
        });

        try {
            await client.send(deleteObjectCommand);
        } catch (err) {
            throw new Error(`Error deleting ${bucket}/${sourceKey}: ${err}`);
        }
    });

    const results = await Promise.allSettled(moves);
    const failures = results.filter((r) => r.status === "rejected");
    failures.forEach((r) => console.error(r.reason.message));
    if (failures.length > 0) {
        throw new Error(
            `${failures.length} of ${results.length} objects could not be moved.`,
        );
    }
};

export const handler = async (event) => moveObjects(event, s3, targetKeyPrefix);
