import { strict as assert } from "node:assert";
import { test } from "node:test";
import { moveObjects } from "../index.mjs";

const prefix = "Logs/CloudFront/";
const event = (...keys) => ({
    Records: keys.map((key) => ({
        s3: { bucket: { name: "bucket" }, object: { key } },
    })),
});
const recordingClient = (fail = () => undefined) => {
    const calls = [];
    return {
        calls,
        send: async (command) => {
            const name = command.constructor.name;
            calls.push({ name, input: command.input });
            const err = fail(name, command.input);
            if (err) throw err;
            return {};
        },
    };
};
const noisy = async (fn) => {
    const log = console.log;
    const error = console.error;
    console.log = console.error = () => {};
    try {
        return await fn();
    } finally {
        console.log = log;
        console.error = error;
    }
};

test("moves an access log to the date partition (copy then delete)", async () => {
    const client = recordingClient();
    await noisy(() =>
        moveObjects(
            event("Logs/CloudFront/E1ABC.2023-05-08-12.a1b2.gz"),
            client,
            prefix,
        ),
    );
    assert.deepEqual(
        client.calls.map((c) => [c.name, c.input.Key]),
        [
            [
                "CopyObjectCommand",
                "Logs/CloudFront/2023/05/08/E1ABC.2023-05-08-12.a1b2.gz",
            ],
            [
                "DeleteObjectCommand",
                "Logs/CloudFront/E1ABC.2023-05-08-12.a1b2.gz",
            ],
        ],
    );
});

test("decodes '+' and percent-encoding of the notified key", async () => {
    const client = recordingClient();
    await noisy(() =>
        moveObjects(
            event("Logs/CloudFront/a+b%2B.2023-05-08-12.gz"),
            client,
            prefix,
        ),
    );
    assert.equal(
        client.calls[0].input.Key,
        "Logs/CloudFront/2023/05/08/a b+.2023-05-08-12.gz",
    );
});

test("skips keys without a date and keys that are already partitioned", async () => {
    const client = recordingClient();
    await noisy(() =>
        moveObjects(
            event(
                "Logs/CloudFront/readme.gz",
                "Logs/CloudFront/2023/05/08/E1ABC.2023-05-08-12.a1b2.gz",
            ),
            client,
            prefix,
        ),
    );
    assert.equal(client.calls.length, 0);
});

test("an empty event does nothing", async () => {
    const client = recordingClient();
    await moveObjects({ Records: [] }, client, prefix);
    assert.equal(client.calls.length, 0);
});

test("a failed copy throws and does not delete the source", async () => {
    const client = recordingClient((name) =>
        name === "CopyObjectCommand" ? new Error("boom") : undefined,
    );
    await assert.rejects(
        noisy(() =>
            moveObjects(
                event("Logs/CloudFront/E.2023-05-08-12.gz"),
                client,
                prefix,
            ),
        ),
        /1 of 1 objects could not be moved/,
    );
    assert.deepEqual(
        client.calls.map((c) => c.name),
        ["CopyObjectCommand"],
    );
});

test("a failed delete throws", async () => {
    const client = recordingClient((name) =>
        name === "DeleteObjectCommand" ? new Error("denied") : undefined,
    );
    await assert.rejects(
        noisy(() =>
            moveObjects(
                event("Logs/CloudFront/E.2023-05-08-12.gz"),
                client,
                prefix,
            ),
        ),
        /could not be moved/,
    );
});

test("NoSuchKey on copy means the object was already moved (no throw, no delete)", async () => {
    const client = recordingClient((name) =>
        name === "CopyObjectCommand"
            ? Object.assign(new Error("gone"), { name: "NoSuchKey" })
            : undefined,
    );
    await noisy(() =>
        moveObjects(
            event("Logs/CloudFront/E.2023-05-08-12.gz"),
            client,
            prefix,
        ),
    );
    assert.deepEqual(
        client.calls.map((c) => c.name),
        ["CopyObjectCommand"],
    );
});

test("one failing record does not stop the others", async () => {
    const client = recordingClient((name, input) =>
        name === "CopyObjectCommand" && input.CopySource.includes("bad")
            ? new Error("x")
            : undefined,
    );
    await assert.rejects(
        noisy(() =>
            moveObjects(
                event(
                    "Logs/CloudFront/bad.2023-05-08-12.gz",
                    "Logs/CloudFront/ok.2023-05-08-12.gz",
                ),
                client,
                prefix,
            ),
        ),
        /1 of 2/,
    );
    assert.ok(
        client.calls.some(
            (c) =>
                c.name === "DeleteObjectCommand" && c.input.Key.includes("ok."),
        ),
    );
});
