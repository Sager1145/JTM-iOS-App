import Foundation
import RailCore

/// Journey-group sentences. Namespaced so `title` and `name` stay isolated
/// from every other screen. ``AppLocalization/text(_:params:fallback:)`` reads
/// them from ``AppStrings/table``.
enum JourneyGroupStrings {
    static let table: AppStrings.Table = [
        "ios.journeyGroup.destination": [
            .en: "Add to group", .ja: "グループに追加", .zhHans: "加入行程组", .zhHant: "加入行程組",
        ],
        "ios.journeyGroup.noAdditional": [
            .en: "None", .ja: "追加しない", .zhHans: "不添加", .zhHant: "不新增",
        ],
        "ios.share.currentList": [
            .en: "Current list", .ja: "表示中の一覧", .zhHans: "当前列表", .zhHant: "目前列表",
        ],
        "ios.journeyGroup.allTrips": [
            .en: "All trips", .ja: "すべての旅程", .zhHans: "全部行程", .zhHant: "全部行程",
        ],
        "ios.journeyGroup.filters": [
            .en: "Filters", .ja: "絞り込み", .zhHans: "筛选", .zhHant: "篩選",
        ],
        "ios.journeyGroup.reset": [
            .en: "Reset", .ja: "リセット", .zhHans: "重置", .zhHant: "重設",
        ],
        "ios.journeyGroup.results": [
            .en: "Show trips", .ja: "旅程を表示", .zhHans: "显示行程", .zhHant: "顯示行程",
        ],
        "ios.journeyGroup.company": [
            .en: "Company", .ja: "鉄道会社", .zhHans: "铁路公司", .zhHant: "鐵路公司",
        ],
        "ios.journeyGroup.type": [
            .en: "Train type", .ja: "列車種別", .zhHans: "列车类型", .zhHant: "列車類型",
        ],
        "ios.journeyGroup.endpoint": [
            .en: "Origin or destination", .ja: "出発駅または到着駅", .zhHans: "起点站或终点站", .zhHant: "起點站或終點站",
        ],
        "ios.journeyGroup.any": [
            .en: "Any", .ja: "指定なし", .zhHans: "不限", .zhHant: "不限",
        ],
        "ios.journeyGroup.days": [
            .en: "Travel dates", .ja: "乗車日", .zhHans: "乘车日期", .zhHant: "乘車日期",
        ],
        "ios.journeyGroup.clock": [
            .en: "Departure time", .ja: "出発時刻", .zhHans: "出发时间", .zhHant: "出發時間",
        ],
        "ios.journeyGroup.overnight": [
            .en: "Ends the next day", .ja: "翌日まで", .zhHans: "结束时间为次日", .zhHant: "結束時間為次日",
        ],
        "ios.journeyGroup.from": [
            .en: "From", .ja: "開始", .zhHans: "开始", .zhHant: "開始",
        ],
        "ios.journeyGroup.until": [
            .en: "To", .ja: "終了", .zhHans: "结束", .zhHant: "結束",
        ],
        "ios.journeyGroup.dayHint": [
            .en: "Enter one date for a single day, or two for a range.",
            .ja: "1日だけなら日付を1つ、期間なら2つ入力します。",
            .zhHans: "输入一个日期可筛选当天，输入两个日期可筛选区间。",
            .zhHant: "輸入一個日期可篩選當天，輸入兩個日期可篩選區間。",
        ],
        "ios.journeyGroup.invalidDays": [
            .en: "Use YYYY-MM-DD and put the earlier date first.",
            .ja: "YYYY-MM-DD形式で、早い日付から入力してください。",
            .zhHans: "请按先后顺序输入日期，格式为 YYYY-MM-DD。",
            .zhHant: "請按先後順序輸入日期，格式為 YYYY-MM-DD。",
        ],
        "ios.journeyGroup.invalidTimes": [
            .en: "Enter times from 00:00 to 23:59.",
            .ja: "00:00から23:59までの時刻を入力してください。",
            .zhHans: "请输入 00:00 至 23:59 之间的时间。",
            .zhHant: "請輸入 00:00 至 23:59 之間的時間。",
        ],
        "ios.journeyGroup.previewHint": [
            .en: "Tap a trip to preview it. Tap the circle to add or remove it.",
            .ja: "旅程をタップしてプレビュー。丸をタップして追加または解除します。",
            .zhHans: "点按行程可预览，点按圆圈可添加或移出。",
            .zhHant: "點選行程可預覽，點選圓圈可加入或移出。",
        ],
        "ios.journeyGroup.addTrip": [
            .en: "Add to group", .ja: "グループに追加",
            .zhHans: "加入行程组", .zhHant: "加入行程組",
        ],
        "ios.journeyGroup.addNamed": [
            .en: "Add to {group}", .ja: "「{group}」に追加",
            .zhHans: "加入「{group}」", .zhHant: "加入「{group}」",
        ],
        "ios.journeyGroup.removeNamed": [
            .en: "Remove from {group}", .ja: "「{group}」から外す",
            .zhHans: "移出「{group}」", .zhHant: "移出「{group}」",
        ],
        "ios.journeyGroup.more": [
            .en: "Trip actions", .ja: "旅程の操作",
            .zhHans: "行程操作", .zhHant: "行程操作",
        ],
        "ios.journeyGroup.duplicate": [
            .en: "This name is already in use.", .ja: "この名前はすでに使われています。",
            .zhHans: "组名已存在。", .zhHant: "組名已存在。",
        ],
        "ios.journeyGroup.shared": [
            .en: "Shared trips stay on the map if any of their groups are visible. Individually hidden trips stay hidden.", .ja: "複数のグループに属する旅程は、どれかが表示中なら地図に表示されます。個別に非表示にした旅程は除きます。",
            .zhHans: "共享行程在任一所属组可见时显示。单独隐藏的行程始终隐藏。", .zhHant: "共用行程在任一所屬組可見時顯示。單獨隱藏的行程會保持隱藏。",
        ],
        "ios.journeyGroup.noMatches": [
            .en: "No matching trips", .ja: "該当する旅程がありません",
            .zhHans: "没有匹配的行程", .zhHant: "沒有符合的行程",
        ],
        "ios.journeyGroup.noTrips": [
            .en: "No trips in this group yet.", .ja: "このグループにはまだ旅程がありません。",
            .zhHans: "此组还没有行程。", .zhHant: "此組還沒有行程。",
        ],
        "ios.journeyGroup.empty": [
            .en: "Create a group to organize trips across dates and regions.", .ja: "グループを作成して、日付や地域をまたぐ旅程をまとめられます。",
            .zhHans: "创建行程组，整理不同日期和地区的行程。", .zhHant: "建立行程組，整理不同日期和地區的行程。",
        ],
        "ios.journeyGroup.confirm": [
            .en: "Delete this group? All trips and their other groups will be kept.", .ja: "グループを削除しますか？旅程と他のグループは残ります。",
            .zhHans: "删除此组？所有行程和其他分组都会保留。", .zhHant: "刪除此組？所有行程和其他分組都會保留。",
        ],
        "ios.journeyGroup.delete": [
            .en: "Delete group", .ja: "グループを削除",
            .zhHans: "删除行程组", .zhHant: "刪除行程組",
        ],
        "ios.journeyGroup.move": [
            .en: "Move to group", .ja: "別のグループに移動",
            .zhHans: "移至其他组", .zhHant: "移至其他組",
        ],
        "ios.journeyGroup.remove": [
            .en: "Remove from group", .ja: "グループから外す",
            .zhHans: "移出此组", .zhHant: "移出此組",
        ],
        "ios.journeyGroup.stats": [
            .en: "Group statistics", .ja: "グループの統計",
            .zhHans: "分组统计", .zhHant: "分組統計",
        ],
        "ios.journeyGroup.showAll": [
            .en: "Show all groups on map", .ja: "地図に全グループを表示",
            .zhHans: "在地图上显示所有组", .zhHant: "在地圖上顯示所有組",
        ],
        "ios.journeyGroup.restore": [
            .en: "Restore previous visibility", .ja: "元の表示に戻す",
            .zhHans: "恢复之前的显示", .zhHant: "還原先前的顯示",
        ],
        "ios.journeyGroup.solo": [
            .en: "Show only this group", .ja: "このグループだけ表示",
            .zhHans: "仅显示此组", .zhHant: "只顯示此組",
        ],
        "ios.journeyGroup.back": [
            .en: "All groups", .ja: "すべてのグループ",
            .zhHans: "所有行程组", .zhHant: "所有行程組",
        ],
        "ios.journeyGroup.createShort": [
            .en: "Create", .ja: "作成",
            .zhHans: "创建", .zhHant: "建立",
        ],
        "ios.journeyGroup.add": [
            .en: "Add trips", .ja: "旅程を追加",
            .zhHans: "添加行程", .zhHant: "加入行程",
        ],
        "ios.journeyGroup.trips": [
            .en: "Trips", .ja: "旅程",
            .zhHans: "行程", .zhHant: "行程",
        ],
        "ios.journeyGroup.noGroups": [
            .en: "No groups", .ja: "グループがありません",
            .zhHans: "暂无行程组", .zhHant: "暫無行程組",
        ],
        "ios.journeyGroup.groups": [
            .en: "Groups", .ja: "グループ",
            .zhHans: "行程组", .zhHant: "行程組",
        ],
        "ios.journeyGroup.title": [
            .zhHans: "行程组",
            .zhHant: "行程組",
            .ja: "旅程グループ",
            .en: "Journey group",
        ],
        "ios.journeyGroup.all": [
            .zhHans: "全部行程组",
            .zhHant: "全部行程組",
            .ja: "すべてのグループ",
            .en: "All journey groups",
        ],
        "ios.journeyGroup.none": [
            .zhHans: "不分组",
            .zhHant: "不分組",
            .ja: "グループなし",
            .en: "No group",
        ],
        "ios.journeyGroup.create": [
            .zhHans: "创建行程组",
            .zhHant: "建立行程組",
            .ja: "グループを作成",
            .en: "Create journey group",
        ],
        "ios.journeyGroup.name": [
            .zhHans: "自定义名称",
            .zhHant: "自訂名稱",
            .ja: "グループ名",
            .en: "Custom name",
        ],
        "ios.journeyGroup.limit": [
            .zhHans: "最多 12 个字符",
            .zhHant: "最多 12 個字元",
            .ja: "12文字まで",
            .en: "Up to 12 characters",
        ],
        "ios.journeyGroup.crossRegion": [
            .zhHans: "同一行程组可包含多个地区的铁路记录。",
            .zhHant: "同一行程組可包含多個地區的鐵路記錄。",
            .ja: "異なる地域の乗車記録を同じグループにまとめられます。",
            .en: "A group can include railway journeys from multiple regions.",
        ],
    ]
}
