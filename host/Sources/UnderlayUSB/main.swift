// underlay-usb: gives the running Linux machine one of the Mac's USB
// devices, until the program ends or the device is unplugged.
//
//   underlay-usb list
//   sudo underlay-usb attach [--socket PATH] VENDOR:PRODUCT[@LOCATION]
//
// The guest's kernel has a virtual USB host controller (vhci_hcd), and the
// device reaches it as USB/IP over the socket underlayd made with --usb
// (see underlay_proto::usb). Root, because macOS has drivers of its own on
// most devices and only root may take a device from them (Device.swift).
import Foundation

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("underlay-usb: \(message)\n".utf8))
    exit(1)
}

func say(_ message: String) {
    FileHandle.standardError.write(Data("underlay-usb: \(message)\n".utf8))
}

func hex(_ value: Int, _ digits: Int) -> String {
    let text = String(value, radix: 16)
    return String(repeating: "0", count: max(0, digits - text.count)) + text
}

func usage() -> Never {
    print("""
    usage: underlay-usb list
           sudo underlay-usb attach [--socket PATH] VENDOR:PRODUCT[@LOCATION]

    list shows the Mac's USB devices. attach gives one to the running Linux
    machine until the program is stopped (Control-C) or the device is
    unplugged; the device is macOS's again afterwards. PATH is the socket
    underlayd was started with as --usb, or $UNDERLAY_USB, or the one of
    the machine the app runs.
    """)
    exit(2)
}

/// The socket of the machine the app runs: beside the one `underlay` uses.
func runningSocket() -> String? {
    if let path = ProcessInfo.processInfo.environment["UNDERLAY_USB"] { return path }
    // Under sudo the temporary directory is root's; the user's is wanted.
    var roots = [NSTemporaryDirectory()]
    if let user = ProcessInfo.processInfo.environment["SUDO_UID"].flatMap({ uid_t($0) }) {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let saved = geteuid()
        if seteuid(user) == 0 {
            if confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count) > 0 { roots.insert(String(cString: buffer), at: 0) }
            seteuid(saved)
        }
    }
    for root in roots {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? []
        for name in names.sorted() where name.hasPrefix("underlay-") {
            let path = (root as NSString).appendingPathComponent(name + "/usb.sock")
            if FileManager.default.fileExists(atPath: path) { return path }
        }
    }
    return nil
}

func connect(to path: String) -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let capacity = MemoryLayout.size(ofValue: address.sun_path)
    guard path.utf8.count < capacity else { fail("\(path): too long for a socket's path") }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let length = socklen_t(MemoryLayout<sockaddr_un>.size)
    let result = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, length) } }
    guard result == 0 else { fail("\(path): \(String(cString: strerror(errno))). Is the machine running, and started with --usb?") }
    return fd
}

var arguments = Array(CommandLine.arguments.dropFirst())
guard let verb = arguments.first else { usage() }
arguments.removeFirst()

switch verb {
case "list":
    for d in Found.all() {
        print("\(hex(d.vendor, 4)):\(hex(d.product, 4))@\(hex(Int(d.location), 8))  \(d.name)")
    }
case "attach":
    var path: String?
    if arguments.first == "--socket", arguments.count >= 2 {
        path = arguments[1]
        arguments.removeFirst(2)
    }
    guard arguments.count == 1 else { usage() }
    // VENDOR:PRODUCT, and @LOCATION to tell two of a kind apart.
    let parts = arguments[0].split(separator: "@", maxSplits: 1)
    let ids = parts[0].split(separator: ":")
    guard ids.count == 2, let vendor = Int(ids[0], radix: 16), let product = Int(ids[1], radix: 16) else { usage() }
    let location = parts.count == 2 ? UInt32(parts[1], radix: 16) : nil
    let matches = Found.all().filter { $0.vendor == vendor && $0.product == product && (location == nil || $0.location == location) }
    guard let found = matches.first else { fail("no such device; see underlay-usb list") }
    guard matches.count == 1 else { fail("\(matches.count) such devices: name one by its @LOCATION from underlay-usb list") }
    guard let path = path ?? runningSocket() else { fail("no running machine found: give --socket PATH") }

    let queue = DispatchQueue(label: "underlay-usb.device")
    let device: Device
    do {
        device = try Device(found, queue: queue) {
            say("\(found.name) was unplugged")
            exit(0)
        }
    } catch {
        fail("\(found.name): \(error.localizedDescription)")
    }
    if !device.captured {
        say("not root, so \(found.name) stays macOS's: Linux will see it, and can use only what no driver of the Mac's has")
    }

    let fd = connect(to: path)
    var offer = [UInt8]("ULU1".utf8)
    for value in [found.linuxSpeed, UInt32(1) << 16 | 1] {
        offer += [UInt8(value >> 24), UInt8(value >> 16 & 0xff), UInt8(value >> 8 & 0xff), UInt8(value & 0xff)]
    }
    guard Wire.writeAll(fd, Data(offer)), let answer = Wire.readExactly(fd, 1) else {
        fail("the machine's agent did not answer: is it one that knows USB devices?")
    }
    guard answer[0] == 0 else { fail("Linux would not take the device: no free port, or no vhci_hcd in its kernel") }
    say("\(found.name) is Linux's\(device.captured ? "" : ", as far as it goes"); Control-C gives it back")

    // Either way out gives the device back to macOS.
    signal(SIGINT, SIG_IGN)
    signal(SIGTERM, SIG_IGN)
    let stop: () -> Void = {
        queue.sync { device.close() }
        exit(0)
    }
    let sources = [SIGINT, SIGTERM].map { number -> DispatchSourceSignal in
        let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
        source.setEventHandler(handler: stop)
        source.resume()
        return source
    }
    let server = Server(socket: fd, device: device, queue: queue)
    Thread.detachNewThread {
        server.run()
        say("Linux let go of \(found.name)")
        stop()
    }
    withExtendedLifetime(sources) { dispatchMain() }
default:
    usage()
}
