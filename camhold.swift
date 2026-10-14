// camhold: keep a UVC camera streaming at a chosen low format so that its
// digital pan/tilt/zoom is honored by every other client (Teams, Photo Booth).
//
// The Logitech C925e only applies its zoom/pan crop at stream formats of
// 1024x576 and below; at 1280x720 the crop is ignored and at 1920x1080 it is
// capped at roughly 1.2x. macOS shares one format between all clients of a
// camera, and the most recent client to set a format wins, so this tool holds
// the camera open and re-asserts its format whenever another client changes it.
//
// Every moment the format is wrong is visible to everyone in the call as the
// picture panning out to the uncropped view and back, so the format is taken
// back as soon as the drift is confirmed. Repeated attempts back off, so a
// client that keeps insisting on its own format makes the picture settle on
// the wrong size rather than strobe between the two.
//
// A menu bar item shows whether the format is currently held, switches the
// hold off and on without quitting, re-applies the pan/tilt/zoom preset on
// demand, and offers a Quit that releases the camera. Switching the hold off
// stops the capture session outright, so the camera light goes out and other
// clients have it to themselves; the application stays in the menu bar.
//
// Usage: camhold [--name C925e] [--size 1024x576] [--settle 0.02]
//                [--retry 0.2] [--start-off] [--verbose]
// Stop with Ctrl-C, or Quit from the menu bar item.

import AppKit
import AVFoundation
import Foundation

var name = "C925e"
var width: Int32 = 1024
var height: Int32 = 576
// How long an off-size stream must persist before the format is taken back.
// Measured against a real 1080p takeover, a glitch divides up as roughly
// 55 ms of this wait, 195 ms inside the activeFormat write, and 150 ms for the
// camera to deliver the first correctly sized frame — so this is the only part
// of the ~400 ms that is ours to set, and it is set as low as it can go
// without reacting to a single anomalous buffer. The log reports the split.
var settle = 0.02
// Spacing before a second attempt, doubling up to maxRetry for as long as the
// format keeps coming back wrong. In normal operation the first correction
// sticks and this never comes into play; it exists so that a client which
// keeps re-taking the format makes the picture settle on the wrong size
// rather than strobe between the two.
var retry = 0.2
let maxRetry = 2.0
var verbose = false
// Put the menu bar item up without touching the camera, for the login agent:
// the hold is then switched on from the menu when a call needs it.
var startOff = false

func log(_ s: String) {
	FileHandle.standardError.write("camhold: \(s)\n".data(using: .utf8)!)
}

func parseInterval(_ raw: String?, _ flag: String) -> Double {
	guard let raw, let value = Double(raw), value >= 0, value.isFinite else {
		FileHandle.standardError.write("camhold: \(flag) needs a non-negative number of seconds\n".data(using: .utf8)!)
		exit(1)
	}
	return value
}

var iter = CommandLine.arguments.dropFirst().makeIterator()
while let arg = iter.next() {
	switch arg {
	case "--name": name = iter.next() ?? name
	case "--size":
		let parts = (iter.next() ?? "").split(separator: "x").compactMap { Int32($0) }
		if parts.count == 2 { width = parts[0]; height = parts[1] }
	case "--settle": settle = parseInterval(iter.next(), "--settle")
	case "--retry": retry = parseInterval(iter.next(), "--retry")
	case "--start-off": startOff = true
	case "--verbose": verbose = true
	default:
		FileHandle.standardError.write("usage: camhold [--name C925e] [--size 1024x576] [--settle 0.02] [--retry 0.2] [--start-off] [--verbose]\n".data(using: .utf8)!)
		exit(1)
	}
}

// MARK: - Camera

let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .video, position: .unspecified).devices
guard let device = devices.first(where: { $0.localizedName.contains(name) }) else {
	log("no camera matching \"\(name)\" (found: \(devices.map { $0.localizedName }))")
	exit(2)
}

let access = DispatchSemaphore(value: 0)
var granted = false
AVCaptureDevice.requestAccess(for: .video) { ok in granted = ok; access.signal() }
access.wait()
guard granted else { log("camera access denied"); exit(3) }

guard let format = device.formats.first(where: {
	let d = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
	return d.width == width && d.height == height
}) else {
	log("\(device.localizedName) has no \(width)x\(height) format")
	exit(4)
}

final class Watcher: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
	let device: AVCaptureDevice
	let format: AVCaptureDevice.Format
	let width: Int
	let height: Int
	let settle: TimeInterval
	let retry: TimeInterval
	let maxRetry: TimeInterval
	/// Called on the main thread when the hold is lost or regained, so the menu
	/// bar item can show it. Transitions only — not every frame.
	var onStateChange: ((Bool, Double?) -> Void)?
	init(device: AVCaptureDevice, format: AVCaptureDevice.Format, width: Int32, height: Int32, settle: TimeInterval, retry: TimeInterval, maxRetry: TimeInterval) {
		self.device = device
		self.format = format
		self.width = Int(width)
		self.height = Int(height)
		self.settle = settle
		self.retry = retry
		self.maxRetry = maxRetry
		self.backoff = retry
	}
	var lastWidth = 0
	var lastHeight = 0
	// When the stream was first seen at the wrong size, and when the format was
	// last written back. Both are cleared once the stream is correct again.
	var driftSince: Date?
	var lastAttempt: Date?
	var backoff: TimeInterval
	// How the last glitch divided up. Only the first of these is ours to
	// change, so reporting them apart is what distinguishes a holder that is
	// reacting slowly from one that is already at the floor.
	var waitedBeforeWrite: TimeInterval?
	var writeTook: TimeInterval?
	var writeFinishedAt: Date?

	private func notify(holding: Bool, recoveryMs: Double?) {
		guard let onStateChange else { return }
		DispatchQueue.main.async { onStateChange(holding, recoveryMs) }
	}

	/// Forget any drift in progress. Called when the session stops, so that a
	/// hold switched off mid-glitch does not report that glitch as having
	/// lasted until whenever it is switched back on.
	func forgetDrift() {
		driftSince = nil
		lastAttempt = nil
		waitedBeforeWrite = nil
		writeTook = nil
		writeFinishedAt = nil
		backoff = retry
		lastWidth = 0
		lastHeight = 0
	}

	func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
		guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
		let w = CVPixelBufferGetWidth(pixelBuffer)
		let h = CVPixelBufferGetHeight(pixelBuffer)
		let now = Date()
		if w != lastWidth || h != lastHeight {
			if lastWidth != 0 { log("stream format changed to \(w)x\(h)") }
			lastWidth = w
			lastHeight = h
		}
		if w == width && h == height {
			if let since = driftSince {
				let elapsed = now.timeIntervalSince(since) * 1000
				if let waited = waitedBeforeWrite, let took = writeTook, let finished = writeFinishedAt {
					// wait: drift tolerated before correcting — the part settle controls.
					// write: how long setting activeFormat blocked.
					// camera: from that write returning to the first correctly sized frame.
					log(String(
						format: "back to %dx%d after %.0f ms (wait %.0f + write %.0f + camera %.0f)",
						width, height, elapsed,
						waited * 1000, took * 1000, now.timeIntervalSince(finished) * 1000))
				} else {
					log(String(format: "back to %dx%d after %.0f ms", width, height, elapsed))
				}
				notify(holding: true, recoveryMs: elapsed)
			}
			driftSince = nil
			lastAttempt = nil
			waitedBeforeWrite = nil
			writeTook = nil
			writeFinishedAt = nil
			backoff = retry
			return
		}
		// Another client changed the shared format. Confirm the drift across a
		// frame or two, then take the format back.
		guard let since = driftSince else {
			driftSince = now
			notify(holding: false, recoveryMs: nil)
			return
		}
		let waited = now.timeIntervalSince(lastAttempt ?? since)
		guard waited >= (lastAttempt == nil ? settle : backoff) else { return }
		lastAttempt = now
		backoff = min(backoff * 2, maxRetry)
		if waitedBeforeWrite == nil { waitedBeforeWrite = now.timeIntervalSince(since) }
		do {
			let writeStarted = Date()
			try device.lockForConfiguration()
			device.activeFormat = format
			device.unlockForConfiguration()
			let finished = Date()
			writeTook = finished.timeIntervalSince(writeStarted)
			writeFinishedAt = finished
			log(String(format: "re-asserted %dx%d (write %.0f ms)", width, height, writeTook! * 1000))
		} catch {
			log("could not re-assert format: \(error)")
		}
	}
}

// MARK: - The hold

/// A counter that marks which start sequence is current. Trivial, but it is
/// read off the main thread, so the lock is the difference between a correct
/// abandon check and a data race.
final class Generation {
	private let lock = NSLock()
	private var current = 0

	@discardableResult
	func bump() -> Int {
		lock.lock()
		defer { lock.unlock() }
		current += 1
		return current
	}

	var value: Int {
		lock.lock()
		defer { lock.unlock() }
		return current
	}
}


/// Owns the capture session and the start/stop sequence. The sequence is the
/// same one hold-camera.sh performs at launch — take the format, let it
/// settle, then apply the pan/tilt/zoom preset — but it has to be repeatable
/// here, because the menu can switch the hold off and on long after that
/// script has stopped looking.
///
/// Mutated only from the main thread. The slow parts run on a background queue
/// and hop back, so the menu never blocks on a camera that takes a third of a
/// second to change format.
final class Hold {
	enum State {
		case off
		case starting
		case holding
	}

	let device: AVCaptureDevice
	let format: AVCaptureDevice.Format
	let session: AVCaptureSession
	let watcher: Watcher
	let sizeLabel: String
	/// How long to let the session settle before writing the format, and then
	/// the format before applying the preset. The second is load-bearing: pan
	/// has no room to move until the crop exists. See HOLD-CAMERA.md.
	let sessionSettle: TimeInterval = 0.5
	let formatSettle: TimeInterval = 2.0

	private(set) var state: State = .off
	var onStateChange: (() -> Void)?
	/// Bumped by every turnOn and turnOff. A start sequence carries the value
	/// it began with and abandons itself if that no longer matches, so a hold
	/// switched off during the two-odd seconds it takes to start does not get
	/// re-acquired by the sequence it interrupted. Written only on the main
	/// thread and read from the start sequence's queue, so it is atomic rather
	/// than a plain Int.
	private let generation = Generation()

	init(device: AVCaptureDevice, format: AVCaptureDevice.Format, session: AVCaptureSession, watcher: Watcher, sizeLabel: String) {
		self.device = device
		self.format = format
		self.session = session
		self.watcher = watcher
		self.sizeLabel = sizeLabel
	}

	/// Start holding: run the session, take the format, apply the preset.
	/// Ignored unless currently off, so a second click while starting does not
	/// begin a concurrent sequence.
	func turnOn() {
		guard state == .off else { return }
		let mine = generation.bump()
		state = .starting
		onStateChange?()
		DispatchQueue.global(qos: .userInitiated).async { [self] in
			// Checked after every wait: each one is a window in which the menu
			// may have switched the hold back off.
			func superseded() -> Bool {
				generation.value != mine
			}
			session.startRunning()
			Thread.sleep(forTimeInterval: sessionSettle)
			if superseded() { return }
			takeFormat()
			// The preset has to follow the format, not accompany it.
			Thread.sleep(forTimeInterval: formatSettle)
			if superseded() { return }
			runPreset()
			DispatchQueue.main.async { [self] in
				guard generation.value == mine else { return }
				state = .holding
				log("hold on; holding \(sizeLabel)")
				onStateChange?()
			}
		}
	}

	/// Stop holding and release the camera. Stopping the session is what makes
	/// this a release rather than a pause: no frames arrive, so the watcher
	/// cannot correct anything, and the camera light goes out.
	func turnOff() {
		guard state == .holding || state == .starting else { return }
		// Supersede any start sequence still in flight before stopping, so it
		// cannot re-take the format after this release.
		generation.bump()
		state = .off
		onStateChange?()
		DispatchQueue.global(qos: .userInitiated).async { [self] in
			session.stopRunning()
			DispatchQueue.main.async { [self] in
				watcher.forgetDrift()
				log("hold off; camera released")
				onStateChange?()
			}
		}
	}

	/// The initial hold, for the launch path. The session is already running
	/// and the preset is hold-camera.sh's job, so this only takes the format.
	func startInitial() {
		generation.bump()
		session.startRunning()
		Thread.sleep(forTimeInterval: sessionSettle)
		takeFormat()
		state = .holding
	}

	private func takeFormat() {
		do {
			try device.lockForConfiguration()
			device.activeFormat = format
			device.unlockForConfiguration()
		} catch {
			log("could not take the format: \(error)")
		}
	}

	/// Shells out to set-camera-defaults.sh beside this binary. Returns whether
	/// it ran, so callers can say something useful when it is missing.
	@discardableResult
	func runPreset() -> Bool {
		let script = URL(fileURLWithPath: CommandLine.arguments[0])
			.resolvingSymlinksInPath()
			.deletingLastPathComponent()
			.appendingPathComponent("set-camera-defaults.sh")
		guard FileManager.default.isExecutableFile(atPath: script.path) else {
			log("no executable set-camera-defaults.sh beside camhold")
			return false
		}
		let process = Process()
		process.executableURL = script
		do {
			try process.run()
			process.waitUntilExit()
			log("applied camera preset (exit \(process.terminationStatus))")
			return true
		} catch {
			log("could not run set-camera-defaults.sh: \(error)")
			return false
		}
	}
}

// MARK: - Menu bar

/// The menu bar item. It owns no camera state of its own — it renders what the
/// watcher and the hold report, and drives the hold on click.
final class MenuController: NSObject, NSApplicationDelegate {
	let hold: Hold
	let size: String
	var statusItem: NSStatusItem?
	var stateLine: NSMenuItem?
	var toggleItem: NSMenuItem?
	var reapplyItem: NSMenuItem?
	/// Whether the format is currently correct. Only meaningful while the hold
	/// is on; the hold's own state says whether it is on at all.
	var formatHeld = true
	var lastRecoveryMs: Double?

	init(hold: Hold, size: String) {
		self.hold = hold
		self.size = size
	}

	func applicationDidFinishLaunching(_ notification: Notification) {
		let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
		statusItem = item

		let menu = NSMenu()

		let state = NSMenuItem(title: "", action: nil, keyEquivalent: "")
		state.isEnabled = false
		menu.addItem(state)
		stateLine = state

		menu.addItem(.separator())

		let toggle = NSMenuItem(title: "", action: #selector(toggleHold), keyEquivalent: "")
		toggle.target = self
		menu.addItem(toggle)
		toggleItem = toggle

		let reapply = NSMenuItem(title: "Re-apply camera preset", action: #selector(reapplyPreset), keyEquivalent: "")
		reapply.target = self
		menu.addItem(reapply)
		reapplyItem = reapply

		menu.addItem(.separator())

		let quit = NSMenuItem(title: "Quit and release camera", action: #selector(quit), keyEquivalent: "q")
		quit.target = self
		menu.addItem(quit)

		item.menu = menu
		render()
	}

	func report(formatHeld: Bool, recoveryMs: Double?) {
		self.formatHeld = formatHeld
		if let recoveryMs { lastRecoveryMs = recoveryMs }
		render()
	}

	func render() {
		switch hold.state {
		case .off:
			// A distinct glyph from the drifted ○ below: off is a state you
			// chose, drifted is one being corrected.
			statusItem?.button?.title = "◌"
			stateLine?.title = "Hold off — camera released"
			toggleItem?.title = "Turn hold on"
			toggleItem?.isEnabled = true
			reapplyItem?.isEnabled = false
		case .starting:
			statusItem?.button?.title = "◐"
			stateLine?.title = "Starting — taking \(size) and applying the preset"
			toggleItem?.title = "Starting…"
			toggleItem?.isEnabled = false
			reapplyItem?.isEnabled = false
		case .holding:
			statusItem?.button?.title = formatHeld ? "●" : "○"
			if formatHeld {
				if let ms = lastRecoveryMs {
					stateLine?.title = String(format: "Holding %@ — last glitch %.0f ms", size, ms)
				} else {
					stateLine?.title = "Holding \(size)"
				}
			} else {
				stateLine?.title = "Drifted — taking \(size) back"
			}
			toggleItem?.title = "Turn hold off"
			toggleItem?.isEnabled = true
			reapplyItem?.isEnabled = true
		}
	}

	@objc private func toggleHold() {
		switch hold.state {
		case .off:
			hold.turnOn()
		case .holding, .starting:
			hold.turnOff()
		}
	}

	/// Useful when the preset half of the arrangement died but the hold did not
	/// — see the endpoint-security note in HOLD-CAMERA.md.
	@objc private func reapplyPreset() {
		DispatchQueue.global(qos: .userInitiated).async { [hold] in
			hold.runPreset()
		}
	}

	@objc private func quit() {
		log("stopping")
		exit(0)
	}
}

// MARK: - Run

let session = AVCaptureSession()
let input = try AVCaptureDeviceInput(device: device)
session.addInput(input)
let output = AVCaptureVideoDataOutput()
output.alwaysDiscardsLateVideoFrames = true
let watcher = Watcher(device: device, format: format, width: width, height: height, settle: settle, retry: retry, maxRetry: maxRetry)
output.setSampleBufferDelegate(watcher, queue: DispatchQueue(label: "camhold"))
session.addOutput(output)

let hold = Hold(device: device, format: format, session: session, watcher: watcher, sizeLabel: "\(width)x\(height)")
if startOff {
	log("\(device.localizedName) found; hold is off, switch it on from the menu bar item")
} else {
	hold.startInitial()
	log("holding \(device.localizedName) at \(width)x\(height); Ctrl-C or the menu bar item to stop")
}

signal(SIGINT) { _ in
	log("stopping")
	exit(0)
}
signal(SIGTERM) { _ in exit(0) }

let app = NSApplication.shared
// .accessory keeps it out of the Dock and the app switcher: a menu bar item is
// the whole interface.
app.setActivationPolicy(.accessory)
let controller = MenuController(hold: hold, size: "\(width)x\(height)")
watcher.onStateChange = { [weak controller] formatHeld, recoveryMs in
	controller?.report(formatHeld: formatHeld, recoveryMs: recoveryMs)
}
hold.onStateChange = { [weak controller] in
	controller?.render()
}
app.delegate = controller
app.run()
