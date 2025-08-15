import Foundation
import FirebaseFirestore

struct Team: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var createdBy: String
    var members: [String]
    var createdAt: Timestamp

    static func == (lhs: Team, rhs: Team) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
