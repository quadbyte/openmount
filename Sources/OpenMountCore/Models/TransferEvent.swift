// SPDX-License-Identifier: MIT
// SPDX-FileCopyrightText: Copyright (c) 2026 OpenMount contributors

import Foundation

/// One upload-related event extracted from a drive's rclone log
/// (issue #10 item 2c). rclone does not expose the per-file writeback
/// queue over the RC API - `vfs/stats` reports only the pending count -
/// so the log is the per-file source of truth: retry and failure lines
/// name the file and the reason.
struct TransferEvent: Equatable, Identifiable {
    enum Kind: Equatable {
        /// rclone will try the transfer again:
        /// "...: Failed to copy: <error>. Retrying 2/10 in 30s"
        case retrying(attempt: Int, maxAttempts: Int, nextIn: String)
        /// The transfer failed; no retry was logged.
        case failed
        /// An in-flight transfer was cancelled (drain skip, unmount).
        case cancelled
    }

    /// The file (or fs prefix + file) exactly as rclone logged it.
    let file: String
    let kind: Kind
    /// The error message. Lines are log-redaction-filtered before they
    /// can become events, so this text is safe to display.
    let message: String
    /// The raw log line; stable identity and copy support.
    let raw: String

    var id: String { raw }

    /// Short status label for the list row.
    var statusLabel: String {
        switch kind {
        case .retrying(let attempt, let maxAttempts, let nextIn):
            return "Retrying \(attempt)/\(maxAttempts) in \(nextIn)"
        case .failed:
            return "Failed"
        case .cancelled:
            return "Cancelled"
        }
    }
}

/// Extracts transfer events from rclone mount log lines. Log formats
/// verified against the rclone v1.76.1 binary's format strings:
/// "Failed to copy: %v" (with a ". Retrying N/M in D" suffix while
/// retries remain), "Writeback failed: %v" (the VFS writeback queue),
/// and "Cancelling upload" (drain aborts). Levels render as
/// "NOTICE: ", "ERROR : ", or "INFO  : " (spacing varies by level).
enum TransferEventParser {
    /// Timestamp plus level prefix: "2026/12/11 07:30:00 NOTICE: ".
    private static let prefixPattern =
        #"^\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2}\s+(?:NOTICE|ERROR|INFO|DEBUG|WARNING)\s*:?\s*"#

    /// "<file>: <failure verb>: <message>. Retrying <n>/<m> in <duration>"
    private static let retryPattern =
        #"^(.+?): (?:Failed to \w[\w ]*|Writeback failed): (.+)\. Retrying (\d+)/(\d+) in (.+)$"#

    /// "<file>: <failure verb>: <message>" (no retry suffix).
    private static let failurePattern =
        #"^(.+?): (?:Failed to \w[\w ]*|Writeback failed): (.+)$"#

    /// "Cancelling upload <file>" / "... cancelling writeback (uploading <file>)"
    private static let cancelPattern =
        #"^(?:Cancelling upload\s+(.+)|.*cancelling writeback[^)]*\((?:uploading )?(.+)\))$"#

    /// Parses log lines into transfer events. Non-matching lines are
    /// skipped; lines that fail log redaction never become events.
    static func parse(_ lines: [String]) -> [TransferEvent] {
        lines.compactMap { event(from: $0) }
    }

    private static func event(from raw: String) -> TransferEvent? {
        guard LogRedaction.isSafe(line: raw) else { return nil }
        let content = strip(prefix: raw)

        if let match = match(cancelPattern, content) {
            let file = match[1] ?? match[2] ?? ""
            return TransferEvent(file: file, kind: .cancelled, message: "", raw: raw)
        }
        if let match = match(retryPattern, content) {
            return TransferEvent(
                file: match[1] ?? "",
                kind: .retrying(
                    attempt: Int(match[3] ?? "") ?? 0,
                    maxAttempts: Int(match[4] ?? "") ?? 0,
                    nextIn: match[5] ?? ""
                ),
                message: match[2] ?? "",
                raw: raw
            )
        }
        if let match = match(failurePattern, content) {
            return TransferEvent(file: match[1] ?? "", kind: .failed, message: match[2] ?? "", raw: raw)
        }
        return nil
    }

    /// Removes the timestamp + level prefix when present.
    private static func strip(prefix line: String) -> String {
        guard let range = line.range(of: prefixPattern, options: .regularExpression) else { return line }
        return String(line[range.upperBound...])
    }

    /// Returns capture groups (index 1...) for the first regex match.
    private static func match(_ pattern: String, _ content: String) -> [String?]? {
        let regex = try? NSRegularExpression(pattern: pattern)
        let range = NSRange(content.startIndex..., in: content)
        guard let result = regex?.firstMatch(in: content, range: range),
              result.numberOfRanges > 1 else { return nil }
        var groups: [String?] = []
        for index in 1..<result.numberOfRanges {
            if let textRange = Range(result.range(at: index), in: content) {
                groups.append(String(content[textRange]))
            } else {
                groups.append(nil)
            }
        }
        // Pad so callers can index the documented group numbers.
        groups.insert(nil, at: 0)
        return groups
    }
}
