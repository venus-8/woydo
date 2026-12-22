import { afterAll, beforeAll, describe, expect, test, setDefaultTimeout } from "bun:test";
import { mkdtempSync, readFileSync, rmSync, chmodSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

setDefaultTimeout(20_000);

type RPCReply = {
  jsonrpc?: string;
  id?: number;
  result?: [number, Record<string, any>];
  error?: { code: number; message: string };
};

let server: ReturnType<typeof Bun.spawn>;
let baseURL: string;
let session: string;
let nextID = 1;

async function rpc(object: string, method: string, args: Record<string, unknown> = {}, token = session): Promise<RPCReply> {
  const id = nextID++;
  const response = await fetch(new URL("ubus", baseURL), {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id, method: "call", params: [token, object, method, args] }),
  });
  expect(response.status).toBe(200);
  const body = await response.json() as RPCReply;
  expect(body.jsonrpc).toBe("2.0");
  expect(body.id).toBe(id);
  return body;
}

beforeAll(async () => {
  const script = new URL("./mock-openwrt.ts", import.meta.url).pathname;
  server = Bun.spawn(["bun", script, "--port", "0"], { stdout: "pipe", stderr: "pipe" });
  const reader = server.stdout.getReader();
  let line = "";
  while (!line.includes("\n")) {
    const { value, done } = await reader.read();
    if (done) throw new Error("mock server exited before READY");
    line += new TextDecoder().decode(value);
  }
  const ready = JSON.parse(line.slice(0, line.indexOf("\n"))) as { type: string; url: string; pid: number };
  expect(ready.type).toBe("READY");
  expect(ready.pid).toBe(server.pid);
  baseURL = ready.url;
  const health = await fetch(new URL("__mock__/health", baseURL)).then((response) => response.json());
  expect(health).toEqual({ ok: true });
}, 20_000);

afterAll(async () => {
  if (!server) return;
  server.kill("SIGTERM");
  await server.exited;
});

describe("OpenWrt mock JSON-RPC contract", () => {
  test("rejects a known session before login, then accepts synthetic credentials", async () => {
    const denied = await rpc("system", "board", {}, "0123456789abcdef0123456789abcdef");
    expect(denied.error?.code).toBe(-32002);

    const badLogin = await rpc("session", "login", { username: "root", password: "wrong" }, "0".repeat(32));
    expect(badLogin.result?.[0]).toBe(6);

    const login = await rpc("session", "login", { username: "root", password: "synthetic" }, "0".repeat(32));
    expect(login.result?.[0]).toBe(0);
    session = login.result?.[1].ubus_rpc_session;
    expect(session).toBe("0123456789abcdef0123456789abcdef");
  });

  test("serves mapped read fixtures and the policy file payload", async () => {
    const reads: [string, string, Record<string, unknown>][] = [
      ["system", "board", {}], ["system", "info", {}], ["network", "interface.dump", {}],
      ["luci-rpc", "getHostHints", {}], ["luci-rpc", "getDHCPLeases", {}],
      ["luci-rpc", "getWirelessDevices", {}], ["luci-rpc", "getNetworkDevices", {}],
      ["iwinfo", "info", {}], ["iwinfo", "assoclist", { device: "phy0.1-ap0" }],
      ["luci", "getMountPoints", {}], ["network.device", "status", {}],
      ["woydo", "policies", {}], ["woydo", "stats", {}], ["woydo", "conn_top", {}],
      ["woydo", "storage", {}], ["woydo", "tunnel_config", {}], ["woydo", "circle6", {}],
    ];
    for (const [object, method, args] of reads) {
      const reply = await rpc(object, method, args);
      expect(reply.result?.[0]).toBe(0);
    }

    const file = await rpc("file", "read", { path: "/etc/policy-macs" });
    expect(file.result?.[1].data).toContain("02:00:00:00:00:05 exit-a phone-2");
    expect((await rpc("file", "read", { path: "/proc/sys/net/netfilter/nf_conntrack_count" })).result?.[0]).toBe(0);
    expect((await rpc("file", "read", { path: "/proc/sys/net/netfilter/nf_conntrack_max" })).result?.[0]).toBe(0);
    expect((await rpc("file", "read", { path: "/etc/shadow" })).error?.code).toBe(-32002);
  });

  test("mutates bindings and tunnel state", async () => {
    const mac = "02:00:00:00:00:77";
    const bound = await rpc("woydo", "bind", { mac, policy: "nl", name: "test-device" });
    expect(bound.result?.[1]).toMatchObject({ ok: true, mac, policy: "nl", previous: "none" });
    expect((await rpc("woydo", "bindings")).result?.[1].bindings).toContainEqual({ mac, policy: "nl", name: "test-device" });
    expect((await rpc("woydo", "bind", { mac, policy: "invalid" })).result?.[1].error).toBe("unknown_policy");
    expect((await rpc("woydo", "bind", { mac, policy: "none" })).result?.[1].ok).toBe(true);
    expect((await rpc("woydo", "bindings")).result?.[1].bindings.some((item: any) => item.mac === mac)).toBe(false);

    const tunnelID = "nbg1";
    expect((await rpc("woydo", "tunnel_set", { id: tunnelID, state: "down" })).result?.[1]).toMatchObject({ ok: true, running: false });
    expect((await rpc("woydo", "tunnels")).result?.[1].tunnels.find((item: any) => item.id === tunnelID).running).toBe(false);
    expect((await rpc("woydo", "tunnel_set", { id: tunnelID, state: "up" })).result?.[1].running).toBe(true);
    expect((await rpc("woydo", "tunnel_set", { id: "missing", state: "up" })).result?.[1].error).toBe("unknown_tunnel");
  });

  test("POST reset restores fixtures and clears sessions and diagnostics", async () => {
    const pristineBindings = (await rpc("woydo", "bindings")).result?.[1].bindings;
    const pristineTunnels = (await rpc("woydo", "tunnels")).result?.[1].tunnels;
    const mac = "02:00:00:00:00:78";
    await rpc("woydo", "bind", { mac, policy: "nl", name: "reset-check" });
    await rpc("woydo", "tunnel_set", { id: "nbg1", state: "down" });

    const rejectedMutation = await fetch(new URL("__mock__/reset", baseURL), { method: "GET" });
    expect(rejectedMutation.status).toBe(405);
    expect((await rpc("woydo", "bindings")).result?.[1].bindings).toContainEqual({ mac, policy: "nl", name: "reset-check" });

    const reset = await fetch(new URL("__mock__/reset", baseURL), { method: "POST" });
    expect(reset.status).toBe(200);
    expect(await reset.json()).toEqual({ ok: true });
    expect(await fetch(new URL("__mock__/calls", baseURL)).then((response) => response.json())).toEqual({});
    expect((await rpc("woydo", "bindings")).error?.code).toBe(-32002);

    const login = await rpc("session", "login", { username: "root", password: "synthetic" }, "0".repeat(32));
    expect(login.result?.[0]).toBe(0);
    session = login.result?.[1].ubus_rpc_session;
    expect((await rpc("woydo", "bindings")).result?.[1].bindings).toEqual(pristineBindings);
    expect((await rpc("woydo", "tunnels")).result?.[1].tunnels).toEqual(pristineTunnels);
  });

  test("returns a decodable synthetic backup and rejects unknown sessions", async () => {
    const backup = await rpc("woydo", "backup");
    const result = backup.result?.[1];
    const archive = Buffer.from(result.archive_base64, "base64");
    expect(result.ok).toBe(true);
    expect(archive.byteLength).toBe(result.size);
    expect(archive.toString("utf8")).toContain("synthetic Woydo integration backup");
    expect((await rpc("woydo", "policies", {}, "not-a-session")).error?.code).toBe(-32002);
  });
});

describe("optional HTTPS listener", () => {
  test("rejects default trust and serves fixtures when the synthetic CA is trusted", async () => {
    const directory = mkdtempSync(join(tmpdir(), "woydo-openwrt-tls-"));
    const certPath = join(directory, "cert.pem");
    const keyPath = join(directory, "key.pem");
    let tlsServer: ReturnType<typeof Bun.spawn> | undefined;
    try {
      const generated = Bun.spawnSync([
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-sha256",
        "-keyout", keyPath, "-out", certPath, "-days", "1", "-subj", "/CN=127.0.0.1",
        "-addext", "subjectAltName=IP:127.0.0.1",
      ]);
      expect(generated.exitCode).toBe(0);
      chmodSync(keyPath, 0o600);
      tlsServer = Bun.spawn([
        "bun", new URL("./mock-openwrt.ts", import.meta.url).pathname,
        "--port", "0", "--tls-cert", certPath, "--tls-key", keyPath,
      ], { stdout: "pipe", stderr: "pipe" });
      const reader = tlsServer.stdout.getReader();
      let line = "";
      while (!line.includes("\n")) {
        const { value, done } = await reader.read();
        if (done) throw new Error("HTTPS mock exited before READY");
        line += new TextDecoder().decode(value);
      }
      const ready = JSON.parse(line.slice(0, line.indexOf("\n"))) as { type: string; url: string; pid: number };
      expect(ready.type).toBe("READY");
      expect(ready.pid).toBe(tlsServer.pid);
      expect(ready.url.startsWith("https://127.0.0.1:")).toBe(true);
      await expect(fetch(new URL("__mock__/health", ready.url))).rejects.toThrow();

      const ca = readFileSync(certPath, "utf8");
      const health = await fetch(new URL("__mock__/health", ready.url), { tls: { ca } });
      expect(await health.json()).toEqual({ ok: true });
      const login = await fetch(new URL("ubus", ready.url), {
        method: "POST", headers: { "content-type": "application/json" },
        body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "call", params: ["0".repeat(32), "session", "login", { username: "root", password: "synthetic" }] }),
        tls: { ca },
      });
      expect((await login.json()).result[0]).toBe(0);
    } finally {
      if (tlsServer) { tlsServer.kill("SIGTERM"); await tlsServer.exited; }
      rmSync(directory, { recursive: true, force: true });
    }
  }, 20_000);
});
