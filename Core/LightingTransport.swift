import Foundation

protocol LightingHandle: AnyObject, Sendable {}

struct LightingTransportError: Error, Equatable, Sendable {
    let message: String
}

@MainActor protocol LightingTransport: AnyObject {
    func openCommandInterface() -> Result<any LightingHandle, LightingTransportError>
    func close(_ handle: any LightingHandle)
    func send(_ report: [UInt8], to handle: any LightingHandle) -> Result<Void, LightingTransportError>
    func readResponse(from handle: any LightingHandle) -> [UInt8]?
    func frameSink(for handle: any LightingHandle,
                   onFailure: @escaping @Sendable (String) -> Void) -> any FrameSink
}
