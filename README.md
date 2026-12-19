# CableLab

A foreground SwiftUI experiment for one Mac and one stock iPhone. Both applications use Network.framework for diagnostics and BSD sockets for the optional browser proxy. A separately installed Mac helper supplies the USB path.

    CableMac → 127.0.0.1:23456 → iproxy → macOS usbmuxd
                                        ↓ USB data cable
    CablePhone ← iPhone loopback TCP port 23456

## What is supported

* [External Accessory](https://developer.apple.com/documentation/externalaccessory) documents MFi accessory protocols. A normal Mac and charging cable provide no such accessory protocol. No public general-purpose USB gadget API was identified for a stock iPhone app.
* [NWListener](https://developer.apple.com/documentation/network/nwlistener) and [requiredLocalEndpoint](https://developer.apple.com/documentation/network/nwparameters/requiredlocalendpoint) provide an ordinary TCP listener bound to a specific address. Network.framework alone cannot create a USB link. Bonjour or peer-to-peer wireless networking would not demonstrate cable transport.
* [iproxy source](https://github.com/libimobiledevice/libusbmuxd/blob/master/tools/iproxy.c) documents USB selection, local bind and device port forwarding. [PeerTalk](https://github.com/rsms/peertalk) provides precedent for this approach. The host multiplexing service lacks a public Apple third-party compatibility guarantee. Neither app talks directly to its control socket. No private entitlement or jailbreak is used.

**Feasibility gate** — confirm the hello/welcome exchange on the intended physical OS pair. If usbmuxd cannot reach the phone loopback listener, this architecture is blocked there. There is no fallback to Wi-Fi, Personal Hotspot or arbitrary USB endpoints. If every layer must carry an Apple public SDK guarantee, this design does not meet that stricter condition.

## Run

Use Xcode 16 or later, macOS 13+ deployment and iOS 16+ deployment. From the extracted project root on a Mac run

```sh
brew install xcodegen libusbmuxd
swift test
xcodegen generate
open CableLab.xcodeproj
```

1. In CablePhone → Signing & Capabilities choose a development team, automatic signing and a unique bundle identifier. Use a provisioned iPhone, enable Developer Mode for development builds, unlock it and trust the Mac. Use a data-capable cable. Keep Personal Hotspot off.
2. Run CablePhone from Xcode on the physical device and keep it foregrounded. Wait for “Listening on loopback”. In a separate Terminal run the following command and leave it running.

   ```sh
   iproxy -l -s 127.0.0.1 23456:23456 23457:23457
   ```

   Use a current iproxy with these options (check `iproxy --help`). With multiple devices add `-u DEVICE_UDID` before the port pair. The local-only USB selection is deliberate. Do not enable network device discovery.
3. Run CableMac on My Mac using local development signing. This development target has App Sandbox off. A sandboxed client would need outgoing network access. The helper runs independently. No signing credentials are stored in the project. Regeneration overwrites Xcode changes, so persist customized settings in project.yml if needed.
4. Wait for “Connected” and increasing heartbeat counts. Try Latency, Throughput and Fetch. Stop the helper with Control-C after testing.

## Browse on the Mac

Update both apps together. If you already have a clone, run the commands below from its root. Before regenerating, save any custom signing settings in project.yml or reselect the team and unique phone bundle ID afterward.

```sh
git pull --ff-only
xcodegen generate
open CableLab.xcodeproj
```

1. Build and run CablePhone and CableMac as above. Stop the previous single-port iproxy with Control-C and run the two-port command above. Alternatively leave it running and start `iproxy -l -s 127.0.0.1 23457:23457` in a second terminal.
2. Tap **Start browser proxy** on the phone. Enter its eight digits on the Mac and click **Start browser proxy**. Keep the phone unlocked in the app. The benchmark status only describes port 23456. The proxy listens independently on Mac loopback port 8888 and forwards through port 23457.
3. Verify the proxy explicitly from another Mac terminal. Expect HTTP 200 and the example page.

```sh
curl --noproxy '' -i -x http://127.0.0.1:8888 https://example.com/
```

4. For a separate Chrome session, launch this from Terminal. This leaves your normal profile and macOS proxy settings alone. This separate profile stores its own browsing history.

```sh
open -na "Google Chrome" --args --user-data-dir="$HOME/Library/Application Support/CableLab-Chrome" --proxy-server="http://127.0.0.1:8888" https://example.com/
```

   Alternatively in Firefox go to Settings → General → Network Settings → Settings → Manual proxy configuration. Enter HTTP Proxy `127.0.0.1`, Port `8888` and enable “Also use this proxy for HTTPS”. Restore your previous setting when done.
5. Quit that browser session and stop both proxies. Backgrounding CablePhone stops its proxy. Restart it and re-enter the new code on the Mac. Interrupted connections are never replayed. New connections can use the bridge again after it recovers.

If curl fails, verify both proxy panels are listening, check the phone has Internet access and confirm the second iproxy mapping. A 502 may indicate a wrong code, unsupported request, blocked address or failed origin connection. For a cable test, disconnect the Mac from other networks while keeping the phone online. Unplug USB and confirm a fresh curl request fails.

### Browser protocol and limits

Each browser TCP connection uses its own iproxy stream. CableMac sends the eight ASCII digits, waits for one acknowledgment byte (0x01), then relays browser bytes. CablePhone resolves hostnames and connects directly to a checked address. It rejects IP literals, .local names and common private, loopback, link-local and special address ranges. Networks using synthesized NAT64 addresses may be incompatible. DNS and connection attempts already underway can finish after stop, but no new stream is admitted.

HTTPS uses HTTP CONNECT to port 443. The browser verifies the website certificate. No CA installation or TLS interception is needed. Plain HTTP only supports absolute-form GET and HEAD to port 80, one request per connection, without a request body. Headers are capped at 32 KiB. There are up to 32 simultaneous streams per side, with bounded reads, blocking sends for backpressure and a 90-second idle timeout. No UDP, QUIC, VPN, system routing or support for non-proxy-aware apps. Browser background services may use other network paths.

Use trusted devices only. The code is a basic session check sent in clear over the bridge. Any local Mac process can use the listening browser proxy while enabled. A port restriction cannot prove that all tunneled traffic is HTTPS. Plain HTTP is unencrypted. Keep the listeners on loopback. Enable only where your plan and network policy allow sharing.

## Acceptance checks

* With Wi-Fi and cellular off on the phone, confirm heartbeats, latency and throughput still work. Unplug mid-test. Expect disconnect and the pending test to stop. Reconnect, unlock and expect a fresh handshake. Restart iproxy if the helper itself exited. The apps retry automatically while running.
* Enable a permitted phone network, leave Hotspot off and fetch. Expect an HTTP status and body or a visible fetch error. Repeat offline to verify that a fetch failure leaves the channel usable. The phone uses ephemeral URLSession with a 15-second resource deadline, a fixed HTTPS destination, no redirects and a capped response. It follows the phone's current network selection.
* For persistent handshake failures check trust, cable, device selection, foreground state, port conflicts and helper logs. Record OS and helper versions. A successful Mac TCP connect alone proves only that a local process accepted it. Simulator tests cannot establish USB feasibility.

## Protocol and measurements

Sources/Wire separates the ByteStream interface, TCP adapter and frame codec. Apps/Session.swift owns session state and Apps/Fetch.swift handles the resource. Each frame has magic bytes 43 4c (hex), version 1, one kind byte and a big-endian UInt32 payload length followed by 0–524288 bytes. Kind values 1–9 are hello, welcome, ping, pong, echo, echoed, fetch, response and failure. Only echo pairs and UTF-8 fetch results carry payloads. The Mac initiates each exchange. The stream carries data both ways with no unsolicited commands.

One outstanding exchange and awaited send completion bound queued work. Exact reads tolerate fragmentation. Invalid headers, oversized lengths, truncation and unexpected message kinds end the session. A watchdog cancels stalled connections after 6 seconds during handshake, 10 seconds per benchmark round or 25 seconds during ordinary exchanges. The Mac retries every two seconds. Interrupted jobs are discarded to avoid replay.

Latency averages 50 empty round trips using monotonic uptime. Throughput reports aggregate application payload for 128 verified 256 KiB echoes, 32 MiB in each direction. Stop-and-wait, scheduling, copying, verification and bridge overhead affect results. These measurements cannot establish raw USB bandwidth.

## Scope and verification

Loopback limits exposure but other local software may connect. The handshake checks protocol compatibility only. The diagnostic channel has no application authentication or encryption. Use trusted devices with non-sensitive test data. iOS may suspend background apps. This build has no background mode, packet routing, system-wide internet sharing or packet capture. Carrier tethering rules, roaming charges and data limits may still apply to relayed traffic. Check the plan and obtain permission before using cellular data. Use Wi-Fi for the fetch if uncertain.

The GitHub Actions workflow runs Swift tests including a macOS Network.framework loopback exchange and builds both schemes unsigned. Push the extracted contents including .github at repository root to enable it. CI cannot test pairing or USB. The portable proxy tests use local sockets with an injected test destination. Physical USB and carrier-network acceptance checks remain pending.
