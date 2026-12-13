// The Mac's network interfaces a machine's second network card can be
// bridged to (underlayd, bridge.rs): those vmnet offers, under the names
// System Settings gives them.
import Foundation
import SystemConfiguration
import vmnet

struct BridgeInterface: Identifiable, Equatable {
    /// The interface's name to the system: en0.
    var id: String
    /// And to the user: Wi-Fi.
    var name: String
}

enum Bridges {
    static var all: [BridgeInterface] {
        guard let list = vmnet_copy_shared_interface_list() else { return [] }
        var names: [String: String] = [:]
        for i in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let bsd = SCNetworkInterfaceGetBSDName(i) as String? else { continue }
            names[bsd] = SCNetworkInterfaceGetLocalizedDisplayName(i) as String?
        }
        return (0..<xpc_array_get_count(list)).compactMap { n in
            guard let bsd = xpc_array_get_string(list, n).map({ String(cString: $0) }) else { return nil }
            return BridgeInterface(id: bsd, name: names[bsd] ?? bsd)
        }
    }
}
