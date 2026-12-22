import Foundation
import StillCore
import StillMCP

setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_PROCESS, IOPOL_MATERIALIZE_DATALESS_FILES_ON)

let server = MCPServer(library: Library(root: LibraryLocation.resolve()))

while let line = readLine(strippingNewline: true) {
    guard !line.isEmpty, let reply = server.respond(to: Data(line.utf8)) else { continue }
    FileHandle.standardOutput.write(reply + Data([0x0A]))
}
