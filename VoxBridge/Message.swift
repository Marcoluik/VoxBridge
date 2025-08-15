import Foundation
import FirebaseFirestore

struct Message: Identifiable, Codable {
    var id: String
    var text: String
    var translationsByUser: [String: String]?
    var userId: String
    var timestamp: Timestamp
    var language: String?
    var readBy: [String: Timestamp]?
}
