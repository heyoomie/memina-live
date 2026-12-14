import Foundation

/// A fictional, repeatable two-month history kept exclusively in the in-memory demo store
/// Times, identities, metrics and source-linked plans are generated together
/// Demo titles and concise recaps use English; transcript languages remain authentic
@MainActor
enum ProfileDemo {
    struct Content {
        var people: [PersonProfile]
        var voices: [UnassignedVoice]
        var talks: [ProfileTalk]
        var plans: [ProfilePlan]
        var metrics: [ConversationMetric] {
            talks.map { ConversationMetric(id: $0.id, voiceIDs: $0.voiceIDs, duration: $0.duration) }
        }
    }

    static func make(now: Date, calendar: Calendar = .current, historyDays: Int = 60) -> Content {
        var people = makePeople()
        var talks: [ProfileTalk] = []
        var plans: [ProfilePlan] = []
        let today = calendar.startOfDay(for: now)
        for age in (0..<max(1, historyDays)).reversed() {
            guard let day = calendar.date(byAdding: .day, value: -age, to: today),
                  let ordinal = calendar.ordinality(of: .day, in: .era, for: day) else { continue }
            var random = Random(state: UInt64(ordinal) &* 7919 &+ 413)
            // Recording history has quiet days, lunch breaks and ordinary working hours.
            if ordinal % 11 == 0 { continue }
            let weekend = calendar.isDateInWeekend(day)
            let count = ordinal % 13 == 0 ? random.int(1...2) : random.int(weekend ? 1...4 : 3...7)
            var minute = random.int(weekend ? 570...690 : 495...600)
            let phase = (ordinal / 15) % 4
            var recordedSeconds = 0.0
            var used = Set<Int>()
            for index in 0..<count {
                let pool = weekend || minute > 18 * 60 ? Array(12..<stories.count) : Array(0..<18)
                let available = pool.filter { !used.contains($0) }
                let storyIndex = random.pick(available.isEmpty ? pool : available)
                used.insert(storyIndex)
                let story = stories[storyIndex]
                let durationMinutes: Int
                switch random.int(0...19) {
                case 0 where index == 0 && ordinal % 17 == 0: durationMinutes = random.int(60...75)
                case 0...5: durationMinutes = random.int(1...6)
                case 6...16: durationMinutes = random.int(7...24)
                default: durationMinutes = random.int(30...55)
                }
                let duration = Double(durationMinutes * 60 + random.int(0...55))
                // Sequential recordings cannot overlap on the same fictional bracelet
                guard minute + Int(ceil(duration / 60)) <= 22 * 60,
                      recordedSeconds + duration <= 4 * 3600,
                      let start = calendar.date(bySettingHour: minute / 60, minute: minute % 60,
                                                second: random.int(0...59), of: day) else { break }
                if start.addingTimeInterval(duration) > now.addingTimeInterval(-90) { break }
                let id = stableID(2, ordinal * 100 + index)
                let participants = story.people.map { people[$0] }
                var voices = participants.compactMap { $0.voiceProfileIDs.first }
                let hasUnknown = index > 1 && random.int(0...13) == 0
                if hasUnknown { voices.append(stableID(1, 100 + random.int(0...2))) }
                let overlap = voices.count > 1 && random.int(0...5) == 0
                let lines = transcript(story, voices: voices, duration: duration, idBase: ordinal * 10_000 + index * 100,
                                       phase: phase, random: &random, overlap: overlap, unknown: hasUnknown)
                talks.append(ProfileTalk(id: id, title: story.titles[phase], startedAt: start, duration: duration,
                    voiceIDs: voices, participantCount: voices.count + 1, languages: [story.language],
                    summary: story.summaries[phase], transcript: lines, isTranscriptExcerpt: true,
                    summaryStatus: "completed", isBookmarked: (ordinal + index) % 17 == 0))
                if index % 3 == 0 {
                    let isRecent = age < 3
                    let status = random.int(0...9)
                    let confirmed = isRecent ? status >= 6 : status >= 2
                    let done = !isRecent && confirmed && status >= 4
                    let date = status == 0 ? nil : calendar.date(byAdding: .day, value: random.int(1...4), to: start)
                    let isMeeting = story.meeting && status % 3 == 0
                    plans.append(ProfilePlan(id: stableID(4, ordinal * 100 + index),
                        kind: isMeeting ? .meeting : .task, personIDs: participants.map(\.id),
                        title: isMeeting ? story.titles[phase] : story.actions[phase], date: date, location: isMeeting ? story.place : "",
                        notes: story.replies[phase], isDone: done, isConfirmed: confirmed,
                        sourceTalkID: id, dismissedAt: !confirmed && !isRecent ? start.addingTimeInterval(1800) : nil))
                }
                recordedSeconds += duration
                minute += Int(ceil(duration / 60)) + random.int(index % 3 == 1 ? 70...150 : 25...85)
            }
        }
        talks.sort { $0.startedAt > $1.startedAt }
        if let source = talks.first, let due = calendar.date(bySettingHour: 23, minute: 59, second: 0, of: today) {
            let participants = people.filter { source.includes($0) }
            plans += [
                ProfilePlan(id: stableID(5, 0), kind: .task, personIDs: [],
                    title: "Review the latest conversation notes", date: due,
                    notes: "Check the notes from \(source.title) and flag anything that still needs a follow-up.",
                    isConfirmed: true, sourceTalkID: source.id, requestedByPersonID: participants.first?.id,
                    taskImportanceTenths: 89),
                ProfilePlan(id: stableID(5, 1), kind: .task, personIDs: participants.map(\.id),
                    title: "Share the follow-up with the team", date: due,
                    notes: "Send the agreed next steps and confirm who owns each one.",
                    isConfirmed: true, sourceTalkID: source.id, requestedByPersonID: participants.last?.id,
                    taskImportanceTenths: 61)
            ]
        }
        for index in people.indices {
            people[index].lastConversationAt = talks.first { $0.includes(people[index]) }?.startedAt
        }
        let voices = (0..<3).compactMap { index -> UnassignedVoice? in
            let id = stableID(1, 100 + index)
            guard let talk = talks.first(where: { $0.voiceIDs.contains(id) }) else { return nil }
            return UnassignedVoice(id: id, number: index + 1, languages: talk.languages,
                lastConversationAt: talk.startedAt, avatar: AvatarRecipe(voiceID: id, palette: [.iris, .rose, .moss][index]))
        }
        return Content(people: people, voices: voices, talks: talks, plans: plans)
    }

    private static func makePeople() -> [PersonProfile] {
        let roster: [(String, String, String, AvatarPalette)] = [
            ("Alex", "Morgan", "Design team", .ocean), ("Maya", "Chen", "University", .jade),
            ("Leo", "Santos", "Project partner", .ember), ("Nina", "Volkova", "Close friend", .iris),
            ("Sam", "Rivera", "Engineering team", .moss), ("Emma", "Wilson", "Flatmate", .rose),
            ("Daniel", "Kim", "Running club", .ocean), ("Olivia", "Reed", "Product mentor", .ember),
            ("Max", "Petrov", "Childhood friend", .jade), ("Sofia", "Costa", "Study group", .iris),
            ("Tom", "Bennett", "Music and weekends", .moss), ("Anna", "Volkova", "Family", .rose)
        ]
        var people = roster.enumerated().map { index, item in
            let voice = stableID(1, index)
            return PersonProfile(id: stableID(0, index), voiceProfileIDs: [voice], firstName: item.0,
                lastName: item.1, relationship: item.2, languages: [index == 3 || index == 8 || index == 11 ? .russian : .english],
                isFavorite: [0, 3, 5, 11].contains(index), avatar: AvatarRecipe(voiceID: voice, palette: item.3))
        }
        // Retain hidden legacy memberships for migration/editing compatibility
        people[0].groups = [PersonGroup.suggestions[0], PersonGroup.suggestions[3]]
        people[1].groups = [PersonGroup.suggestions[3], PersonGroup.suggestions[4]]
        people[2].groups = [PersonGroup.suggestions[1]]
        return people
    }

    private static func transcript(_ story: Story, voices: [UUID], duration: TimeInterval, idBase: Int,
                                   phase: Int, random: inout Random, overlap: Bool, unknown: Bool) -> [ProfileTranscriptLine] {
        let count = duration < 180 ? 4 : random.int(7...13)
        let russian = story.language == .russian
        let openings = russian ? ["Слушай, есть минутка", "Давай сверимся, пока не забыли", "Я как раз хотел это обсудить"]
            : ["Have you got a minute", "Let us catch up before we forget", "I was just about to ask you about this"]
        let followups = russian ? ["А если не успеем, какой у нас запасной вариант", "Подожди, я запишу, чтобы не потерять", "Да, так намного понятнее", "Тогда давай пока оставим этот вариант"]
            : ["What is our backup if that does not work", "Wait, let me remember that", "That makes much more sense now", "Let us keep that option for now"]
        let closing = russian ? "Хорошо, договорились, потом ещё сверимся" : "Sounds good, let us check in again after that"
        return (0..<count).map { index in
            var offset = Double(index) / Double(count) * max(1, duration - 4)
            if overlap && index == count - 2 { offset = Double(index - 1) / Double(count) * max(1, duration - 4) + 0.5 }
            let voice: UUID? = index % 2 == 0 ? nil : voices[(index / 2) % voices.count]
            let text: String
            switch index {
            case 0: text = random.pick(openings)
            case 1: text = story.replies[phase]
            case 2: text = story.question
            case 3: text = story.detail
            case count - 1: text = closing
            default: text = random.pick(followups)
            }
            let isUnknown = unknown && voice == voices.last
            return ProfileTranscriptLine(id: stableID(3, idBase + index), offset: offset, voiceID: voice,
                text: text, isHighlighted: index == 1, endOffset: min(duration, offset + Double(random.int(2...8))),
                speakerLabel: isUnknown ? "Unknown voice" : nil, identityStatus: isUnknown ? "unknown" : "matched",
                overlap: overlap && (index == count - 3 || index == count - 2) ? true : nil,
                overlapResolved: overlap && (index == count - 3 || index == count - 2) ? false : nil,
                // Like the server's recovered speech: an unknown voice whose words need a check.
                needsReview: isUnknown && index == 3 ? true : nil)
        }
    }

    private struct Story {
        let people: [Int]
        let titles: [String]
        let summaries: [String]
        let replies: [String]
        let actions: [String]
        let question: String
        let detail: String
        var meeting = false
        var place = ""
        var language: ConversationLanguage = .english
    }

    private static func stableID(_ namespace: Int, _ value: Int) -> UUID {
        UUID(uuidString: String(format: "D%07X-0000-4000-8000-%012llX", namespace, Int64(value)))!
    }

    private struct Random {
        var state: UInt64
        mutating func int(_ range: ClosedRange<Int>) -> Int {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return range.lowerBound + Int((state >> 32) % UInt64(range.count))
        }
        mutating func pick<T>(_ values: [T]) -> T { values[int(0...(values.count - 1))] }
    }

    private static let stories: [Story] = [
        Story(people: [0, 4], titles: ["Choosing the first prototype", "The strap feels too stiff", "Testing the smaller case", "A prototype we can wear all day"],
            summaries: ["Discussed comparing three prototype shapes", "Found the strap still catches on sleeves", "Preferred the smaller case with a revised mic opening", "Reported a comfortable commute with the prototype"],
            replies: ["Bring three case shapes to the review so we can compare them on a wrist", "The edges are comfortable but the strap still catches on a sleeve", "The smaller case is better, let us move the microphone opening", "I wore it through the whole commute and almost forgot it was there"],
            actions: ["Compare three case shapes", "Try a softer strap", "Move the microphone opening", "Collect the last wear-test notes"],
            question: "What would you change before we print another one", detail: "Keep the current dimensions in the notes so we do not lose the comparison"),
        Story(people: [1, 9], titles: ["Planning the campus demo", "A rehearsal that ran too long", "Fixing the presentation order", "The questions after demo day"],
            summaries: ["Planned a shorter live demo for the ten-minute slot", "Suggested opening the demo with a real conversation", "Proposed splitting the introduction and product demo", "Collected questions about overlapping voices"],
            replies: ["We have ten minutes including questions, so the live part needs to be short", "The introduction took half the slot, we should start with a real conversation", "Let Maya do the introduction and I will show the saved plan", "Most people asked what happens when two people talk at once"],
            actions: ["Book a rehearsal room", "Cut the opening slides", "Rehearse the product demo", "Collect the audience questions"],
            question: "Who is taking the questions at the end", detail: "We should have a recording ready in case the room is too noisy", meeting: true, place: "Campus studio"),
        Story(people: [2], titles: ["The first project budget", "Shipping costs more than the parts", "One supplier instead of three", "Receipts and the next batch"],
            summaries: ["Scoped the budget to two working prototypes", "Considered combining orders to reduce shipping costs", "Found a supplier for both parts and the connector", "Filed receipts and listed the missing parts"],
            replies: ["Let us price only the parts we need for the first two working samples", "The order is cheap until shipping is added, maybe we can combine it", "This supplier has the connector too, so we can make one order", "I put the receipts in the shared folder and marked what is still missing"],
            actions: ["Compare component prices", "Check combined shipping", "Confirm the connector size", "Update the prototype budget"],
            question: "Do we need spare parts in the same order", detail: "Two extras would save us another week if we damage one"),
        Story(people: [0, 7], titles: ["Who would use this every day", "Interview notes over coffee", "The feature nobody asked for", "What the first testers kept using"],
            summaries: ["Focused interviews on forgotten conversations", "Heard about promises forgotten after meetings", "Prioritized finding agreements over another dashboard", "Saw testers return to the conversation timeline"],
            replies: ["Ask about the last thing they forgot after a conversation, not whether they like the idea", "Three people mentioned promises they made on the way out of a meeting", "Nobody needs another dashboard if the actual agreement is hard to find", "The testers returned to the conversation timeline more than anything else"],
            actions: ["Write five interview questions", "Sort the interview notes", "Simplify the first screen", "Review the tester feedback"],
            question: "Which example felt like an actual recurring problem", detail: "Keep the quotes separate from our interpretation", meeting: true, place: "Corner coffee shop"),
        Story(people: [4], titles: ["The upload stopped halfway", "Trying a smaller audio chunk", "A retry after the train tunnel", "The sync finally caught up"],
            summaries: ["The upload stopped but the local recording was safe", "Discussed smaller chunks with a stable recording ID", "Proposed resuming from the last acknowledged chunk", "Sync recovered without duplicate conversations"],
            replies: ["The local file is intact, but the connection went away before the upload completed", "Small chunks recover faster, we need to keep the recording ID stable", "We should resume from the last acknowledged chunk after the connection returns", "The queue drained when Wi-Fi came back and there were no duplicate talks"],
            actions: ["Reproduce the interrupted upload", "Test smaller upload chunks", "Check reconnect handling", "Review the sync logs"],
            question: "Can we reproduce it without deleting the original recording", detail: "Use a separate test copy and switch airplane mode on halfway through"),
        Story(people: [1, 9], titles: ["Dividing the research reading", "Comparing our notes", "The missing citation", "Submitting the group report"],
            summaries: ["Proposed splitting the paper reading", "Found conflicting sample sizes in the notes", "Identified a missing citation", "Uploaded the final report and discussed saving comments"],
            replies: ["I will read the methods section if you take the discussion", "Our notes disagree on the sample size, let us check the original table", "There is one source missing from the comparison paragraph", "The final version is uploaded, but let us save a copy of the comments"],
            actions: ["Read the methods section", "Verify the sample size", "Add the missing citation", "Save the final report"],
            question: "Are we still meeting in the library after lunch", detail: "The quiet room upstairs should be free by two", meeting: true, place: "University library"),
        Story(people: [0], titles: ["Sketches on the cafe table", "Too many buttons on one screen", "Reading the transcript on the bus", "Small changes before the review"],
            summaries: ["Discussed showing the day clearly on Home", "Suggested moving secondary actions inside the talk", "Kept speaker names close to timestamps", "Proposed checking long titles and large text"],
            replies: ["The first screen should tell me what happened today without making me explore every tab", "The secondary actions can wait until the conversation is open", "The speaker name needs to stay close to the timestamp", "Let us check the longest title and the largest text size before we call it done"],
            actions: ["Sketch the day overview", "Reduce secondary actions", "Review transcript spacing", "Check long titles and large text"],
            question: "Can we see this with a real week of activity", detail: "Empty cards hide the layout problems, use uneven data"),
        Story(people: [2, 4], titles: ["Battery estimates on a napkin", "Measuring a recording session", "The unexpected current spike", "Charging before a field test"],
            summaries: ["Distinguished battery estimates from measurements", "Discussed logging the setup with each measurement", "Traced the current spike to audio transfer", "Requested charging both units before the field test"],
            replies: ["We should label the estimate clearly until we have a measurement", "Log the duration and the board setup with every reading", "The spike happened during transfer, not while the microphone was idle", "Charge both test units and put the cable in the bag tonight"],
            actions: ["Prepare a measurement sheet", "Repeat the power measurement", "Inspect the transfer trace", "Charge the test units"],
            question: "Were both tests using the same settings", detail: "The second run had a different radio interval, so we cannot compare them directly"),
        Story(people: [7], titles: ["A mentor asks the hard question", "What counts as a useful outcome", "A smaller first launch", "Looking back at the pilot"],
            summaries: ["Discussed what a useful pilot outcome would be", "Proposed measuring returned-to agreements", "Suggested starting with one small test team", "Discussed keeping critical pilot feedback"],
            replies: ["What can a tester do after the conversation that they could not do before", "Count saved agreements that people actually returned to, not screens opened", "Pick one team and make their whole week work before inviting everyone", "Keep the inconvenient feedback too, it is more useful than the compliments"],
            actions: ["Define a useful pilot outcome", "Review saved agreements", "Choose the first test team", "Write up the pilot learnings"],
            question: "What would make us decide to change direction", detail: "Agree on that before we look at the results", meeting: true, place: "Studio kitchen"),
        Story(people: [4, 0], titles: ["Two voices in the same room", "The noisy kitchen recording", "Comparing the separated tracks", "One voice is still missing"],
            summaries: ["Proposed a clean recording before testing overlap", "Found part of the quieter voice was missing", "Requested checking original and separated audio", "Chose uncertainty over a confident speaker label"],
            replies: ["Take turns first so we have a clean comparison before the overlapping part", "The extractor kept the louder voice and missed part of the quiet reply", "Listen to the source as well as the separated version before assigning a name", "Mark the uncertain section instead of giving it a confident speaker label"],
            actions: ["Record a clean comparison", "Check the noisy sample", "Listen to both separated tracks", "Review the uncertain passage"],
            question: "Did the words disappear before or after separation", detail: "Keep the original audio so we can answer that later"),
        Story(people: [1], titles: ["A timetable clash", "Switching the lab slot", "A quick explanation before class", "The exam is closer than it looked"],
            summaries: ["Suggested Thursday to avoid a timetable clash", "Offered to ask about switching the lab slot", "Explained changing one variable at a time", "Suggested practising exam questions together"],
            replies: ["The lab overlaps with the project meeting, can we move our meeting to Thursday", "There is a free morning slot, I will ask if we can swap", "Start with the simple example and then change one variable at a time", "Let us do the practice questions together instead of rereading everything"],
            actions: ["Move the project meeting", "Confirm the lab swap", "Send the worked example", "Work through practice questions"],
            question: "Do we have the same version of the timetable", detail: "The room changed yesterday but the old PDF is still in the chat", meeting: true, place: "Campus"),
        Story(people: [2, 7], titles: ["Preparing a short pitch", "The slide with too many numbers", "Practising without the slides", "Following up after the pitch"],
            summaries: ["Discussed opening the pitch with a lost agreement", "Requested sources for the numbers in the pitch", "Focused on explaining the product without slides", "Suggested sending a short follow-up recap"],
            replies: ["Start with one person losing one useful agreement after a busy day", "The numbers need a source and an explanation, otherwise remove them", "If the story only works with the slide, we have not made it clear enough", "Send the short recap and ask which part they want to discuss next"],
            actions: ["Draft the opening story", "Check the numbers on the slide", "Practise the pitch out loud", "Prepare a follow-up draft"],
            question: "What is the one thing they should remember", detail: "A conversation should lead to something the user can act on"),
        Story(people: [5], titles: ["Breakfast and a missing key", "The fridge is nearly empty", "Dinner with whatever is left", "Sorting the flat for the weekend"],
            summaries: ["Located the spare key in the drawer", "Offered to pick up vegetables on the way home", "Suggested using the mushrooms for dinner", "Proposed splitting the kitchen and recycling chores"],
            replies: ["Your spare key is in the drawer, I moved it when I cleaned the table", "We have rice but no vegetables, I can stop at the shop on the way back", "Let us use the mushrooms tonight before they go bad", "I will do the kitchen if you deal with the recycling"],
            actions: ["Put the spare key back", "Pick up vegetables", "Use the mushrooms for dinner", "Take out the recycling"],
            question: "What time will you be home tonight", detail: "Probably later than usual, so do not wait for me to eat"),
        Story(people: [3], titles: ["A change of plans tonight", "Coffee between errands", "A walk instead of a film", "Finally catching up"],
            summaries: ["Suggested meeting at the park after a delay", "Suggested a quick coffee before class", "Suggested a walk instead of a film", "Discussed meeting in person more often"],
            replies: ["Я задерживаюсь минут на двадцать, давай встретимся сразу у парка", "У меня окно до следующей пары, можем быстро выпить кофе", "Билеты почти закончились, давай просто пройдёмся и нормально поговорим", "Надо чаще так выбираться, а не только писать друг другу ночью"],
            actions: ["Уточнить время встречи", "Выбрать кафе рядом", "Встретиться у парка", "Договориться о следующей прогулке"],
            question: "Ты пешком придёшь или на метро", detail: "На метро, но выйду на одну станцию раньше", meeting: true, place: "У входа в парк", language: .russian),
        Story(people: [6], titles: ["An easy run that was not easy", "Changing the running route", "A rainy morning at the track", "Signing up for the weekend race"],
            summaries: ["Suggested slowing down after a fast first lap", "Proposed a park loop around the closed riverside path", "Suggested warming up while waiting for the rain", "Proposed meeting at the entrance before the race"],
            replies: ["Let us slow down on the next lap, I started much too fast", "The riverside path is closed, we can loop around the park instead", "We can do a short warmup under the roof and see if the rain stops", "The start is earlier than I expected, we should meet by the entrance"],
            actions: ["Plan an easier training run", "Check the park route", "Pack a dry running layer", "Confirm the race meeting point"],
            question: "Are you running again on Saturday", detail: "Yes, but a shorter distance if my legs still feel like this", meeting: true, place: "Park entrance"),
        Story(people: [8, 3], titles: ["Where to go this weekend", "Missing our turn", "Taking the train instead", "Photos from the trip"],
            summaries: ["Suggested a simple day trip to the water", "Noticed a missed turn and considered another route", "Preferred the train to avoid parking", "Offered to share the trip photos that evening"],
            replies: ["Давайте без сложного маршрута, просто выберемся к воде на день", "Кажется, надо было повернуть раньше, но отсюда тоже можно пройти", "На электричке спокойнее, не придётся думать о парковке", "Я вечером скину фотографии в общую папку, там есть смешные"],
            actions: ["Выбрать маршрут на выходные", "Сохранить точку встречи", "Проверить расписание электричек", "Собрать фотографии поездки"],
            question: "Еду с собой берём или найдём что-нибудь на месте", detail: "Лучше хотя бы воду и бутерброды взять заранее", meeting: true, place: "У вокзала", language: .russian),
        Story(people: [10, 5], titles: ["Choosing something to watch", "The film we argued about", "A new band in a tiny venue", "Making a shared playlist"],
            summaries: ["Wanted a film under two hours", "Discussed liking the film ending", "Enjoyed a clear view of the stage from the back", "Requested adding a song to the shared playlist"],
            replies: ["Anything under two hours is fine, I do not want another very late night", "I liked the ending, even though it did not explain every little thing", "The room was small but we could actually see the stage from the back", "Add the song you played yesterday, I still have it stuck in my head"],
            actions: ["Choose a film for Friday", "Send the film recommendation", "Check the next concert date", "Add songs to the shared playlist"],
            question: "Who else is coming with us", detail: "Sam might join after dinner if work finishes on time", meeting: true, place: "Living room"),
        Story(people: [11], titles: ["How the week went", "A quick visit home", "A recipe from memory", "Sunday dinner with family"],
            summaries: ["Checked how the project was affecting sleep", "Invited a visit home after class", "Shared the order of steps for the family recipe", "Invited everyone to dinner at six"],
            replies: ["Ты хоть высыпаешься с этим проектом, или опять всё доделываешь ночью", "Заезжай после занятий, я как раз буду дома", "Сначала лук, потом всё остальное, а огонь не делай слишком сильным", "Приходите к шести, раньше всё равно не успею приготовить"],
            actions: ["Позвонить после занятий", "Заехать домой", "Записать семейный рецепт", "Уточнить кто будет на ужине"],
            question: "Может, что-нибудь купить по дороге", detail: "Только хлеб, остальное уже есть", meeting: true, place: "Дома", language: .russian),
        Story(people: [5, 10], titles: ["Cooking for more people than planned", "A recipe without the right spices", "Washing up and talking too long", "The next shared dinner"],
            summaries: ["Checked there was enough pasta for two more guests", "Suggested smoked paprika as a substitute", "Noticed the washing-up was still unfinished", "Proposed a dinner where everyone brings a dish"],
            replies: ["Two more people are coming, there should still be enough pasta", "Use the smoked paprika, it will taste different but it should work", "We have been standing here for an hour and the dishes are still not done", "Let us ask everyone to bring one thing instead of cooking all afternoon"],
            actions: ["Check portions for dinner", "Save the adapted recipe", "Finish the kitchen cleanup", "Agree what everyone will bring"],
            question: "Does anyone need a vegetarian option", detail: "Keep the sauce separate and everyone can choose"),
        Story(people: [8], titles: ["Five minutes outside", "A broken bicycle", "The repair shop nearby", "Back on the bike"],
            summaries: ["Asked to wait outside while getting the keys", "Reported the bike chain slipping uphill", "Suggested visiting the repair shop in the morning", "Reported that the repaired gears worked properly"],
            replies: ["Я только ключи заберу и выйду, подожди у подъезда", "Цепь слетает именно когда начинаю ехать в горку", "Там принимают без записи, но лучше прийти с утра", "Теперь переключается нормально, надо было раньше отнести"],
            actions: ["Вернуть запасной замок", "Проверить велосипедную цепь", "Зайти в мастерскую", "Договориться о велопрогулке"],
            question: "Инструменты у тебя остались", detail: "Да, маленький набор лежит в рюкзаке", language: .russian),
        Story(people: [9, 1], titles: ["Studying in a crowded cafe", "A problem we solved three ways", "The night before the deadline", "Taking a break after submission"],
            summaries: ["Suggested moving upstairs to study in a quieter spot", "Compared solutions and found a shorter approach", "Prioritized checking the conclusion before the deadline", "Suggested a laptop-free lunch after submission"],
            replies: ["It is too loud here to concentrate, let us find a table upstairs", "The answers match but the second approach is much shorter", "We need to stop adding examples and check the conclusion", "No laptops for an hour, we have earned a proper lunch"],
            actions: ["Find a quiet study table", "Compare the solution methods", "Proofread the conclusion", "Plan lunch after submission"],
            question: "Can you show me where I went wrong", detail: "The assumption changes in the second step, that is the bit to check"),
        Story(people: [3, 8, 10], titles: ["A big group around one table", "A birthday without surprises", "Who will pick up the cake", "Talking about last night"],
            summaries: ["Discussed booking a table for eight", "Planned to keep the birthday surprise out of the group chat", "Offered to collect the cake after four", "Suggested gathering earlier next time"],
            replies: ["Нас получается восемь, надо заранее спросить про большой стол", "Главное случайно не рассказать ему план в общем чате", "Я могу забрать торт после четырёх, если кто-нибудь встретит меня", "В следующий раз надо раньше собираться, а то опять разошлись за полночь"],
            actions: ["Уточнить количество гостей", "Согласовать план отдельно", "Забрать торт", "Собрать фотографии вечера"],
            question: "А кто точно уже подтвердил", detail: "Пока шестеро, остальные обещали ответить вечером", meeting: true, place: "Кафе у метро", language: .russian),
        Story(people: [6, 4], titles: ["A long walk after work", "Getting lost in a new neighbourhood", "Coffee before the last train", "Plans we made on the way home"],
            summaries: ["Suggested walking a few stops after work", "Discussed the route toward the station", "Considered a takeaway coffee before the train", "Suggested choosing a date for another walk"],
            replies: ["Let us walk a few stops, I have been sitting down all day", "This street should come out near the station, unless I remembered it wrong", "We have twenty minutes, enough for a takeaway if there is no queue", "We keep saying we should do this more often, so let us choose a day now"],
            actions: ["Save the walking route", "Mark the cafe on the map", "Check the last train", "Pick a day for the next walk"],
            question: "Do you need to be home at a particular time", detail: "Not really, I just need to pick up a parcel before the shop closes"),
        Story(people: [7, 0, 2], titles: ["A messy list of ideas", "Picking one thing to finish", "The plan changes after feedback", "A calmer plan for next week"],
            summaries: ["Proposed listing ideas before deciding priorities", "Identified the prototype review as the next blocker", "Suggested keeping what worked after feedback", "Proposed leaving a free afternoon next week"],
            replies: ["Write everything down first, we can decide what matters after lunch", "The prototype review is the only thing that actually blocks the next step", "Let us keep the part that worked and stop defending the rest", "Leave a free afternoon this time, there is always something unexpected"],
            actions: ["Sort the idea list", "Finish the prototype review", "Update the plan after feedback", "Choose next week priorities"],
            question: "What can wait without making anyone else wait", detail: "The extra slides can wait, the test recording cannot", meeting: true, place: "Studio"),
    ]
}
