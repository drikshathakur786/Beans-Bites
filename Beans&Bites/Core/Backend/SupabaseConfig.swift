//
//  SupabaseConfig.swift
//  Beans&Bites
//
//  Paste your Supabase Project URL and Anon Key below once you create your
//  free project at https://supabase.com. Until configured, the app gracefully
//  runs in local offline/demo mode so it never crashes.
//

import Foundation

enum SupabaseConfig {
    // 1. Replace with your Supabase Project URL (e.g. "https://xyzcompany.supabase.co")
    static let defaultURLString = "https://htrlnukpjlxdbyavjscs.supabase.co"

    // 2. Replace with your Supabase Publishable or anon API key
    static let defaultAnonKey = "sb_publishable_b58i56S4F7iIZPMUIVyKww_6r2iSySF"

    static var urlString: String {
        if let plistValue = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
           !plistValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !plistValue.contains("YOUR_PROJECT_ID") {
            return plistValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return defaultURLString.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var anonKey: String {
        if let plistValue = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String,
           !plistValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           !plistValue.contains("YOUR_SUPABASE_ANON_KEY") {
            return plistValue.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return defaultAnonKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static var baseURL: URL? {
        guard isConfigured, let rawURL = URL(string: urlString),
              let scheme = rawURL.scheme, let host = rawURL.host else {
            return nil
        }
        return URL(string: "\(scheme)://\(host)")
    }

    static var isConfigured: Bool {
        !urlString.contains("YOUR_PROJECT_ID")
            && !anonKey.contains("YOUR_SUPABASE_ANON_KEY")
            && urlString.hasPrefix("https://")
            && !anonKey.isEmpty
    }
}
