import Foundation

func L(_ value: String.LocalizationValue) -> String { String(localized: value) }

var uiLocale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "zh-Hans") }

var uiIsChinese: Bool { (Bundle.main.preferredLocalizations.first ?? "zh").hasPrefix("zh") }

private let dateFormatLock = NSLock()
nonisolated(unsafe) private var dateFormatCache: [String: DateFormatter] = [:]

func dateText(_ date: Date, _ template: String) -> String {
    let key = uiLocale.identifier + "|" + template
    dateFormatLock.lock()
    let formatter: DateFormatter
    if let cached = dateFormatCache[key] {
        formatter = cached
    } else {
        let f = DateFormatter()
        f.locale = uiLocale
        f.setLocalizedDateFormatFromTemplate(template)
        dateFormatCache[key] = f
        formatter = f
    }
    dateFormatLock.unlock()
    return formatter.string(from: date)
}

let appDisplayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? L("知了")
