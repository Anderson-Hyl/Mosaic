import { createConnection } from "node:net";

export const MCP_TIMEOUT_MS = 5_000;

export async function callMosaic(socketPath, name, args, { timeoutMs = MCP_TIMEOUT_MS } = {}) {
  const socket = createConnection({ path: socketPath });
  let nextID = 0;
  let buffer = "";
  const pending = new Map();
  const fail = (error) => {
    for (const waiter of pending.values()) waiter.reject(error);
    pending.clear();
  };
  socket.setEncoding("utf8");
  socket.on("error", fail);
  socket.on("close", () => fail(new Error("Mosaic connection closed.")));
  socket.on("data", (chunk) => {
    buffer += chunk;
    let end;
    while ((end = buffer.indexOf("\n")) !== -1) {
      const line = buffer.slice(0, end);
      buffer = buffer.slice(end + 1);
      if (!line.trim()) continue;
      try {
        const reply = JSON.parse(line);
        const waiter = pending.get(reply.id);
        if (!waiter) continue;
        pending.delete(reply.id);
        if (reply.error) waiter.reject(new Error(reply.error.message ?? "Mosaic request failed."));
        else waiter.resolve(reply.result);
      } catch (error) {
        fail(error);
        socket.destroy();
      }
    }
  });
  const request = (method, params) => new Promise((resolve, reject) => {
    const id = nextID++;
    pending.set(id, { resolve, reject });
    socket.write(`${JSON.stringify({ jsonrpc: "2.0", id, method, params })}\n`);
  });
  const timeout = setTimeout(() => {
    fail(new Error("Mosaic request timed out."));
    socket.destroy();
  }, timeoutMs);
  try {
    await request("initialize", {
      protocolVersion: "2025-06-18",
      capabilities: {},
      clientInfo: { name: "mosaic-codex-task", version: "1" },
    });
    socket.write(`${JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized" })}\n`);
    const result = await request("tools/call", { name, arguments: args });
    const text = result?.content?.find((part) => part.type === "text")?.text;
    if (result?.isError) throw new Error(text ?? "Mosaic refused the operation.");
    if (typeof text !== "string") throw new Error("Mosaic returned no structured result.");
    return JSON.parse(text);
  } finally {
    clearTimeout(timeout);
    socket.destroy();
  }
}
