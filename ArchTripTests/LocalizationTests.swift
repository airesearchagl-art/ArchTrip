import Foundation
import Testing
@testable import ArchTrip

struct LocalizationTests {
    private func bundle(_ language: String) throws -> Bundle {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"), "\(language).lproj missing")
        return try #require(Bundle(path: path))
    }

    private func japanese(_ key: String) throws -> String {
        try bundle("ja").localizedString(forKey: key, value: "<missing>", table: "Localizable")
    }

    @Test func japaneseEventTypeLabels() throws {
        let expected = [
            "Flight": "飛行機", "Train": "電車", "Car": "車", "Walk": "徒歩", "Hotel": "ホテル",
            "Business": "業務", "Architecture Visit": "建築見学", "Food": "食事", "Other": "その他",
        ]
        #expect(expected.count == EventType.allCases.count)
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
    }

    @Test func japaneseCoreUIStrings() throws {
        let expected = [
            "Upcoming": "予定の出張", "Past": "過去の出張", "Add Trip": "出張を追加",
            "Travel / Free Time": "移動時間・空き時間", "Settings": "設定", "Language": "言語",
            "Developer Diagnostics": "開発者診断", "Couldn't save changes": "変更を保存できませんでした",
            "Architecture": "建築", "Add to Trip": "出張に追加", "Open in Apple Maps": "Apple Mapsで開く",
            "Visit duration": "見学時間", "This building is no longer available": "この建築は削除されています",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
    }

    /// G6-UX-01: the gap row is labelled "Travel / Free Time", never free time alone. "Free
    /// time" on its own names the tab that suggests buildings (`japaneseFreeTimeStrings`).
    @Test func travelFreeTimeWording() throws {
        #expect(try japanese("Travel / Free Time") == "移動時間・空き時間")
    }

    @Test func japaneseG5RepairStrings() throws {
        let expected = [
            "Events outside the trip dates": "出張期間外の予定があります",
            "Outside the trip dates": "出張期間外の予定",
            "Event dates aren't changed automatically. Edit them individually if needed.": "予定の日付は自動変更されません。必要に応じて個別に編集してください。",
            "Existing building": "既存の建築", "Enter manually": "自由入力する", "Unlink building": "建築のリンクを解除",
            "The building's name is used as the title. Enter the location yourself.": "建築名がタイトルになります。場所は自分で入力してください。",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("%lld events outside the new dates"), 2) == "期間外の予定：2件")
        #expect(String(format: try japanese("New trip dates: %@"), "10月15日 – 10月17日") == "変更後の出張期間：10月15日 – 10月17日")
    }

    @Test func japaneseG6AllDayStrings() throws {
        let expected = [
            "All-day": "終日", "All-day & stays": "終日・滞在情報", "Stay": "宿泊", "Rental car": "レンタカー",
            "Check-in": "チェックイン", "Check-out": "チェックアウト", "Pickup day": "利用開始日", "Return day": "返却日",
            "First day": "開始日", "Last day": "終了日", "No timed events on this day": "この日の時刻付き予定はありません",
            "Shown on each night from check-in until the day before check-out.": "チェックイン日からチェックアウト前日までの各夜に表示します。",
            "Shown on each day from pickup through return.": "利用開始日から返却日までの各日に表示します。",
            "Shown on each day in this range.": "開始日から終了日までの各日に表示します。",
            "All-day events don't count toward Travel / Free Time.": "終日の予定は移動時間・空き時間の計算に含まれません。",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("Check-in %@ · Check-out %@"), "10月15日", "10月17日") == "チェックイン 10月15日・チェックアウト 10月17日")
    }

    /// G6-UX-06: the current-time row and the completed-Event accessibility value.
    @Test func japaneseNowAndCompletedStrings() throws {
        #expect(try japanese("Now") == "現在時刻")
        #expect(try japanese("Completed") == "終了済み")
    }

    /// G6-UX-05: hotel clock-time controls and the derived marker rows.
    @Test func japaneseHotelClockTimeStrings() throws {
        let expected = [
            "Set check-in time": "チェックイン時刻を指定する", "Check-in time": "チェックイン時刻",
            "Set check-out time": "チェックアウト時刻を指定する", "Check-out time": "チェックアウト時刻",
            "Stay times": "宿泊の時刻", "Hotel check-in": "ホテルチェックイン", "Hotel check-out": "ホテルチェックアウト",
            "Shown on the timeline as check-in and check-out markers on their own days. The stay itself stays under All-day & stays.":
                "時刻付きの予定一覧に、それぞれの日のチェックイン・チェックアウトの目印として表示します。宿泊自体は「終日・滞在情報」に残ります。",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("Stay: %@"), "Hotel") == "宿泊：Hotel")
    }

    /// G6-UX-05-RF-Display-01: VoiceOver names the marker row's location and note lines.
    @Test func japaneseEventMarkerDetailStrings() throws {
        #expect(String(format: try japanese("Location: %@"), "Fixture address") == "場所：Fixture address")
        #expect(String(format: try japanese("Note: %@"), "Fixture note") == "メモ：Fixture note")
    }

    /// G6-UX-07: rental car clock-time controls and the derived marker rows; hotel strings unchanged.
    @Test func japaneseRentalCarClockTimeStrings() throws {
        let expected = [
            "Set pickup time": "貸出時刻を指定する", "Pickup time": "貸出時刻",
            "Set return time": "返却時刻を指定する", "Return time": "返却時刻",
            "Rental times": "貸出・返却の時刻", "Rental car pickup": "レンタカー貸出", "Rental car return": "レンタカー返却",
            "Shown on the timeline as pickup and return markers on their own days. The rental car itself stays under All-day & stays.":
                "時刻付きの予定一覧に、それぞれの日の貸出・返却の目印として表示します。レンタカー自体は「終日・滞在情報」に残ります。",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("Rental car: %@"), "Car") == "レンタカー：Car")
        #expect(try japanese("Stay times") == "宿泊の時刻")
        #expect(try japanese("Pickup day") == "利用開始日" && (try japanese("Return day")) == "返却日")
    }

    /// v0.2: Apple Maps place linking, lookup states and the unlink confirmation.
    @Test func japaneseApplePlaceStrings() throws {
        let expected = [
            "Apple Maps place": "Apple Mapsの場所", "Linked to Apple Maps": "Apple Mapsの場所を関連付け済み",
            "Unlink place": "場所を解除", "Unlink this place?": "この場所を解除しますか？",
            "Unlinking shows the stored address and coordinates again.": "解除すると保存済みの住所・座標の表示に戻ります。",
            "Unlinking leaves this building without a location.": "解除すると位置情報なしになります。",
            "Link this place": "この場所を関連付ける", "Confirm place": "候補の確認", "Can't be linked": "関連付けできない候補",
            "This place's ID can't be saved.": "この場所のIDは保存できません。",
            "Only the place's ID is saved. Its name, address and map are fetched from Apple Maps when shown.":
                "保存するのは場所のIDだけです。名称・住所・地図は表示時にApple Mapsから取得します。",
            "The stored address and coordinates aren't used while a place is linked. Unlinking shows them again.":
                "場所を関連付けている間、保存済みの住所・座標は使われません。解除すると再び表示されます。",
            "Search Apple Maps and link a place. Only its ID is saved.": "Apple Mapsを検索して場所を関連付けます。保存するのはIDだけです。",
            "This place ID can't be saved by this version. Unlink the place or update the app.":
                "この場所IDはこのバージョンでは保存できません。場所を解除するか、アプリを更新してください。",
            "Fetching place…": "場所を取得中…", "Place not available offline": "オフラインのため場所を取得できません",
            "Couldn't fetch the place": "場所を取得できませんでした", "Not found in Apple Maps": "Apple Mapsで見つかりません",
            "Retry": "再試行", "Place": "場所", "No location": "位置情報なし",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("A building for this place already exists: %@"), "Fixture") == "同じ場所の建築があります：Fixture")
        #expect(String(format: try japanese("Fetched at %@"), "10:00") == "取得時刻 10:00")
        #expect(String(format: try japanese("%lld buildings are waiting for their place."), 2) == "2件は場所を取得できていません")
        let waiting = try bundle("en").localizedString(forKey: "%lld buildings are waiting for their place.", value: nil, table: "Localizable")
        #expect(String(format: waiting, locale: AppLanguage.english.locale, 1) == "1 building is waiting for its place.")
        // Search no longer sets coordinates, so the old hint is gone.
        #expect(try japanese("No location (search to set one)") == "<missing>")
    }

    /// Place search sections (points of interest / addresses), their own empty and failure
    /// states, the no-ID reason and the note that a Building saves without a place.
    @Test func japanesePlaceSearchStrings() throws {
        let expected = [
            "Places": "施設候補", "Addresses": "住所候補", "Searching…": "検索中…",
            "No places found.": "施設候補はありません。", "No addresses found.": "住所候補はありません。",
            "Couldn't search places.": "施設候補を検索できませんでした。",
            "Couldn't search addresses.": "住所候補を検索できませんでした。",
            "This result can't be linked to a place.": "この検索結果は場所の関連付けに対応していません。",
            "You can save the building without linking a place.": "場所を関連付けなくても、建築名やメモを保存できます。",
            "This place's ID can't be saved.": "この場所のIDは保存できません。",
            "Search for a place or address": "場所名や住所で検索", "Search": "検索",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        // The old wording and the single network message are gone: each section reports its own outcome.
        #expect(try japanese("This place has no ID.") == "<missing>")
        #expect(try japanese("Search needs a network connection. Try again later.") == "<missing>")
    }

    /// RF-03: the Trip deletion screen, its blockers and its failure wording.
    @Test func japaneseTripDeletionStrings() throws {
        let expected = [
            "Delete Trip": "出張を削除", "Delete this trip?": "この出張を削除しますか？",
            "What will be deleted": "削除される項目", "This can't be undone.": "この操作は取り消せません。",
            "Buildings are kept. They're shared across trips.": "建築は削除されません。建築は出張をまたいで共有されています。",
            "Checking the server…": "サーバーの内容を確認中…", "Check again": "再確認", "Deleted": "削除しました",
            "Not in sync with the server (offline, or changes not sent yet). Check the connection and try again once synced.": "サーバーと同期できていません（オフラインまたは未送信の変更）。接続を確認し、同期が終わってからやり直してください。",
            "Can't delete while offline. Connect and try again.": "オフラインのため削除できません。接続してからやり直してください。",
            "The server rejected the deletion.": "サーバーが削除を拒否しました。",
            "No reply from the server. The deletion may still complete once connected. Check again.":
                "サーバーの応答がありません。接続後に削除が完了することがあります。再確認してください。",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("%lld events"), 3) == "予定 3件")
        #expect(String(format: try japanese("Delete trip and %lld events"), 3) == "出張と予定3件を削除")
        #expect(String(format: try japanese("Deleting… %lld of %lld"), 1, 3) == "削除中… 1 / 3")
        #expect(String(format: try japanese("%lld of them can't be read and will be deleted too."), 1) == "うち1件は読み取れない予定ですが、同じく削除されます。")
        #expect(String(format: try japanese("This trip has too many events to delete here (%lld)."), 2_001) == "予定が多すぎるため、この画面では削除できません（2001件）。")
        #expect(try japanese("Deletion stopped after %lld events. The trip stays until all its events are gone.") == "<missing>")
        #expect(try japanese("Deletion stopped.") == "削除を中断しました。")
        #expect(String(format: try japanese("No reply from the server. A sent batch (%lld events and the trip) may still apply once connected."), 101) == "サーバーの応答がありません。送信済みの削除（予定101件と出張）は接続後に適用されることがあります。")
        #expect(String(format: try japanese("No reply from the server. A sent batch (%lld events) may still apply once connected."), 450) == "サーバーの応答がありません。送信済みの削除（予定450件）は接続後に適用されることがあります。")
        #expect(try japanese("The result couldn't be verified on the server. Check again before assuming anything was deleted.") == "削除結果をサーバーで確認できませんでした。再確認するまで削除済みとみなさないでください。")
        #expect(String(format: try japanese("%lld events and the trip are still there after verification."), 5) == "確認後も予定5件と出張が残っています。")
        #expect(String(format: try japanese("%lld events are still there after verification."), 5) == "確認後も予定5件が残っています。")
        #expect(String(format: try japanese("Confirmed deleted: %lld events and the trip"), 900) == "削除確認済み：予定900件と出張")
        #expect(String(format: try japanese("Confirmed deleted: %lld events"), 450) == "削除確認済み：予定450件")
        #expect(try japanese("The trip is deleted. Remaining events are deleted after checking again.") == "<missing>")
        #expect(try japanese("The trip is still there.") == "<missing>")
        #expect(try japanese("Whether the trip is deleted is not confirmed.") == "出張の削除は未確定です。")
        #expect(try japanese("The trip is no longer on the server (verified).") == "出張はサーバー上にありません（確認済み）。")
        #expect(try japanese("The trip is still on the server (last listing).") == "出張はサーバーに残っています（最終確認時点）。")
        #expect(try japanese("The server acknowledged the trip's deletion. Remaining events are deleted after checking again.") == "出張の削除はサーバーが確認済みです。残った予定は再確認後に削除できます。")
        #expect(String(format: try japanese("Delete the %lld remaining events"), 1) == "残った予定1件を削除")
        #expect(try japanese("Trip (deletion in progress)") == "出張（削除を再開）")
        #expect(try japanese("Deletions to finish") == "削除が未完了の出張")
        #expect(String(format: try japanese("Deletion of trip %@… stopped before the server confirmed it."), "abcd1234") == "出張 abcd1234… の削除はサーバー確認の前に止まりました。")
        #expect(try japanese("Resume") == "再開")
        #expect(try japanese("Can't save the deletion record on this device, so the deletion won't start.") == "削除の記録をこの端末に保存できないため、削除を開始しません。")
        #expect(try japanese("The deletion records can't be read. Deletions can't be started.") == "削除記録を読み込めません。削除を開始できません。")
        #expect(try japanese("The record file is kept as it is. Reload to try again.") == "記録ファイルはそのまま保持されています。再読込みでやり直せます。")
        #expect(try japanese("Reload") == "再読込み")
        #expect(try japanese("This deletion is kept in the trip list until the server confirms it, also after a restart.") == "この削除はサーバーが確認するまで出張一覧に残ります（再起動後も）。")
        #expect(try japanese("Check again waits for queued writes, then lists the server; only what is still there can be deleted.") == "再確認では未送信の書込みの完了を待ってからサーバーを再確認し、残っているものだけを削除できます。")
        let one = try bundle("en").localizedString(forKey: "Delete trip and %lld events", value: nil, table: "Localizable")
        #expect(String(format: one, locale: AppLanguage.english.locale, 1) == "Delete trip and 1 event")
        #expect(String(format: one, locale: AppLanguage.english.locale, 2) == "Delete trip and 2 events")
    }

    /// Travel MVP: the travel screen, its point picker, results and failures.
    @Test func japaneseTravelStrings() throws {
        let expected = [
            "Travel between events": "予定間の移動", "From event": "出発側の予定", "To event": "到着側の予定",
            "Points": "地点", "From": "出発地", "To": "到着地", "Pick a candidate": "候補を選ぶ",
            "Pick another point": "別の地点を選ぶ", "Change": "変更",
            "No usable point yet. Pick a candidate for this search.": "地点が未確定です。この検索で使う候補を選んでください。",
            "Only for this search. Not saved.": "この検索にだけ使われます。保存されません。",
            "Mode and time": "手段と時刻", "Transit": "公共交通", "Depart at": "出発時刻", "Arrive by": "到着時刻",
            "Search route": "経路を検索", "Searching route…": "経路を検索中…", "Result": "結果",
            "Shown here only. Nothing from this result is saved to the event or the server.": "この画面の表示のみです。結果は予定にもサーバーにも保存されません。",
            "From Apple Maps, for the time chosen above. Not saved.": "上で選んだ時刻に対する Apple Maps の結果です。保存されません。",
            "Estimated travel time": "所要時間（見込み）", "Distance": "距離", "Departure": "出発", "Arrival": "到着", "Directions": "経路案内",
            "Transit: Apple Maps gives an estimated time only. Open Apple Maps for lines and times.": "公共交通は所要時間の見込みのみです。路線や時刻は Apple Maps で確認してください。",
            "The inputs changed. Search again.": "条件が変わりました。再検索してください。",
            "No route found.": "経路が見つかりません。", "Route search needs a network connection.": "経路検索にはネットワーク接続が必要です。",
            "The route search timed out.": "経路検索がタイムアウトしました。", "Couldn't search the route.": "経路を検索できませんでした。",
            "Pick the place for this search": "この検索で使う地点", "Shows travel options between the events": "予定間の移動時間と経路を調べます",
            "Car": "車", "Walk": "徒歩", "Open in Apple Maps": "Apple Mapsで開く",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
    }

    /// Travel point settings (design v3 §8): the saved point rows, the clear button's two
    /// wordings, the save-state words, the separate save-text step and the limit notices.
    @Test func japaneseTravelPointStrings() throws {
        let expected = [
            "Only the ID of the chosen result, or the search text you typed, is saved. Names, addresses, coordinates, routes and travel times are not.":
                "保存されるのは選んだ候補のIDか、入力した検索語だけです。名称・住所・座標・経路・所要時間は保存しません。",
            "Using the chosen point instead of the building's place": "建築の場所ではなく、選んだ地点を使用中",
            "Back to the building's place": "建築の場所に戻す", "Clear the point setting": "地点設定を解除",
            "Saved point, fetched from its ID": "保存済みの地点（IDから再取得）",
            "Previous search text restored. Pick a candidate again (the candidate itself isn't saved).": "前回の検索語を復元しました。候補を選び直してください（候補は保存されていません）。",
            "The saved point can't be read (invalid format). The building's place is not used automatically.": "保存済みの地点設定を読み込めません（形式が不正）。建築の場所には自動で戻しません。",
            "The saved place ID is longer than this version's limit (128 characters). It can be shown and used for routes, but clear it before saving edits to this event.":
                "保存済みの場所IDがこのバージョンの上限（128文字）を超えています。表示と経路検索には使えますが、この予定の編集を保存するには解除が必要です。",
            "The saved search text is longer than this version's limit (200 characters). Clear it before saving edits to this event.":
                "保存済みの検索語がこのバージョンの上限（200文字）を超えています。この予定の編集を保存するには解除が必要です。",
            "This event's travel point can't be saved by this version. Clear the point setting in the travel screen or update the app.":
                "この予定の地点設定はこのバージョンでは保存できません。移動画面で地点設定を解除するか、アプリを更新してください。",
            "Syncing…": "同期中…", "Saved": "保存完了", "Save failed": "保存失敗",
            "Search text to save": "保存する検索語", "Save and use": "保存して使う", "Use for this search only": "この検索だけに使う",
            "Save the search text?": "検索語を保存しますか？", "Chosen result": "選んだ候補",
            "This result has no ID, so only the search text you type can be saved. Next time it comes back into the search field and you pick a candidate again.":
                "この候補にはIDがないため、保存できるのは入力した検索語だけです。次回は検索語が検索欄に戻り、候補を選び直す必要があります。",
            "The search text is auto-filled and isn't saved. Type the search text yourself to save it.": "検索語は自動入力のため保存されません。保存するには検索語を自分で入力してください。",
            "The search text is too long (200 characters max).": "検索語が長すぎます（200文字まで）。",
            "This result's ID is too long to save. It's used for this search only.": "この候補のIDは長すぎて保存できません。この検索だけに使います。",
            "Only the search text you typed is saved. You'll pick a candidate again next time.": "入力した検索語だけを保存しています。次回は候補を選び直す必要があります。",
            "Pick another point": "別の地点を選ぶ",
            "Used for searching only. What is saved is decided after you pick a result.": "検索にだけ使います。保存される内容は候補を選んだ後に決まります。",
            "Only for this search. Not saved.": "この検索にだけ使われます。保存されません。",
            "Clear this search's candidate": "この検索の候補をクリア",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        // The "for this search" wording of the linked-place button is gone: a pick is kept now.
        #expect(try japanese("Pick another point for this search") == "<missing>")
    }

    /// Free time step 2: pasting a building list and picking each place.
    @Test func japaneseBuildingImportStrings() throws {
        let expected = [
            "Paste a list": "リストを貼り付ける",
            "Pick places": "場所を選ぶ",
            "Paste the list Claude made. Nothing is saved until you add the buildings.": "Claudeが作ったリストを貼り付けてください。「追加」を押すまで、何も保存しません。",
            "Reading the list…": "リストを読み取り中…",
            "This list can't be added": "このリストは追加できません",
            "Nothing was added. Ask Claude to fix the list, then paste it again.": "何も追加していません。Claudeにリストを直してもらい、もう一度貼り付けてください。",
            "Check the contents. After adding, pick each place from Apple Maps.": "内容を確かめてください。追加した後、場所を1件ずつApple Mapsから選びます。",
            "Already registered. It won't be changed.": "登録済みです。上書きしません。",
            "The same building is earlier in this list.": "同じ建築が、このリストの前の方にあります。",
            "A building with this name is registered. Turn this on only if it's a different one.": "同じ名前の建築が登録されています。別の建築のときだけ、オンにしてください。",
            "No address": "住所なし",
            "Copied": "コピーしました",
            "Copy the request for Claude": "Claudeへの頼み方をコピー",
            "No list yet?": "リストがまだないとき",
            "Choose the buildings in a conversation with Claude, then send this request. Copy the list Claude answers with and paste it here. Copying the request replaces what is on the clipboard.": "Claudeとの会話で建築を決めてから、この文を送ってください。返ってきたリストをコピーして、ここに貼り付けます。頼み方をコピーすると、いまコピーしてあるものと入れ替わります。",
            "Can't add yet: not connected to the server": "サーバーとつながっていないため、まだ追加できません",
            "Buildings added on another device may be missing here and would be added twice. Connect to the network and keep this screen open. You can add the list once it's connected.": "別の端末で追加した建築が見えず、二重に追加するおそれがあります。この画面を開いたまま、通信できる状態にしてください。つながると追加できます。",
            "There is no text to paste.": "貼り付ける文字がありません。",
            "The text is too long.": "文字が多すぎます。",
            "This can't be read as a list. Copy only the list, without the text around it.": "リストとして読み取れません。前後の文章を入れず、リストだけをコピーしてください。",
            "This isn't a building list for ArchTrip.": "ArchTrip用の建築のリストではありません。",
            "The list has no buildings.": "リストに建築がありません。",
            "This building can't be read.": "この建築を読み取れません。",
            "City": "街",
            "Pick each place from the Apple Maps results. You can stop here and go on later from the + menu.": "Apple Mapsの候補から、1件ずつ場所を選びます。途中でやめても、＋のメニューから続けられます。",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("Adding %lld of %lld"), 8, 10) == "10件のうち8件を追加")
        #expect(String(format: try japanese("Places picked: %lld of %lld"), 3, 8) == "場所を選んだ建築：3 / 8")
        #expect(String(format: try japanese("The list has %lld buildings. Up to %lld can be added at once."), 120, 100) == "リストに120件の建築があります。1回に追加できるのは100件までです。")
        #expect(String(format: try japanese("Building %lld"), 2) == "2件目")
        #expect(String(format: try japanese("Building %lld in this list has the same name. Turn this on only if it's a different one."), 2) == "このリストの2件目と同じ名前です。別の建築のときだけ、オンにしてください。")
        #expect(String(format: try japanese("This version can't read list format %lld."), 2) == "このバージョンでは、リストの形式2を読み取れません。")
        #expect(String(format: try japanese("Registered: %@"), "架空市") == "登録済み：架空市")
        #expect(String(format: try japanese("Missing: %@"), "街") == "抜けている項目：街")
        #expect(String(format: try japanese("Wrong kind of value: %@"), "竣工年") == "値の種類が違います：竣工年")
        #expect(String(format: try japanese("Too long, out of range or not allowed: %@"), "メモ") == "長すぎる、範囲の外、または使えない値です：メモ")
        #expect(String(format: try japanese("This item can't be in the list: %@"), "visited") == "リストに入れられない項目です：visited")
        #expect(String(format: try japanese("The list can't say where a building is (%@). You pick the place from Apple Maps after adding."), "latitude") == "リストには、建築の位置（latitude）を入れられません。場所は、追加した後にApple Mapsから選びます。")
    }

    @Test func japaneseFreeTimeStrings() throws {
        let expected = [
            "Free time": "空き時間",
            "Buildings not loaded yet": "建築をまだ読み込めていません",
            "Not connected to the server, and no building to visit is stored on this device.": "サーバーとつながっていません。この端末に残っている控えには、見に行く建築がありません。",
            "No buildings to visit": "見に行く建築がありません",
            "Add buildings you want to visit in the Architecture tab.": "「建築」のタブで、見学したい建築を追加してください。",
            "Starting point": "出発地",
            "Change the starting point": "出発地を変える",
            "After the visit": "見学の後",
            "Back to the starting point": "出発地に戻る",
            "Return to the starting point instead": "出発地に戻ることにする",
            "Go on to another place instead": "別の場所へ向かうことにする",
            "Pick the starting point": "出発地を選ぶ",
            "Search for the station or hotel you start from. It isn't saved.": "出発する駅やホテルを検索してください。保存はしません。",
            "Until…": "時刻まで",
            "Until what time today": "今日の何時まで",
            "Time and mode": "時間と移動手段",
            "Find buildings": "行ける建築を探す",
            "Locating the buildings…": "建築の場所を確認中…",
            "The starting point, any other place you go on to, and the buildings are sent to Apple Maps to get the travel times.": "移動時間を調べるため、出発地、見学の後に向かう別の場所、建築の場所をApple Mapsに送ります。",
            "The last answer was cleared because it was old. Search again.": "時間がたったため、前の結果を消しました。もう一度探してください。",
            "Stopped while locating the buildings: no network connection.": "通信できないため、建築の場所の確認を途中で止めました。",
            "Stopped while locating the buildings: too many requests to Apple Maps. Try again in a while.": "Apple Mapsへの問い合わせが多すぎて断られたため、建築の場所の確認を途中で止めました。しばらくしてからお試しください。",
            "That time has already passed today.": "今日のその時刻は、もう過ぎています。",
            "No building is known to fit into this time.": "この時間に収まると分かった建築はありません。",
            "Opening hours aren't included. Check them before you go.": "開館時間は計算に入っていません。行く前に確かめてください。",
            "Opens directions in Apple Maps": "Apple Mapsで経路を開きます",
            "Doesn't fit": "時間に収まらない建築",
            "Travel time unknown": "移動時間が分からない建築",
            "Not checked": "移動時間を調べていない建築",
            "Pick a point": "地点を選ぶ",
        ]
        for (key, value) in expected {
            #expect(try japanese(key) == value, "\(key)")
        }
        #expect(String(format: try japanese("Buildings that fit, if you leave at %@"), "14:05") == "14:05に出発して行ける建築")
        #expect(String(format: try japanese("Tap a building for directions in Apple Maps. The time left includes %lld minutes to spare."), 10) == "建築を押すと、Apple Mapsの経路が開きます。残り時間には、余裕の10分を含みます。")
        #expect(String(format: try japanese("%lld min short"), 7) == "7分足りません")
        #expect(String(format: try japanese("Checking travel times, nearest first: %lld done"), 3) == "近い順に移動時間を確認中：3件済み")
        #expect(String(format: try japanese("Farther away, not checked: %lld"), 2) == "これより遠く、調べていない：2件")
        #expect(String(format: try japanese("The search goes from near to far and ends once %lld buildings fit, %lld were checked, or Apple Maps stops answering."), 5, 15) == "近い順に調べ、5件が収まるか、15件を調べるか、Apple Mapsが応答しなくなると止まります。")
        #expect(String(format: try japanese("Place found, travel time not checked: %lld"), 2) == "場所は分かり、移動時間を調べていない：2件")
        #expect(String(format: try japanese("Place not picked yet: %lld"), 3) == "場所が未選択：3件")
        #expect(String(format: try japanese("Place couldn't be fetched: %lld"), 3) == "場所を取得できない：3件")
        #expect(String(format: try japanese("Too far for this time: %lld"), 3) == "この時間では遠すぎる：3件")
        #expect(String(format: try japanese("The visit alone takes too long: %lld"), 3) == "見学だけで時間を超える：3件")
        #expect(String(format: try japanese("%lld min there, %lld min visit, %lld min back"), 12, 40, 13) == "行き12分、見学40分、戻り13分")
        #expect(String(format: try japanese("%lld min there, %lld min visit, %lld min to the next place"), 12, 40, 13) == "行き12分、見学40分、次の場所まで13分")
        #expect(String(format: try japanese("%lld min left"), 55) == "残り55分")
    }

    @Test func japaneseFormatStringsKeepSpecifiers() throws {
        #expect(String(format: try japanese("%lld hr %lld min"), 2, 30) == "2時間30分")
        #expect(String(format: try japanese("%lld min"), 45) == "45分")
    }

    @Test func englishPluralization() throws {
        let format = try bundle("en").localizedString(forKey: "%lld items couldn't be loaded", value: nil, table: "Localizable")
        #expect(String(format: format, locale: AppLanguage.english.locale, 1) == "1 item couldn't be loaded")
        #expect(String(format: format, locale: AppLanguage.english.locale, 3) == "3 items couldn't be loaded")
    }

    @Test func appIconIsConfigured() throws {
        let icons = try #require(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let primary = try #require(icons["CFBundlePrimaryIcon"] as? [String: Any])
        #expect(primary["CFBundleIconName"] as? String == "AppIcon")
    }
}
