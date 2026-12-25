import Foundation
import FileProvider

@main
struct FileProviderTests {
    static func main() throws {
        let sources = DriveNode.sources
        precondition(sources.count == 3)
        let spaces = try sources[2].children(["workspaces":[["id":17,"titre":"Sciences","cloud":true],["id":18,"cloud":false]]])
        precondition(spaces.count == 1 && spaces[0].requestPath == "api/ed/files/list/W:17")
        let docs = try spaces[0].children(["folders":[["id":"\\RNE\\W\\17\\Été","name":"Été"]],"files":[["id":"\\RNE\\W\\17\\A #1.pdf","name":"A #1.pdf"],["id":"\\RNE\\W\\17\\B #1.pdf","name":"A #1.pdf"]]])
        precondition(docs.count == 3 && docs[2].name == "A #1 (2).pdf" && docs[1].requestPath.hasSuffix("A%20%231.pdf"))
        precondition(!DriveItem(docs[0]).capabilities.contains(.allowsAddingSubItems))
        precondition(DriveItem(sources[0]).capabilities.contains(.allowsAddingSubItems))
        precondition(DriveItem(sources[1]).capabilities.contains(.allowsAddingSubItems))
        precondition((try? sources[1].children(["qcm_required":true])) == nil)
        let children = try sources[0].children(["folders":[],"files":[
            ["path":"files/été%.pdf","name":"été%.pdf","size":10,"nodeId":"v1"]
        ]])
        precondition(children[0].requestPath == "api/files/content/files%2F%C3%A9t%C3%A9%25.pdf")
        precondition(!DriveItem(children[0]).capabilities.contains(.allowsWriting))
        precondition(DriveNode.filename("../a:b") == "..-a-b")
        precondition(DriveNode.filename("..") == "Document")
        precondition(DriveAccess.directory("../invalid") == nil)
        print("File Provider checks passed")
    }
}
