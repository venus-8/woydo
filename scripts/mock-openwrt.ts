#!/usr/bin/env bun
/** Hermetic ubus JSON-RPC endpoint for local app integration and UI runs. */

import { join } from "node:path";
import { readFileSync } from "node:fs";

const root = new URL("../woydo/Resources/Fixtures/", import.meta.url).pathname;
const sessionID = "0123456789abcdef0123456789abcdef";
const credentials = { username: "root", password: "synthetic" };
const sessions = new Set<string>();
const counts = new Map<string, number>();
let bindings: Record<string, unknown>[];
let tunnels: Record<string, unknown>[];

function resetState(): void {
  bindings = fixture("woydo.bindings.SYNTHETIC").bindings as Record<string, unknown>[];
  tunnels = fixture("woydo.tunnels.SYNTHETIC").tunnels as Record<string, unknown>[];
  sessions.clear();
  counts.clear();
}

resetState();

function fixture(name: string): any {
  return JSON.parse(readFileSync(join(root, `${name}.json`), "utf8"));
}

function envelope(id: unknown, payload: unknown, status = 0): Response {
  return Response.json({ jsonrpc: "2.0", id, result: [status, payload] });
}

function rpcError(id: unknown, code: number, message: string): Response {
  return Response.json({ jsonrpc: "2.0", id, error: { code, message } });
}

function requireArgs(args: Record<string, unknown>, fields: string[]) {
  if (fields.some((field) => typeof args[field] !== "string")) {
    throw new Error(`expected string arguments: ${fields.join(", ")}`);
  }
}

const staticFixtures: Record<string, string> = {
  "system.board": "system.board",
  "system.info": "system.info",
  "network.interface.dump": "network.interface.dump",
  "luci-rpc.getHostHints": "luci-rpc.getHostHints",
  "luci-rpc.getDHCPLeases": "luci-rpc.getDHCPLeases",
  "luci-rpc.getWirelessDevices": "luci-rpc.getWirelessDevices",
  "luci-rpc.getNetworkDevices": "luci-rpc.getNetworkDevices",
  "iwinfo.info": "iwinfo.info",
  "iwinfo.assoclist": "iwinfo.assoclist",
  "luci.getMountPoints": "luci.getMountPoints.SYNTHETIC",
  "network.device.status": "network.device.status.SYNTHETIC",
  "woydo.policies": "woydo.policies.SYNTHETIC",
  "woydo.stats": "woydo.stats",
  "woydo.conn_top": "woydo.conn_top.SYNTHETIC",
  "woydo.storage": "woydo.storage.SYNTHETIC",
  "woydo.tunnel_config": "woydo.tunnel_config.SYNTHETIC",
  "woydo.circle6": "woydo.circle6.SYNTHETIC",
  "woydo.wifi_inventory": "woydo.wifi_inventory.SYNTHETIC",
};

async function handle(request: Request): Promise<Response> {
  const url = new URL(request.url);
  if (url.pathname === "/__mock__/reset") {
    if (request.method !== "POST") return new Response("POST required", { status: 405 });
    resetState();
    return Response.json({ ok: true });
  }
  if (url.pathname === "/__mock__/health") return Response.json({ ok: true });
  if (url.pathname === "/__mock__/calls") return Response.json(Object.fromEntries(counts));
  if (url.pathname !== "/ubus") return new Response("not found", { status: 404 });
  if (request.method !== "POST") return new Response("POST required", { status: 405 });

  let rpc: any;
  try { rpc = await request.json(); } catch { return rpcError(null, -32700, "Parse error"); }
  const id = rpc?.id;
  const params = rpc?.params;
  if (rpc?.jsonrpc !== "2.0" || rpc?.method !== "call" || !Array.isArray(params) || params.length !== 4) {
    return rpcError(id, -32600, "Invalid Request");
  }
  const [session, object, method, rawArgs] = params;
  if (typeof object !== "string" || typeof method !== "string" || !rawArgs || typeof rawArgs !== "object" || Array.isArray(rawArgs)) {
    return rpcError(id, -32600, "Invalid params");
  }
  const args = rawArgs as Record<string, unknown>;
  const call = `${object}.${method}`;
  counts.set(call, (counts.get(call) ?? 0) + 1);

  if (call === "session.login") {
    requireArgs(args, ["username", "password"]);
    if (args.username !== credentials.username || args.password !== credentials.password) return envelope(id, {}, 6);
    sessions.add(sessionID);
    return envelope(id, fixture("jsonrpc.session.login.success.SYNTHETIC").result[1]);
  }
  if (typeof session !== "string" || !sessions.has(session)) return rpcError(id, -32002, "Access denied");

  if (call === "file.read") {
    requireArgs(args, ["path"]);
    const files: Record<string, string> = {
      // DemoTransport wraps the contents in file.read.json's { data: ... } payload.
      "/etc/policy-macs": "file.read",
      "/proc/sys/net/netfilter/nf_conntrack_count": "file.read.conntrack-count.SYNTHETIC",
      "/proc/sys/net/netfilter/nf_conntrack_max": "file.read.conntrack-max.SYNTHETIC",
    };
    const name = files[args.path as string];
    return name ? envelope(id, fixture(name)) : rpcError(id, -32002, "Access denied");
  }
  if (call === "iwinfo.assoclist" && args.device !== "phy0.1-ap0") {
    return envelope(id, { results: [] });
  }
  if (call === "woydo.bindings") return envelope(id, { ok: true, bindings });
  if (call === "woydo.tunnels") return envelope(id, { ok: true, tunnels });
  if (call === "woydo.backup") {
    // Deliberately synthetic config bytes, suitable only for local UI export flows.
    const archive = "# synthetic Woydo integration backup\n";
    return envelope(id, { ok: true, size: Buffer.byteLength(archive), archive_base64: Buffer.from(archive).toString("base64") });
  }
  if (call === "woydo.bind") {
    requireArgs(args, ["mac", "policy"]);
    const known = ["nbg1", "ruhel", "nl", "ultra", "iproxy", "none"];
    if (!known.includes(args.policy as string)) return envelope(id, { ok: false, error: "unknown_policy", message: `policy must be one of: ${known.join(" ")}` });
    const old = bindings.find((item) => item.mac === args.mac)?.policy ?? "none";
    bindings = bindings.filter((item) => item.mac !== args.mac);
    if (args.policy !== "none") bindings.push({ mac: args.mac, policy: args.policy, name: args.name ?? "-" });
    return envelope(id, { ok: true, mac: args.mac, policy: args.policy, previous: old, kicked: [], output: `${args.mac} -> ${args.policy}` });
  }
  if (call === "woydo.tunnel_set") {
    requireArgs(args, ["id", "state"]);
    if (!["up", "down"].includes(args.state as string)) return envelope(id, { ok: false, error: "invalid_state", message: "state must be up or down" });
    const tunnel = tunnels.find((item) => item.id === args.id);
    if (!tunnel) return envelope(id, { ok: false, error: "unknown_tunnel", message: "unknown tunnel id" });
    tunnel.running = args.state === "up";
    tunnel.netifd_up = args.state === "up";
    return envelope(id, { ok: true, id: args.id, state: args.state, running: args.state === "up" });
  }
  const fixtureName = staticFixtures[call];
  if (fixtureName) {
    if (call === "woydo.stats") {
      const count = counts.get(call) ?? 1;
      return envelope(id, fixture(count === 1 ? "woydo.stats.1.SYNTHETIC" : "woydo.stats.2.SYNTHETIC"));
    }
    return envelope(id, fixture(fixtureName));
  }
  return rpcError(id, -32000, "Object not found");
}

const portArg = Bun.argv.find((arg) => arg.startsWith("--port="))?.slice("--port=".length)
  ?? (Bun.argv.includes("--port") ? Bun.argv[Bun.argv.indexOf("--port") + 1] : "0");
const port = Number(portArg);
if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error("--port must be 0..65535");

function option(name: string): string | undefined {
  const equals = Bun.argv.find((arg) => arg.startsWith(`--${name}=`));
  if (equals) return equals.slice(name.length + 3);
  const index = Bun.argv.indexOf(`--${name}`);
  return index < 0 ? undefined : Bun.argv[index + 1];
}

const certPath = option("tls-cert");
const keyPath = option("tls-key");
if (Boolean(certPath) !== Boolean(keyPath)) throw new Error("--tls-cert and --tls-key must be provided together");
const tls = certPath && keyPath
  ? { cert: readFileSync(certPath, "utf8"), key: readFileSync(keyPath, "utf8") }
  : undefined;

const server = Bun.serve({ hostname: "127.0.0.1", port, fetch: handle, ...(tls ? { tls } : {}) });
console.log(JSON.stringify({ type: "READY", url: server.url.toString(), pid: process.pid, credentials }));
for (const signal of ["SIGINT", "SIGTERM"] as const) {
  process.once(signal, () => { server.stop(true); process.exit(0); });
}
