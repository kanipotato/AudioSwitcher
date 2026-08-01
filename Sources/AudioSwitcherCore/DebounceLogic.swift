import Foundation

/// 「アプリ切り替え通知が来てから800ms待ち、その間に別の通知が来たら前の通知は破棄する」
/// というデバウンスの結果、最終的にどのイベントが生き残るかをモデル化した純粋関数。
///
/// 実際のタイマー駆動（DispatchQueue.asyncAfter + キャンセル）はAppWatcher側の配線で行うが、
/// 「間隔が空幅未満で連続したイベント群（バースト）は、その最後の1件だけが発火する」という
/// ロジックそのものはここでテストできる。
public enum DebounceLogic {

    /// - Parameters:
    ///   - events: (発生時刻, 値) の列。時刻昇順を想定。
    ///   - debounceInterval: この間隔未満で次のイベントが来ると、直前のイベントは破棄される。
    /// - Returns: 実際に発火する値の列（各バーストの最後の1件ずつ）。
    public static func survivingEvents<T>(
        events: [(time: TimeInterval, value: T)],
        debounceInterval: TimeInterval
    ) -> [T] {
        var result: [T] = []
        var i = 0
        while i < events.count {
            var j = i
            while j + 1 < events.count, events[j + 1].time - events[j].time < debounceInterval {
                j += 1
            }
            result.append(events[j].value)
            i = j + 1
        }
        return result
    }
}
