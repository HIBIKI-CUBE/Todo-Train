//
//  SessionManager+NextRide.swift
//  Todo train
//
//  次の一本の予約。乗車は始めない。先頭だけ外に見せる。最大3本（乗り換えは例外）。
//

import Foundation
import SwiftData

extension SessionManager {
    static let nextRideQueueCapacity = 3

    /// まだ発車していない予約の列（古い順＝先頭が前）。
    func activeNextRideReservations() -> [Ticket] {
        openTicketsInHubOrder()
            .filter { ticket in
                guard ticket.isReservedAsNextRide else { return false }
                return !hasBoardedSinceReservation(ticket)
            }
            .sorted { lhs, rhs in
                (lhs.reservedAt ?? .distantPast) < (rhs.reservedAt ?? .distantPast)
            }
    }

    /// 開いている切符のうち、まだ発車していない予約列の先頭。
    /// 予約後にその切符で発車済みなら、到着画面では予約なし。記録自体は export に残す。
    func reservedNextTicket() -> Ticket? {
        activeNextRideReservations().first
    }

    /// 予約よりあとに発車した乗車、または予約よりあとに再乗車した区間がある。
    func hasBoardedSinceReservation(_ ticket: Ticket) -> Bool {
        guard let reservedAt = ticket.reservedAt else { return false }
        return ticket.sessions.contains { session in
            if session.startedAt >= reservedAt { return true }
            if let segmentStartedAt = session.segmentStartedAt, segmentStartedAt >= reservedAt {
                return true
            }
            return false
        }
    }

    /// Hub の `sortOrder`。閉じた切符は含まない。
    func openTicketsInHubOrder() -> [Ticket] {
        let descriptor = FetchDescriptor<Ticket>(sortBy: [SortDescriptor(\.sortOrder)])
        let all = (try? modelContext.fetch(descriptor)) ?? []
        return all.filter(\.isOpen)
    }

    /// 予約欄に出せる開いている切符。いま乗っている切符と、すでに予約中の切符は除く。
    func ticketsAvailableToReserve() -> [Ticket] {
        let ridingID = activeSession?.ticket?.id
        let reservedIDs = Set(activeNextRideReservations().map(\.id))
        return openTicketsInHubOrder().filter { ticket in
            ticket.id != ridingID && !reservedIDs.contains(ticket.id)
        }
    }

    /// 予約列の末尾に足す。発車しない。
    func reserveNextRide(ticket: Ticket, via: ReservationVia, now: Date? = nil) throws {
        try reserveNextRide(
            ticket: ticket,
            via: via,
            insertAtHead: false,
            bypassQueueCapacity: false,
            now: now
        )
    }

    /// 乗り換えで置いてきた切符を先頭に入れる。3本上限を超えてよい。
    func reserveNextRideAtHeadFromSwitch(ticket: Ticket, now: Date) throws {
        try reserveNextRide(
            ticket: ticket,
            via: .riding,
            insertAtHead: true,
            bypassQueueCapacity: true,
            now: now
        )
    }

    func reserveNextRide(
        ticket: Ticket,
        via: ReservationVia,
        insertAtHead: Bool,
        bypassQueueCapacity: Bool,
        now: Date? = nil
    ) throws {
        let now = now ?? clock.now
        guard let ride = activeSession, ride.isOpen else {
            throw SessionError.noActiveSession
        }
        guard ticket.isOpen else {
            throw SessionError.ticketAlreadyClosed
        }
        guard ticket.id != ride.ticket?.id else {
            throw SessionError.cannotReserveCurrentRide
        }

        var queue = activeNextRideReservations()
        let alreadyQueued = queue.contains { $0.id == ticket.id }
        if !bypassQueueCapacity, !alreadyQueued, queue.count >= Self.nextRideQueueCapacity {
            throw SessionError.nextRideQueueFull
        }

        let reservedAt: Date
        if insertAtHead {
            reservedAt = now
            for (offset, member) in queue.enumerated() where member.id != ticket.id {
                member.reservedAt = now.addingTimeInterval(TimeInterval(offset + 1))
            }
        } else {
            reservedAt = now
        }

        if alreadyQueued {
            ticket.reservedAt = reservedAt
        } else {
            ticket.reservedAt = reservedAt
            ticket.reservedFromRideId = ride.id
            ticket.reservedVia = via
        }
        bumpCompanionSync()
        try save()
    }

    /// 先頭の予約だけを外す。発車しない。
    func clearNextRideReservation() throws {
        guard activeSession?.isOpen == true else {
            throw SessionError.noActiveSession
        }
        guard let head = reservedNextTicket() else { return }
        clearReservationFields(head)
        bumpCompanionSync()
        try save()
    }

    /// 指定した切符の予約を外す。乗車中でなくても動く。
    func clearNextRideReservation(ticket: Ticket) throws {
        guard activeNextRideReservations().contains(where: { $0.id == ticket.id }) else {
            return
        }
        clearReservationFields(ticket)
        bumpCompanionSync()
        try save()
    }

    func clearReservationFields(_ ticket: Ticket) {
        ticket.reservedAt = nil
        ticket.reservedFromRideId = nil
        ticket.reservedViaRaw = nil
    }
}