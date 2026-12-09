//
//  Enums.swift
//  Todo train
//

import Foundation

enum SessionPhase: String, Codable, Sendable, Equatable {
    case idle
    case running
    case paused
    case overtime
}

enum ClosureKind: String, Codable, Sendable {
    case arrived
    case partialDisembark
    case abandoned

    var displayLabel: String {
        switch self {
        case .arrived: "到着"
        case .partialDisembark: "途中下車"
        case .abandoned: "放棄"
        }
    }
}

enum SessionOutcome: String, Codable, Sendable {
    case arrived
    case partialDisembark
    case abandoned
    case recoveryConflict

    var displayLabel: String {
        switch self {
        case .arrived: "到着"
        case .partialDisembark: "途中下車"
        case .abandoned: "放棄"
        case .recoveryConflict: "復旧"
        }
    }
}

/// How the user answered the overtime prompt when arriving.
enum OvertimeResolution: String, Codable, Sendable {
    case alreadyDone
    case justFinished
}

enum LineageKind: String, Codable, Sendable {
    case continuation
    case split
    case discovered
    case manual
}

enum SessionError: Error, Equatable, LocalizedError {
    case serviceAlreadyActive
    case noActiveService
    case serviceDayNeedsEnd
    case alreadyBoarding
    case noActiveSession
    case notPaused
    case notRunning
    case pauseLimitReached
    case cannotEndServiceWhileRunning
    case unresolvedPausedTickets
    case ticketAlreadyClosed
    case cannotDeleteOpenSession
    case passengerAboard
    case cannotReserveCurrentRide
    case nextRideQueueFull
    case emptyTicketTitle

    var errorDescription: String? {
        switch self {
        case .serviceAlreadyActive:
            "運行はすでに開始されています"
        case .noActiveService:
            "運行を開始してください"
        case .serviceDayNeedsEnd:
            "昨日の運行を終了してください"
        case .alreadyBoarding:
            "すでに走行中の切符があります"
        case .noActiveSession:
            "アクティブなセッションがありません"
        case .notPaused:
            "停車中ではありません"
        case .notRunning:
            "走行中ではありません"
        case .pauseLimitReached:
            "停車中の切符が上限です。先に片付けるか、停車中から再乗車してください。"
        case .cannotEndServiceWhileRunning:
            "走行中は運行終了できません。先に停車または到着してください。"
        case .unresolvedPausedTickets:
            "停車中の切符を途中下車または放棄してから運行終了してください"
        case .ticketAlreadyClosed:
            "この切符はすでに閉じられています"
        case .cannotDeleteOpenSession:
            "終了していないセッションは履歴から削除できません"
        case .passengerAboard:
            PassengerCopy.drivingLocked
        case .cannotReserveCurrentRide:
            "乗っている切符は次の一本に予約できません"
        case .nextRideQueueFull:
            "予約は3本までです"
        case .emptyTicketTitle:
            "題名を入れてください"
        }
    }
}

/// 次の一本をどこで予約したか。予約は乗車を始めない。
enum ReservationVia: String, Codable, Sendable, Equatable {
    case boarding
    case riding
    case arrivalScreen
    case hub
}

/// 検札印で締めた行き先。検札は発車ではない。
enum ArrivalAction: String, Codable, Sendable, Equatable {
    case nextRide
    case otherTicket
    case instantTicket
}

/// その乗車がどこから始まったか。
enum RideStartOrigin: String, Codable, Sendable, Equatable {
    case arrivalSwipe
    case passengerAlight
    case other
}
