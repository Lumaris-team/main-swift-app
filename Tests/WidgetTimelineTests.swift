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
        precondition(WidgetSnapshot.gradeDate("15/03/2026", calendar: calendar) != nil)
        precondition(WidgetSnapshot.gradeDate("31/02/2026", calendar: calendar) == nil)
        let marks = [
            WidgetSnapshot.Mark(subject: "Maths", title: "Contrôle", value: "12/20",
                                date: "2026-03-10", enteredAt: "2026-03-12"),
            WidgetSnapshot.Mark(subject: "Français", title: "Rédaction", value: "15/20",
                                date: "2026-03-11", enteredAt: "2026-03-09"),
        ]
        precondition(WidgetSnapshot.sortedMarks(marks, byEntryDate: false, calendar: calendar).first?.subject == "Français")
        precondition(WidgetSnapshot.sortedMarks(marks, byEntryDate: true, calendar: calendar).first?.subject == "Maths")
        let edHTML = "<p>Lire <strong>attentivement</strong> :</p><ul><li>Faire les exercices 1 &amp; 2</li><li>Écrire&nbsp;une phrase.</li></ul>"
        let cleanedHTML = WidgetSnapshot.cleanHomeworkContent(edHTML)
        precondition(cleanedHTML.contains("Lire **attentivement** :"))
        precondition(cleanedHTML.contains("- Faire les exercices 1 & 2"))
        precondition(cleanedHTML.contains("- Écrire une phrase."))
        let styledHTML = WidgetSnapshot.cleanHomeworkContent("<span style=\"font-weight: 700\">À faire</span><br><em>Pour lundi</em>")
        precondition(styledHTML.contains("**À faire**"))
        precondition(styledHTML.contains("*Pour lundi*"))
        let encodedHTML = Data("<p><b>Important</b></p>".utf8).base64EncodedString()
        precondition(WidgetSnapshot.cleanHomeworkContent(encodedHTML) == "**Important**")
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
        var lockScreenSnapshot = WidgetSnapshot()
        let justOutsideWindow = start.addingTimeInterval(2 * 60 * 60 + 1)
        lockScreenSnapshot.courses = [
            .init(subject:"Trop tard",room:"",start:justOutsideWindow,end:justOutsideWindow.addingTimeInterval(3600))
        ]
        precondition(lockScreenSnapshot.upcomingWithinTwoHours(at:start) == nil)
        let revealAt = justOutsideWindow.addingTimeInterval(-2 * 60 * 60)
        precondition(lockScreenSnapshot.entryDates(from:start,includeNextCourseVisibilityChanges:true,calendar:calendar).contains(revealAt))
        precondition(lockScreenSnapshot.upcomingWithinTwoHours(at:revealAt)?.subject == "Trop tard")
        lockScreenSnapshot.courses?.append(.init(subject:"En cours",room:"",start:start.addingTimeInterval(-1800),end:start.addingTimeInterval(1800)))
        precondition(lockScreenSnapshot.upcomingWithinTwoHours(at:start)?.subject == "En cours")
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
        for link in [WidgetDestination.planning,.newTask,.grades,.review,.tomorrow,.exams,.homework,.assistant,.tasks,.home,.luma] {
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
