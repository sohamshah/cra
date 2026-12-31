import Foundation

/// What the command bar sends the search engine for suggestions while the person types.
public enum SearchSuggestionRequest {
    /// The text to ask about, or nil to ask nothing. Incognito typing stays on the Mac until Return, as in Chrome.
    public static func query(_ typed: String, enabled: Bool, incognito: Bool) -> String? {
        let query = typed.trimmingCharacters(in: .whitespaces)
        return enabled && !incognito && !query.isEmpty && !query.contains("://") ? query : nil
    }
}
