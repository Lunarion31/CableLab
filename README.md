# CableLab

A foreground SwiftUI experiment for one Mac and one stock iPhone. Both applications use Network.framework. A separately installed Mac helper supplies the USB path.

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
   iproxy -l -s 127.0.0.1 23456:23456
   ```

   Use a current iproxy with these options (check `iproxy --help`). With multiple devices add `-u DEVICE_UDID` before the port pair. The local-only USB selection is deliberate. Do not enable network device discovery.
3. Run CableMac on My Mac using local development signing. This development target has App Sandbox off. A sandboxed client would need outgoing network access. The helper runs independently. No signing credentials are stored in the project. Regeneration overwrites Xcode changes, so persist customized settings in project.yml if needed.
4. Wait for “Connected” and increasing heartbeat counts. Try Latency, Throughput and Fetch. Stop the helper with Control-C after testing.

## Acceptance checks

* With Wi-Fi and cellular off on the phone, confirm heartbeats, latency and throughput still work. Unplug mid-test. Expect disconnect and the pending test to stop. Reconnect, unlock and expect a fresh handshake. Restart iproxy if the helper itself exited. The apps retry automatically while running.
* Enable a permitted phone network, leave Hotspot off and fetch. Expect an HTTP status and body or a visible fetch error. Repeat offline to verify that a fetch failure leaves the channel usable. The phone uses ephemeral URLSession with a 15-second resource deadline, a fixed HTTPS destination, no redirects and a capped response. It follows the phone's current network selection.
* For persistent handshake failures check trust, cable, device selection, foreground state, port conflicts and helper logs. Record OS and helper versions. A successful Mac TCP connect alone proves only that a local process accepted it. Simulator tests cannot establish USB feasibility.

## Protocol and measurements

Sources/Wire separates the ByteStream interface, TCP adapter and frame codec. Apps/Session.swift owns session state and Apps/Fetch.swift handles the resource. Each frame has magic bytes 43 4c (hex), version 1, one kind byte and a big-endian UInt32 payload length followed by 0–524288 bytes. Kind values 1–9 are hello, welcome, ping, pong, echo, echoed, fetch, response and failure. Only echo pairs and UTF-8 fetch results carry payloads. The Mac initiates each exchange. The stream carries data both ways with no unsolicited commands.

One outstanding exchange and awaited send completion bound queued work. Exact reads tolerate fragmentation. Invalid headers, oversized lengths, truncation and unexpected message kinds end the session. A watchdog cancels stalled connections after 6 seconds during handshake, 10 seconds per benchmark round or 25 seconds during ordinary exchanges. The Mac retries every two seconds. Interrupted jobs are discarded to avoid replay.

Latency averages 50 empty round trips using monotonic uptime. Throughput reports aggregate application payload for 128 verified 256 KiB echoes, 32 MiB in each direction. Stop-and-wait, scheduling, copying, verification and bridge overhead affect results. These measurements cannot establish raw USB bandwidth.

## Scope and verification

Loopback limits exposure but other local software may connect. The handshake checks protocol compatibility only. There is no application authentication or encryption. Use trusted devices with non-sensitive test data. iOS may suspend background apps. This build has no background mode, packet routing, arbitrary URL forwarding or system internet sharing. Carrier tethering rules, roaming charges and data limits may still apply to relayed traffic. Check the plan and obtain permission before using cellular data. Use Wi-Fi for the fetch if uncertain.

The GitHub Actions workflow runs Swift tests including a macOS Network.framework loopback exchange and builds both schemes unsigned. Push the extracted contents including .github at repository root to enable it. CI cannot test pairing or USB. During creation four portable XCTest cases passed on Linux and both Apple branches passed syntax parsing. Apple SDK compilation, macOS loopback and hardware acceptance checks remain pending.
