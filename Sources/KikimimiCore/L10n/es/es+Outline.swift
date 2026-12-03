// スペイン語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esOutline: [String: String] = [
        "Summary": "Resumen",
        "Summary (.md)": "Resumen (.md)",
        "Key points": "Puntos clave",
        "Chapters": "Capítulos",
        "Make a summary": "Crear un resumen",
        "Make again": "Crear de nuevo",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "El resumen y los capítulos los crea el LLM de tu Mac. Cada punto muestra la línea de la que proviene.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Mostrar un resumen y capítulos a la derecha, creados por el LLM de tu Mac (haz clic en un punto para ver la línea de la que proviene)",
        "Show the line this comes from (%@)": "Mostrar la línea de la que proviene (%@)",
        "Show the line where this chapter starts (%@)": "Mostrar la línea donde empieza este capítulo (%@)",
        "Key point: %@": "Punto clave: %@",
        "Chapter at %1$@: %2$@": "Capítulo en %1$@: %2$@",
        "Made with %1$@ · %2$@": "Creado con %1$@ · %2$@",
        "Copy the summary as Markdown text": "Copiar el resumen como texto Markdown",
        "Summarizing…": "Creando el resumen…",
        "Summarizing… (loading the LLM)": "Creando el resumen… (cargando el LLM)",
        "Summarizing %1$d/%2$d": "Creando el resumen %1$d/%2$d",
        "Could not summarize: %@": "No se pudo crear el resumen: %@",
        "Making the summary was canceled. The previous summary is kept.": "Se canceló la creación del resumen. Se conserva el resumen anterior.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Para crear un resumen se necesita el LLM local “%@”. Descárgalo en la pestaña “Auditoría y traducción” de Ajustes.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Se está creando un resumen. Se detendrá y después el resultado se quitará de la lista.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Se está creando un resumen. Se detendrá y después el resultado se moverá a la papelera.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "No se pudo leer la respuesta del LLM en %d lugar, así que puede faltar una parte de la grabación en el resumen.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "No se pudo leer la respuesta del LLM en %d lugares, así que pueden faltar partes de la grabación en el resumen.",
        "The LLM’s answer could not be read, so no summary was made.": "No se pudo leer la respuesta del LLM, así que no se creó ningún resumen.",
        "There is no text to summarize.": "No hay texto que resumir.",
    ]
}
