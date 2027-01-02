import Foundation

/// What the user sends to Claude at the end of a conversation about buildings, so that the
/// answer can be pasted here. Japanese whatever the app's language is: it asks for a list
/// written in Japanese. The names and limits come from what `BuildingListReader` accepts,
/// and the example is made up.
nonisolated enum BuildingListRequest {
    static let example = """
        {
          "\(BuildingListReader.formatKey)": \(BuildingListReader.supportedFormat),
          "\(BuildingListReader.buildingsKey)": [
            {
              "name": "架空図書館",
              "architect": "架空設計事務所",
              "completedYear": 2001,
              "city": "架空市",
              "visitMinutes": 40,
              "priority": 3,
              "note": "開館時間の注意と、調べたページ"
            }
          ]
        }
        """

    static let text = """
        ここまでの会話で決めた建築を、ArchTripに貼り付けるリストにしてください。
        返事は、次の形のJSONを入れたコードブロック1つだけにして、前後に文章を書かないでください。

        ```json
        \(example)
        ```

        - 例の建築は架空です。リストには入れず、決めた建築だけを入れてください。
        - name（建築の名前）とcity（街の名前）は必ず書いてください。
        - cityには都道府県を付けず、同じ街はいつも同じ書き方にしてください。
        - architect（設計者）、completedYear（竣工年）、visitMinutes（見学の分数、\(range(Building.visitMinutesRange))）、\
        priority（優先度、\(range(Building.priorityRange))で大きいほど高い）、note（メモ）は、分からなければ項目ごと省いてください。
        - completedYear、visitMinutes、priorityは、引用符を付けずに整数で書いてください。
        - 緯度、経度、場所のIDなど、例にない項目は入れないでください。
        - 1つのリストに入れるのは\(BuildingListReader.maxBuildings)件までです。
        """

    private static func range(_ range: ClosedRange<Int>) -> String {
        "\(range.lowerBound)〜\(range.upperBound)"
    }
}
