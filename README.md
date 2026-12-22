# Woydo

Woydo is a native iPhone app for managing OpenWrt routers, including from an
IPv6-only network. Policy-based routing assignments and tunnel controls require
a compatible Woydo control API on the router.

## Build

Requirements: macOS with Xcode supporting iOS 27, the iOS simulator runtime,
and XcodeGen.

From the project root:

```sh
cd woydo
xcodegen generate
xcodebuild -project woydo.xcodeproj -scheme woydo \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The generated project and version configuration are local build artifacts.
Without Git history or tags, version generation uses fallback values suitable
for local builds, not App Store releases. For a device build or archive, set
your own signing team and bundle identifier in Xcode or pass an xcconfig file
to `xcodebuild` using `-xcconfig`.

## Tests

With an installed iOS 27 simulator, run the Core test plan using its simulator
name and installed OS version:

```sh
cd woydo
xcodegen generate
xcodebuild -project woydo.xcodeproj -scheme woydo -testPlan Core \
  -destination 'platform=iOS Simulator,name=iPhone 17e,OS=27.2' test
```

The synthetic OpenWrt mock and its contract tests require Bun:

```sh
bun test scripts/mock-openwrt.test.ts
```

See [the mock documentation](scripts/README.md) for running it locally.

### UI tests

The `SimulatorOnly` plan runs the UI tests. Some of them talk to the mock over
HTTP and HTTPS, so start both listeners first, with a disposable self-signed
certificate for `127.0.0.1`, and pass their addresses and the certificate's
SHA-256 fingerprint to the test runner. `xcodebuild` hands every
`TEST_RUNNER_*` variable to the tests without that prefix.

From the project root:

```sh
certs=$(mktemp -d)
openssl req -x509 -newkey rsa:2048 -nodes -days 1 \
  -keyout "$certs/key.pem" -out "$certs/cert.pem" \
  -subj /CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1

bun scripts/mock-openwrt.ts --port 8080 &
http_mock=$!
bun scripts/mock-openwrt.ts --port 8443 \
  --tls-cert "$certs/cert.pem" --tls-key "$certs/key.pem" &
https_mock=$!

export TEST_RUNNER_WOYDO_MOCK_URL=http://127.0.0.1:8080/
export TEST_RUNNER_WOYDO_MOCK_HTTPS_URL=https://127.0.0.1:8443/
export TEST_RUNNER_WOYDO_MOCK_HTTPS_FINGERPRINT=$(openssl x509 \
  -in "$certs/cert.pem" -noout -fingerprint -sha256 | cut -d= -f2)

cd woydo
xcodegen generate
xcodebuild -project woydo.xcodeproj -scheme woydo -testPlan SimulatorOnly \
  -testLanguage en -testRegion US -parallel-testing-enabled NO \
  -destination 'platform=iOS Simulator,name=iPhone 17e,OS=27.2' test
cd ..

kill "$http_mock" "$https_mock"
rm -r "$certs"
```

If port 8080 or 8443 is taken, choose another one and change the matching URL.

## License

MITNC-1.0; see [LICENSE](LICENSE). Bundled fonts have their own OFL license notices
in `woydo/Resources/Fonts/`.
