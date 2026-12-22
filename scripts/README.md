# Local OpenWrt mock

This Bun service provides a small synthetic ubus JSON-RPC endpoint for local app integration and UI runs. It listens only on `127.0.0.1`; it does not connect to a router or any other host.

From the project root, start it with:

```sh
bun scripts/mock-openwrt.ts --port 0
```

Port `0` asks the operating system for an available ephemeral port. The service prints one JSON line when ready:

```json
{"type":"READY","url":"http://127.0.0.1:54321/","pid":12345,"credentials":{"username":"root","password":"synthetic"}}
```

For local HTTPS, provide both a certificate and private key with `--tls-cert <path> --tls-key <path>` (the `--flag=value` form also works). The READY URL then uses `https://`; the listener remains bound to `127.0.0.1`. Test harnesses should generate disposable test material and explicitly trust its certificate. Do not use production or router certificates. The default HTTP mode does not require either option.

Use the printed `url` as the base address and append `ubus` for JSON-RPC calls. The credentials shown in `READY` are fixed synthetic test values. Stop the foreground process with Ctrl-C (SIGINT); it also handles SIGTERM and closes its listener.

The mock accepts ubus `call` requests at `POST /ubus`. Login uses the credentials from `READY` and returns the synthetic session from the login fixture. Calls made before login, or with an unknown session, are rejected. `GET /__mock__/health` returns `{"ok":true}`; `GET /__mock__/calls` returns counts by object and method.

`POST /__mock__/reset` restores the initial bindings and tunnel fixtures, clears all authenticated sessions and resets call counters. It returns `{"ok":true}`. Other methods at this path return HTTP 405. Log in again after reset before making ubus calls.

It serves the mapped system, network, wireless and Woydo methods implemented in `mock-openwrt.ts`, plus the supported `file.read` paths. Bindings and tunnel state can be changed through the Woydo methods. Backup returns a small synthetic text archive, not a router configuration. Unknown methods return a JSON-RPC error.

Fixtures are read from `woydo/Resources/Fixtures/`, relative to the project root. They contain synthetic or sample data and are not a complete OpenWrt implementation. In particular, this service is for deterministic local app flows, not validating behavior against a physical router.

Run the protocol contract tests from the project root with:

```sh
bun test scripts/mock-openwrt.test.ts
```

The test file starts its own mock process on an ephemeral port and terminates that process after the tests. It checks login and session rejection, fixture reads, binding and tunnel mutations, reset behavior, and backup decoding.
