import { readFile } from "node:fs/promises";
import { moveObjects } from "./index.mjs";

// Runs the real handler logic against the sample event with a mock S3 client (no AWS call is made).
const event = JSON.parse(
    await readFile(
        new URL("./test/valid-sample-event.json", import.meta.url),
        "utf8",
    ),
);
const client = {
    send: async (command) => {
        console.log("[Mock] %s", command.constructor.name, command.input);
        return {};
    },
};

await moveObjects(event, client, "partitioned/");
console.log("Test execution completed");
