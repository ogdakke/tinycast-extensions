import ExtensionKit
// Foundation has a Host too.
import class ExtensionKit.Host
import Foundation

/// Lists the schedules. Adding and editing one opens a form on its own screen, named `new` or by id.
struct ScheduleList: Command {
    let caffeine: Caffeine

    private static let refresh = "refresh"
    private static let new = "new"

    func show(on host: Host) async {
        do {
            let schedules = try await caffeine.status().schedules
            if let screen = host.screen {
                host.render(.form(Self.form(for: schedules.first { $0.id.uuidString == screen })))
            } else {
                host.render(.list(Self.list(of: schedules)))
            }
        } catch {
            host.render(.failure("Couldn't read the schedules", error, retry: Self.refresh))
        }
    }

    func handle(_ input: ExtensionWire.Input, on host: Host) async {
        guard case .action(let action) = input else { return }
        do {
            if action == Self.new { return try await host.push(Self.new) }
            let parts = action.split(separator: " ", maxSplits: 1).map(String.init)
            if parts.count == 2,
                let schedule = try await caffeine.status().schedules.first(where: { $0.id.uuidString == parts[1] })
            {
                switch parts[0] {
                case "edit": return try await host.push(parts[1])
                case "pause": try await caffeine.start(schedule.paused(true).trigger, id: schedule.id)
                case "resume": try await caffeine.start(schedule.paused(false).trigger, id: schedule.id)
                case "delete": try await caffeine.stop(id: schedule.id)
                default: break
                }
            }
        } catch {
            await host.showHUD(explain(error))
        }
        await show(on: host)
    }

    func submit(
        _ action: String, _ values: [String: ExtensionUI.Form.Value], on host: Host
    ) async throws {
        let schedule = try Self.schedule(from: values, id: host.screen.flatMap(UUID.init) ?? UUID())
        try await caffeine.start(schedule.trigger, id: schedule.id)
        try await host.pop()
    }

    static func schedule(from values: [String: ExtensionUI.Form.Value], id: UUID) throws -> Schedule {
        guard case .texts(let names)? = values["days"], !names.isEmpty else {
            throw ExtensionUI.Form.Rejection(fieldErrors: ["days": "Choose at least one day."])
        }
        guard case .text(let from)? = values["start"], let start = Schedule.minute(of: from),
            case .text(let to)? = values["end"], let end = Schedule.minute(of: to)
        else { throw Problem("Set when it starts and ends.") }
        guard start != end else {
            throw ExtensionUI.Form.Rejection(fieldErrors: ["end": "Choose another time than the start."])
        }
        return Schedule(
            id: id, days: Schedule.week.filter { names.contains($0.rawValue) }, start: start, end: end)
    }

    private static func form(for schedule: Schedule?) -> ExtensionUI.Form {
        let days = schedule?.days ?? [.monday, .tuesday, .wednesday, .thursday, .friday]
        return .init(
            fields: [
                .init(
                    id: "days", title: "Days",
                    kind: .multiSelect(
                        options: Schedule.week.map {
                            .init(value: $0.rawValue, title: $0.name(in: \.weekdaySymbols))
                        }, values: days.map(\.rawValue))),
                .init(id: "start", title: "From", kind: .time(value: Schedule.text(of: schedule?.start ?? 540))),
                .init(
                    id: "end", title: "Until", kind: .time(value: Schedule.text(of: schedule?.end ?? 1020)),
                    description: "A time before the start is on the next day."),
            ],
            actions: [.init(id: "save", title: schedule == nil ? "Add Schedule" : "Save Schedule")])
    }

    private static func list(of schedules: [Schedule]) -> ExtensionUI.List {
        let add = ExtensionUI.Action(
            id: new, title: "Add Schedule", shortcut: .init(key: "n", modifiers: [.command]))
        let items = schedules.map { schedule in
            ExtensionUI.List.Item(
                id: schedule.id.uuidString, title: schedule.title,
                subtitle: "\(Schedule.text(of: schedule.start)) to \(Schedule.text(of: schedule.end))",
                image: .symbol("calendar"),
                accessories: schedule.isPaused
                    ? [.tag("Paused", color: .orange)]
                    : schedule.endsAt != nil ? [.tag("Awake now", color: .green)] : nil,
                actions: [
                    .init(id: "edit \(schedule.id.uuidString)", title: "Edit"),
                    schedule.isPaused
                        ? .init(id: "resume \(schedule.id.uuidString)", title: "Resume")
                        : .init(id: "pause \(schedule.id.uuidString)", title: "Pause"),
                    add,
                    .init(id: "delete \(schedule.id.uuidString)", title: "Delete", role: .destructive),
                ])
        }
        return .init(
            sections: items.isEmpty ? [] : [.init(items: items)], searchPlaceholder: "Search schedules",
            emptyState: .init(
                kind: items.isEmpty ? .noData : .noMatches,
                title: items.isEmpty ? "No schedules yet" : "No matching schedules", action: add))
    }
}
