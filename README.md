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

## Install once

If CablePhone already shows **Start browser proxy**, that version is compatible. Stop any old iproxy with Control-C and quit the old CableMac. Keep the Homebrew helper installed. CableMac launches it from /opt/homebrew/bin or /usr/local/bin.

**Mac** (macOS 13 or later) — download the CableMac-universal artifact from a successful GitHub Actions run, unzip it and the enclosed CableMac.zip, and drag CableMac.app into Applications. The universal binary is ad hoc signed, without Developer ID or notarization. If macOS blocks the download, build locally using Xcode 16 or later. For a fresh setup install dependencies once with `brew install xcodegen libusbmuxd`. Double-click **Build-Mac.command** in your checkout. It opens a new Desktop folder containing the app to drag into Applications. It builds in a temporary copy so existing Xcode signing settings stay intact.

**Phone** (iOS 16 or later) — if installing or updating, run `xcodegen generate` and `open CableLab.xcodeproj` in the checkout. Regeneration resets local Xcode settings. Under CablePhone → Signing & Capabilities choose automatic signing, your team and a unique bundle identifier. Trust the Mac, enable Developer Mode and run the CablePhone scheme on the physical phone. Open it from the Home Screen after installation. Development signing expires and can require reinstallation.

## Daily use

1. Connect one trusted iPhone with a USB data cable. Keep Personal Hotspot off. In CablePhone tap **Start browser proxy** and leave the app visible. The updated app keeps the screen awake while sharing.
2. Open **CableMac** from Applications. It starts both USB port forwards automatically. Enter the eight digits shown on the phone and press Return to connect.
3. Click **Open Chrome** to open example.com in a separate browser profile. It keeps its own history in ~/Library/Application Support/CableLab-Chrome. Your normal browser and system proxy settings stay unchanged. Alternatively configure Firefox manually with HTTP proxy 127.0.0.1 port 8888 and enable its HTTPS option.
4. Minimize CableMac to keep browsing. **Disconnect** stops the browser listener. Closing the window quits CableMac and stops its helper. Stop sharing on the phone when done. Backgrounding CablePhone stops its proxy and the next session needs a fresh code. Restore any manually changed Firefox settings.

**Troubleshooting** — if the helper exits, stop any previous iproxy on ports 23456 and 23457 and click Retry. If pairing fails, check the phone screen, code and cable. Diagnostics use port 23456 independently from browser traffic on port 23457. The local browser listener needs port 8888. Test a request from the Mac with the following command.

```sh
curl --noproxy '' -i -x http://127.0.0.1:8888 https://example.com/
```

### Browser protocol and limits

Each browser TCP connection uses its own iproxy stream. CableMac sends the eight ASCII digits, waits for one acknowledgment byte (0x01), then relays browser bytes. CablePhone resolves hostnames and connects directly to a checked address. It rejects IP literals, .local names and common private, loopback, link-local and special address ranges. Networks using synthesized NAT64 addresses may be incompatible. DNS and connection attempts already underway can finish after stop, but no new stream is admitted.

HTTPS uses HTTP CONNECT to port 443. The browser verifies the website certificate. No CA installation or TLS interception is needed. Plain HTTP only supports absolute-form GET and HEAD to port 80, one request per connection, without a request body. Headers are capped at 32 KiB. There are up to 32 simultaneous streams per side, with bounded reads, blocking sends for backpressure and a 90-second idle timeout. No UDP, QUIC, VPN, system routing or support for non-proxy-aware apps. Browser background services may use other network paths.

Use trusted devices only. The code is a basic session check sent in clear over the bridge. Any local Mac process can use the listening browser proxy while enabled. A port restriction cannot prove that all tunneled traffic is HTTPS. Plain HTTP is unencrypted. Keep the listeners on loopback. Enable only where your plan and network policy allow sharing.

## Acceptance checks

* With Wi-Fi and cellular off on the phone, confirm heartbeats, latency and throughput still work. Unplug mid-test. Expect disconnect and the pending test to stop. Reconnect, unlock and expect a fresh handshake. Click Retry if the helper itself exited. The apps retry automatically while running.
* Enable a permitted phone network, leave Hotspot off and fetch. Expect an HTTP status and body or a visible fetch error. Repeat offline to verify that a fetch failure leaves the channel usable. The phone uses ephemeral URLSession with a 15-second resource deadline, a fixed HTTPS destination, no redirects and a capped response. It follows the phone's current network selection.
* For persistent handshake failures check trust, cable, device selection, foreground state, port conflicts and helper status. Record OS and helper versions. A successful Mac TCP connect alone proves only that a local process accepted it. Simulator tests cannot establish USB feasibility.

## Protocol and measurements

Sources/Wire separates the ByteStream interface, TCP adapter and frame codec. Apps/Session.swift owns session state and Apps/Fetch.swift handles the resource. Each frame has magic bytes 43 4c (hex), version 1, one kind byte and a big-endian UInt32 payload length followed by 0–524288 bytes. Kind values 1–9 are hello, welcome, ping, pong, echo, echoed, fetch, response and failure. Only echo pairs and UTF-8 fetch results carry payloads. The Mac initiates each exchange. The stream carries data both ways with no unsolicited commands.

One outstanding exchange and awaited send completion bound queued work. Exact reads tolerate fragmentation. Invalid headers, oversized lengths, truncation and unexpected message kinds end the session. A watchdog cancels stalled connections after 6 seconds during handshake, 10 seconds per benchmark round or 25 seconds during ordinary exchanges. The Mac retries every two seconds. Interrupted jobs are discarded to avoid replay.

Latency averages 50 empty round trips using monotonic uptime. Throughput reports aggregate application payload for 128 verified 256 KiB echoes, 32 MiB in each direction. Stop-and-wait, scheduling, copying, verification and bridge overhead affect results. These measurements cannot establish raw USB bandwidth.

## Scope and verification

Loopback limits exposure but other local software may connect. The handshake checks protocol compatibility only. The diagnostic channel has no application authentication or encryption. Use trusted devices with non-sensitive test data. iOS may suspend background apps. This build has no background mode, packet routing, system-wide internet sharing or packet capture. Carrier tethering rules, roaming charges and data limits may still apply to relayed traffic. Check the plan and obtain permission before using cellular data. Use Wi-Fi for the fetch if uncertain.

The GitHub Actions workflow runs Swift tests including a macOS Network.framework loopback exchange and builds both schemes unsigned. Push the extracted contents including .github at repository root to enable it. CI cannot test pairing or USB. The portable proxy tests use local sockets with an injected test destination. Physical USB and carrier-network acceptance checks remain pending.
