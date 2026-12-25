// swiftc Shared/WidgetSnapshot.swift Shared/WidgetDestination.swift Shared/LumaQuizInvite.swift Tests/WidgetTimelineTests.swift -o /tmp/lumaris-widget-tests && /tmp/lumaris-widget-tests
import Foundation

@main
enum WidgetTimelineTests {
    static func main() throws {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(identifier:"Europe/Paris")!
        let sunday = WidgetSnapshot.civilDay("2026-03-29",calendar:calendar)!
        let monday = WidgetSnapshot.civilDay("2026-03-30",calendar:calendar)!
        precondition(WidgetSnapshot.civilDay("2026-02-29",calendar:calendar) == nil)
        precondition(monday.timeIntervalSince(sunday) == 23 * 3600)
        func clock(_ text: String) -> Date? {
            WidgetSnapshot.lessonTime(text,on:sunday,calendar:calendar)
        }
        let start = clock("8:15")!
        let end = clock("09:10:00")!
        precondition(clock("2026-03-29T06:15:00Z") == start)
        precondition(clock("2026-03-29T08:15:00+02:00") == start)
        precondition(clock("2026-03-29T08:15:00") == start)
        precondition(clock("2026-03-29T06:15:00.000Z") == start)
        precondition(clock("2026-03-30 00:00:00") == monday)
        precondition(clock("24:12") == nil && clock("08:60") == nil && clock("") == nil)
        var snapshot = WidgetSnapshot()
        snapshot.courses = [
            .init(subject:"Annulé",room:"",start:clock("07:00")!,end:start,cancelled:true),
            .init(subject:"Maths",room:"B12",start:start,end:end),
            .init(subject:"Musique",room:"A2",start:end,end:clock("10:05")!),
            .init(subject:"Français",room:"A3",start:monday.addingTimeInterval(28800),end:monday.addingTimeInterval(32400))
        ]
        snapshot.tasks = [.init(title:"Lire",subject:"",date:start),.init(title:"Libre",subject:"",date:nil)]
        snapshot.exams = [.init(title:"Oral",subject:"",date:sunday),.init(title:"Écrit",subject:"",date:monday)]
        precondition(snapshot.upcoming(at:sunday)?.subject == "Maths")
        precondition(snapshot.upcoming(at:end)?.subject == "Musique")
        precondition(snapshot.upcoming(at:monday)?.subject == "Français")
        precondition(snapshot.classes(on:sunday,calendar:calendar).count == 2)
        precondition(snapshot.classes(on:monday,calendar:calendar).count == 1)
        precondition(snapshot.nextExam(at:end,calendar:calendar)?.title == "Oral")
        precondition(snapshot.nextExam(at:monday,calendar:calendar)?.title == "Écrit")
        precondition(snapshot.deadlines(snapshot.tasks,on:monday,calendar:calendar).isEmpty)
        let dates = snapshot.entryDates(from:start,calendar:calendar)
        precondition(dates.first == start && dates.filter { $0 == end }.count == 1 && dates.contains(monday))
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self,from:encoded)
        precondition(decoded.courses == snapshot.courses)
        let legacy = try JSONDecoder().decode(WidgetSnapshot.self, from:JSONEncoder().encode(WidgetSnapshot()))
        precondition(legacy.courses == nil)
        for link in [WidgetDestination.planning,.newTask,.grades,.review,.tomorrow,.exams,.homework,.assistant,.tasks,.home] {
            precondition(WidgetDestination(url:link.url) == link)
        }
        for url in ["https://widget/tasks","lumaris://other/tasks","lumaris://widget/unknown","lumaris://widget/tasks?account=someone","lumaris://widget/tasks/other"] {
            precondition(WidgetDestination(url:URL(string:url)!) == nil)
        }
        precondition(LumaQuizInvite(url: URL(string: "https://lumaris.fr.eu.org/lumaquiz?code=123456")!)?.url.query == "code=123456")
        precondition(LumaQuizInvite(url: URL(string: "https://lumaris.fr.eu.org/lumaquiz")!) != nil)
        for url in ["http://lumaris.fr.eu.org/lumaquiz?code=123456", "https://other.example/lumaquiz?code=123456", "https://lumaris.fr.eu.org/lumaquiz?code=12345x", "https://lumaris.fr.eu.org/account/lumaquiz"] {
            precondition(LumaQuizInvite(url: URL(string: url)!) == nil)
        }
        print("Widget timeline, school dates, cache and navigation checks passed")
    }
}
