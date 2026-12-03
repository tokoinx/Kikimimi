// 韓国語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koEditTools: [String: String] = [
        "Yellow": "노란색",
        "Green": "초록색",
        "Blue": "파란색",
        "Pink": "분홍색",
        "Replace all": "모두 대치",
        "Replace all…": "모두 대치…",
        "Find": "찾기",
        "Replace with": "대치할 내용",
        "Match case": "대소문자 구분",
        "%d line is left as it is: replacing would make it empty or too long.": "%d개 행은 그대로 둡니다: 대치하면 비어 있거나 너무 길어집니다.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d개 행은 그대로 둡니다: 대치하면 비어 있거나 너무 길어집니다.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "대치하면 바뀐 행의 번역이 제거됩니다. 다시 번역하려면 “%@”을(를) 사용하십시오.",
        "Replace": "대치",
        "%1$@ in %2$@": "%2$@에서 %1$@",
        "%d place": "%d곳",
        "%d places": "%d곳",
        "%d line": "%d개 행",
        "%d lines": "%d개 행",
        "Replaced %1$@ in %2$@.": "%2$@에서 %1$@을(를) 대치했습니다.",
        "Undo the last replace": "마지막 대치 실행 취소",
        "Show only highlighted lines": "하이라이트한 행만 보기",
        "Edit tools": "편집 도구",
        "Replace all, and show only highlighted lines": "모두 대치 및 하이라이트한 행만 보기",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "하이라이트한 행이 없습니다. 행을 오른쪽 클릭하고 “하이라이트”를 선택하여 표시하십시오.",
        "Highlighted: %@": "하이라이트: %@",
        "Highlight": "하이라이트",
        "Remove highlight": "하이라이트 제거",
        "Highlights (.md)": "하이라이트 (.md)",
    ]
}
