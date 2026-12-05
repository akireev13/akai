//
//  Date.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 10/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation

extension Date {
    func daysAgoString() -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) {
            return String(localized: "Today")
        }
        if calendar.isDateInYesterday(self) {
            return String(localized: "Yesterday")
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: self), to: calendar.startOfDay(for: .now)).day ?? 0
        if days < 7 {
            return formatted(.dateTime.weekday(.wide).locale(AppLanguage.locale)).capitalized
        }
        if calendar.isDate(self, equalTo: .now, toGranularity: .year) {
            return formatted(.dateTime.day().month(.wide).locale(AppLanguage.locale))
        }
        return formatted(.dateTime.day().month(.wide).year().locale(AppLanguage.locale))
    }
}
