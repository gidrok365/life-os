import Foundation
import GRDB
@testable import LifeOSCore

enum GRDBQueueFactory {
    static func queue(_ path: String) throws -> DatabaseQueue { try DatabaseQueue(path: path) }
    static func insertRaw(_ path: String, kind: String, key: String, payload: Data) throws {
        let q = try DatabaseQueue(path: path)
        try q.write { try $0.execute(sql: "INSERT INTO records(kind, key, date, payload) VALUES (?, ?, NULL, ?)", arguments: [kind, key, payload]) }
    }
}
