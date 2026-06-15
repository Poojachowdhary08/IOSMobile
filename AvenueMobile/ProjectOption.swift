// ProjectOption.swift
import Foundation

struct ProjectOption: Identifiable, Hashable, Codable {
    var id: String { key }
    let key: String
    let label: String

    init(key: String, label: String) {
        self.key = key
        self.label = label
    }
}
