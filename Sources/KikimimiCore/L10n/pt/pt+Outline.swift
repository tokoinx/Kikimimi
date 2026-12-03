// ポルトガル語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptOutline: [String: String] = [
        "Summary": "Resumo",
        "Summary (.md)": "Resumo (.md)",
        "Key points": "Pontos principais",
        "Chapters": "Capítulos",
        "Make a summary": "Criar um resumo",
        "Make again": "Criar de novo",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "O resumo e os capítulos são criados pelo LLM do seu Mac. Cada ponto mostra a linha de onde vem.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Mostrar um resumo e capítulos à direita, criados pelo LLM do seu Mac (clique em um ponto para ver a linha de onde ele vem)",
        "Show the line this comes from (%@)": "Mostrar a linha de onde isto vem (%@)",
        "Show the line where this chapter starts (%@)": "Mostrar a linha onde este capítulo começa (%@)",
        "Key point: %@": "Ponto principal: %@",
        "Chapter at %1$@: %2$@": "Capítulo em %1$@: %2$@",
        "Made with %1$@ · %2$@": "Criado com %1$@ · %2$@",
        "Copy the summary as Markdown text": "Copiar o resumo como texto Markdown",
        "Summarizing…": "Criando o resumo…",
        "Summarizing… (loading the LLM)": "Criando o resumo… (carregando o LLM)",
        "Summarizing %1$d/%2$d": "Criando o resumo %1$d/%2$d",
        "Could not summarize: %@": "Não foi possível criar o resumo: %@",
        "Making the summary was canceled. The previous summary is kept.": "A criação do resumo foi cancelada. O resumo anterior foi mantido.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Criar um resumo requer o LLM local “%@”. Baixe-o na aba “Auditoria e tradução” dos Ajustes.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Um resumo está sendo criado. Ele será interrompido e o resultado será removido da lista.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Um resumo está sendo criado. Ele será interrompido e o resultado será movido para o Lixo.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "Não foi possível ler a resposta do LLM em %d lugar, então o resumo pode não incluir uma parte da gravação.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "Não foi possível ler a resposta do LLM em %d lugares, então o resumo pode não incluir partes da gravação.",
        "The LLM’s answer could not be read, so no summary was made.": "Não foi possível ler a resposta do LLM, então nenhum resumo foi criado.",
        "There is no text to summarize.": "Não há texto para resumir.",
    ]
}
