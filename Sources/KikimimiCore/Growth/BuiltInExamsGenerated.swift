// このファイルは作られた物。手で直さない。
// 元は Tests/Fixtures/llm-eval/ の場面のファイル。直したら、次で作り直す:
//   /usr/bin/python3 -I tools/llm-eval/embed_exams.py

extension BuiltInExams {
    /// 埋め込んだ場面のファイルの文 (BuiltInExamsTests が、元のファイルと同じ事を見る)
    static let embeddedFiles: [(name: String, json: String)] = [
        (name: "seed.json", json: #"""
{
 "name": "seed",
 "audit": [
  {
   "id": "en-roblox",
   "language": "en",
   "glossary": "Roblox Studio",
   "lines": [
    "Welcome to today's session about building games in Roblocks Studio.",
    "First, we will open a new place and add a part.",
    "First, we will open a new place and add a part.",
    "Then we press the play button to test it."
   ],
   "expected": [
    "Welcome to today's session about building games in Roblox Studio.",
    "First, we will open a new place and add a part.",
    "",
    "Then we press the play button to test it."
   ]
  },
  {
   "id": "en-homophones",
   "language": "en",
   "lines": [
    "The whole whirled is watching this launch.",
    "Please step on the break before the corner.",
    "We had a great time at the beach.",
    "Their going to announce the results tomorrow."
   ],
   "expected": [
    "The whole world is watching this launch.",
    "Please step on the brake before the corner.",
    "We had a great time at the beach.",
    "They're going to announce the results tomorrow."
   ]
  },
  {
   "id": "en-clean-talk",
   "language": "en",
   "lines": [
    "Good morning, everyone, and thank you for coming.",
    "Today I want to talk about three ideas.",
    "The first idea is that habits shape who we become.",
    "The second is that goals need a clear picture.",
    "And the third is that we move toward what we think about."
   ],
   "expected": [
    "Good morning, everyone, and thank you for coming.",
    "Today I want to talk about three ideas.",
    "The first idea is that habits shape who we become.",
    "The second is that goals need a clear picture.",
    "And the third is that we move toward what we think about."
   ]
  },
  {
   "id": "en-numbers",
   "language": "en",
   "lines": [
    "The meeting starts at 15 minutes past 9.",
    "We sold 1,500 units in the first week.",
    "That is not what the report says.",
    "The price went from 20 to 25 dollars."
   ],
   "expected": [
    "The meeting starts at 15 minutes past 9.",
    "We sold 1,500 units in the first week.",
    "That is not what the report says.",
    "The price went from 20 to 25 dollars."
   ]
  },
  {
   "id": "en-names",
   "language": "en",
   "glossary": "Lou Tice, TPIE",
   "lines": [
    "This program was created by Lou Tyce more than forty years ago.",
    "TPIE stands for the Tice Principles in Excellence.",
    "He believed that people can change their self-image.",
    "Thank you for watching."
   ],
   "expected": [
    "This program was created by Lou Tice more than forty years ago.",
    "TPIE stands for the Tice Principles in Excellence.",
    "He believed that people can change their self-image.",
    "Thank you for watching."
   ]
  },
  {
   "id": "en-tech",
   "language": "en",
   "lines": [
    "Open the terminal and type get status to see the changes.",
    "Then commit your work with a short message.",
    "The sever returned an error when we sent the request.",
    "So we checked the logs on the server."
   ],
   "expected": [
    "Open the terminal and type git status to see the changes.",
    "Then commit your work with a short message.",
    "The server returned an error when we sent the request.",
    "So we checked the logs on the server."
   ]
  },
  {
   "id": "ja-kikai",
   "language": "ja",
   "lines": [
    "この機会は、毎朝七時に自動で動き始めます。",
    "部品の交換は、年に一度で十分です。",
    "今日はこのような機会をいただき、ありがとうございます。",
    "故障したときは、すぐに電源を切ってください。"
   ],
   "expected": [
    "この機械は、毎朝七時に自動で動き始めます。",
    "部品の交換は、年に一度で十分です。",
    "今日はこのような機会をいただき、ありがとうございます。",
    "故障したときは、すぐに電源を切ってください。"
   ]
  },
  {
   "id": "ja-koen",
   "language": "ja",
   "lines": [
    "先生の公園を聞いて、考え方が変わりました。",
    "子どもたちは公園で遊んでいます。",
    "来週も同じ会場で講演があります。",
    "ご清聴ありがとうございました。"
   ],
   "expected": [
    "先生の講演を聞いて、考え方が変わりました。",
    "子どもたちは公園で遊んでいます。",
    "来週も同じ会場で講演があります。",
    "ご清聴ありがとうございました。"
   ]
  },
  {
   "id": "ja-clean",
   "language": "ja",
   "lines": [
    "皆さん、おはようございます。",
    "今日は目標の立て方についてお話しします。",
    "まず、なりたい自分をはっきり思い描きます。",
    "次に、それを言葉にして毎日読み返します。",
    "最後に、小さな一歩を今日のうちに踏み出します。"
   ],
   "expected": [
    "皆さん、おはようございます。",
    "今日は目標の立て方についてお話しします。",
    "まず、なりたい自分をはっきり思い描きます。",
    "次に、それを言葉にして毎日読み返します。",
    "最後に、小さな一歩を今日のうちに踏み出します。"
   ]
  },
  {
   "id": "ja-roblox",
   "language": "ja",
   "glossary": "ロブロックス, Roblox Studio",
   "lines": [
    "今日はロブロックスタジオの使い方を説明します。",
    "まず新しいプレースを開いて、パーツを置きます。",
    "まず新しいプレースを開いて、パーツを置きます。",
    "そのあと再生ボタンを押して動きを確かめます。"
   ],
   "expected": [
    "今日はロブロックススタジオの使い方を説明します。",
    "まず新しいプレースを開いて、パーツを置きます。",
    "",
    "そのあと再生ボタンを押して動きを確かめます。"
   ]
  },
  {
   "id": "ja-ijo",
   "language": "ja",
   "lines": [
    "検査の結果、以上は見つかりませんでした。",
    "参加者は百人以上でした。",
    "私からの報告は以上です。",
    "気温は三十度を超えました。"
   ],
   "expected": [
    "検査の結果、異常は見つかりませんでした。",
    "参加者は百人以上でした。",
    "私からの報告は以上です。",
    "気温は三十度を超えました。"
   ]
  },
  {
   "id": "ja-hosho",
   "language": "ja",
   "lines": [
    "この製品には一年間の保障が付いています。",
    "社会保障の制度について学びます。",
    "品質は私たちが保証します。",
    "明日は会議がありません。"
   ],
   "expected": [
    "この製品には一年間の保証が付いています。",
    "社会保障の制度について学びます。",
    "品質は私たちが保証します。",
    "明日は会議がありません。"
   ]
  }
 ],
 "translation": [
  {
   "id": "tr-roblox",
   "language": "en",
   "glossary": "Roblox Studio",
   "keep": [
    "Roblox"
   ],
   "lines": [
    "Welcome to today's session about building games in Roblox Studio.",
    "First, we will open a new place and add a part.",
    "Then we press the play button to test it."
   ]
  },
  {
   "id": "tr-numbers",
   "language": "en",
   "lines": [
    "The meeting starts at 9:15 on March 25.",
    "We sold 1500 units in the first week.",
    "That is about 30 percent more than last year."
   ]
  },
  {
   "id": "tr-talk",
   "language": "en",
   "keep": [
    "TPIE"
   ],
   "lines": [
    "TPIE is a program about how the mind works.",
    "You move toward what you think about,",
    "so it matters which pictures you hold in your mind.",
    "Change the picture, and your behavior follows."
   ]
  }
 ]
}
"""#),
        (name: "context.json", json: #"""
{
 "name": "context",
 "audit": [
  {
   "id": "ja-factory",
   "language": "ja",
   "lines": [
    "今日は、工場の新しい生産ラインについて説明します。",
    "このラインでは、三台の機会が順番に部品を加工します。",
    "一台目は金属の板を切り、二台目は穴を開けます。",
    "三台目は、表面を磨いて仕上げます。",
    "温度が八十度を超えると、センサーが以上を知らせます。",
    "そのときは、ラインが自動で止まります。",
    "作業員は、原因を確かめてから、もう一度動かします。",
    "点検は、毎週月曜日の朝に行います。",
    "質問があれば、いつでも聞いてください。"
   ],
   "expected": [
    "今日は、工場の新しい生産ラインについて説明します。",
    "このラインでは、三台の機械が順番に部品を加工します。",
    "一台目は金属の板を切り、二台目は穴を開けます。",
    "三台目は、表面を磨いて仕上げます。",
    "温度が八十度を超えると、センサーが異常を知らせます。",
    "そのときは、ラインが自動で止まります。",
    "作業員は、原因を確かめてから、もう一度動かします。",
    "点検は、毎週月曜日の朝に行います。",
    "質問があれば、いつでも聞いてください。"
   ]
  },
  {
   "id": "ja-lecture",
   "language": "ja",
   "lines": [
    "来月の十日に、大学のホールで特別な催しがあります。",
    "宇宙飛行士の山田さんが、一時間ほど話をします。",
    "公園の題は、「宇宙から見た地球」です。",
    "会場には、三百人まで入れます。",
    "入場は無料ですが、申し込みが必要です。",
    "申し込みは、大学のホームページから行えます。",
    "話のあとには、質問の時間もあります。",
    "子どもから大人まで、多くの人が感心を持っています。",
    "早めの申し込みをおすすめします。"
   ],
   "expected": [
    "来月の十日に、大学のホールで特別な催しがあります。",
    "宇宙飛行士の山田さんが、一時間ほど話をします。",
    "講演の題は、「宇宙から見た地球」です。",
    "会場には、三百人まで入れます。",
    "入場は無料ですが、申し込みが必要です。",
    "申し込みは、大学のホームページから行えます。",
    "話のあとには、質問の時間もあります。",
    "子どもから大人まで、多くの人が関心を持っています。",
    "早めの申し込みをおすすめします。"
   ]
  },
  {
   "id": "ja-warranty",
   "language": "ja",
   "lines": [
    "この製品をお買い上げいただき、ありがとうございます。",
    "製品には、一年間の保障が付いています。",
    "ふつうに使っていて壊れた場合は、無料で修理します。",
    "修理を申し込むときは、レシートが必要です。",
    "落としたり、水にぬらしたりして壊れた場合は、有料になります。",
    "部品の交換にかかる機関は、一週間ほどです。",
    "送料は、当社が負担します。",
    "分からないことは、お客様センターにお問い合わせください。"
   ],
   "expected": [
    "この製品をお買い上げいただき、ありがとうございます。",
    "製品には、一年間の保証が付いています。",
    "ふつうに使っていて壊れた場合は、無料で修理します。",
    "修理を申し込むときは、レシートが必要です。",
    "落としたり、水にぬらしたりして壊れた場合は、有料になります。",
    "部品の交換にかかる期間は、一週間ほどです。",
    "送料は、当社が負担します。",
    "分からないことは、お客様センターにお問い合わせください。"
   ]
  },
  {
   "id": "ja-weather",
   "language": "ja",
   "lines": [
    "続いて、天気予報です。",
    "起床庁によると、明日は全国的に雨になる見込みです。",
    "特に西日本では、昼過ぎから激しく降るところがあります。",
    "川の水が増えるおそれがあるので、注意してください。",
    "気温は今日より低く、東京の最高気温は十五度です。",
    "風も強く、海は大荒れになるでしょう。",
    "明後日は雨が上がり、晴れ間が戻ります。",
    "週末は、洗濯物がよく乾く天気になりそうです。"
   ],
   "expected": [
    "続いて、天気予報です。",
    "気象庁によると、明日は全国的に雨になる見込みです。",
    "特に西日本では、昼過ぎから激しく降るところがあります。",
    "川の水が増えるおそれがあるので、注意してください。",
    "気温は今日より低く、東京の最高気温は十五度です。",
    "風も強く、海は大荒れになるでしょう。",
    "明後日は雨が上がり、晴れ間が戻ります。",
    "週末は、洗濯物がよく乾く天気になりそうです。"
   ]
  },
  {
   "id": "ja-cooking",
   "language": "ja",
   "lines": [
    "今日は、簡単な野菜炒めを作ります。",
    "まず、キャベツとにんじんを食べやすい大きさに切ります。",
    "フライパンに油をひいて、強い日で温めます。",
    "にんじんを先に入れて、一分ほど炒めます。",
    "次にキャベツを入れ、橋で大きく混ぜます。",
    "塩とこしょうで味をつけます。",
    "最後に、しょうゆを少しだけ回しかけます。",
    "お皿に盛りつけたら、出来上がりです。"
   ],
   "expected": [
    "今日は、簡単な野菜炒めを作ります。",
    "まず、キャベツとにんじんを食べやすい大きさに切ります。",
    "フライパンに油をひいて、強い火で温めます。",
    "にんじんを先に入れて、一分ほど炒めます。",
    "次にキャベツを入れ、箸で大きく混ぜます。",
    "塩とこしょうで味をつけます。",
    "最後に、しょうゆを少しだけ回しかけます。",
    "お皿に盛りつけたら、出来上がりです。"
   ]
  },
  {
   "id": "ja-meeting",
   "language": "ja",
   "lines": [
    "それでは、今月の定例会議を始めます。",
    "はじめに、人事についてお知らせします。",
    "四月から、佐藤さんが大阪支店に移動になります。",
    "後任は、営業部の鈴木さんです。",
    "引き継ぎは、三月の終わりまでに済ませてください。",
    "次に、新しい経費のルールです。",
    "五万円を超える買い物は、部長の支持を受けてから行ってください。",
    "領収書は、その月のうちに提出します。",
    "以上で、連絡は終わりです。"
   ],
   "expected": [
    "それでは、今月の定例会議を始めます。",
    "はじめに、人事についてお知らせします。",
    "四月から、佐藤さんが大阪支店に異動になります。",
    "後任は、営業部の鈴木さんです。",
    "引き継ぎは、三月の終わりまでに済ませてください。",
    "次に、新しい経費のルールです。",
    "五万円を超える買い物は、部長の指示を受けてから行ってください。",
    "領収書は、その月のうちに提出します。",
    "以上で、連絡は終わりです。"
   ]
  },
  {
   "id": "ja-clean-machine",
   "language": "ja",
   "lines": [
    "今日は、新しい印刷の機械を見学する機会をいただきました。",
    "この機械は、一時間に五千枚以上を刷ることができます。",
    "これまでの倍の速さです。",
    "見学のあとには、工場長の講演もありました。",
    "講演のあと、近くの公園で昼ごはんを食べました。",
    "天気がよく、気持ちのいい一日でした。",
    "また機会があれば、ぜひ参加したいです。"
   ],
   "expected": [
    "今日は、新しい印刷の機械を見学する機会をいただきました。",
    "この機械は、一時間に五千枚以上を刷ることができます。",
    "これまでの倍の速さです。",
    "見学のあとには、工場長の講演もありました。",
    "講演のあと、近くの公園で昼ごはんを食べました。",
    "天気がよく、気持ちのいい一日でした。",
    "また機会があれば、ぜひ参加したいです。"
   ]
  },
  {
   "id": "ja-clean-insurance",
   "language": "ja",
   "lines": [
    "今日は、年金と保険の話をします。",
    "年金は、老後の生活を保障する大切な制度です。",
    "一方、家電の保証は、製品が壊れたときのためのものです。",
    "似た言葉ですが、意味は違います。",
    "若い人たちの間でも、老後のお金への関心が高まっています。",
    "アンケートに丁寧に答える学生が多く、私は感心しました。",
    "次回は、税金の仕組みを取り上げます。"
   ],
   "expected": [
    "今日は、年金と保険の話をします。",
    "年金は、老後の生活を保障する大切な制度です。",
    "一方、家電の保証は、製品が壊れたときのためのものです。",
    "似た言葉ですが、意味は違います。",
    "若い人たちの間でも、老後のお金への関心が高まっています。",
    "アンケートに丁寧に答える学生が多く、私は感心しました。",
    "次回は、税金の仕組みを取り上げます。"
   ]
  },
  {
   "id": "en-driving",
   "language": "en",
   "lines": [
    "Welcome to lesson three of the driving course.",
    "Today we will practice stopping the car smoothly.",
    "Press the break gently before you reach the stop line.",
    "Do not wait until the last moment.",
    "On a wet road, the car needs more distance to stop.",
    "Keep both hands on the wheel and look far ahead.",
    "If the car in front slows down, ease off the gas first.",
    "Check your mirrors before you change lanes.",
    "We will take a short brake after this exercise."
   ],
   "expected": [
    "Welcome to lesson three of the driving course.",
    "Today we will practice stopping the car smoothly.",
    "Press the brake gently before you reach the stop line.",
    "Do not wait until the last moment.",
    "On a wet road, the car needs more distance to stop.",
    "Keep both hands on the wheel and look far ahead.",
    "If the car in front slows down, ease off the gas first.",
    "Check your mirrors before you change lanes.",
    "We will take a short break after this exercise."
   ]
  },
  {
   "id": "en-baking",
   "language": "en",
   "lines": [
    "Today we are going to bake a simple sponge cake.",
    "First, preheat the oven to 180 degrees.",
    "Sift two cups of flower into a large bowl.",
    "Add a pinch of salt and a teaspoon of baking powder.",
    "In another bowl, beat three eggs with the sugar until pale.",
    "Fold the dry ingredients into the eggs a little at a time.",
    "Pour the batter into the tin and bake for 25 minutes.",
    "Let it cool before you cut it.",
    "It makes a lovely desert with fresh berries."
   ],
   "expected": [
    "Today we are going to bake a simple sponge cake.",
    "First, preheat the oven to 180 degrees.",
    "Sift two cups of flour into a large bowl.",
    "Add a pinch of salt and a teaspoon of baking powder.",
    "In another bowl, beat three eggs with the sugar until pale.",
    "Fold the dry ingredients into the eggs a little at a time.",
    "Pour the batter into the tin and bake for 25 minutes.",
    "Let it cool before you cut it.",
    "It makes a lovely dessert with fresh berries."
   ]
  },
  {
   "id": "en-sailing",
   "language": "en",
   "lines": [
    "Good morning and welcome aboard.",
    "Before we leave the harbor, let me go over the plan.",
    "The whether looks calm this morning, with light wind from the west.",
    "We will raise the main sale once we pass the breakwater.",
    "Everyone must wear a life jacket on deck.",
    "If you feel seasick, look at the horizon and tell me.",
    "We expect to reach the island by noon.",
    "Lunch will be served on the beach."
   ],
   "expected": [
    "Good morning and welcome aboard.",
    "Before we leave the harbor, let me go over the plan.",
    "The weather looks calm this morning, with light wind from the west.",
    "We will raise the main sail once we pass the breakwater.",
    "Everyone must wear a life jacket on deck.",
    "If you feel seasick, look at the horizon and tell me.",
    "We expect to reach the island by noon.",
    "Lunch will be served on the beach."
   ]
  },
  {
   "id": "en-school",
   "language": "en",
   "lines": [
    "Good afternoon, students and parents.",
    "Thank you for coming to the opening ceremony.",
    "I would like to introduce our new principle, Ms. Carter.",
    "She has taught science for twenty years.",
    "This year we are opening a new library on the second floor.",
    "Phones are not aloud in the reading room.",
    "The library is open until six every weekday.",
    "Please ask the staff if you need help finding a book."
   ],
   "expected": [
    "Good afternoon, students and parents.",
    "Thank you for coming to the opening ceremony.",
    "I would like to introduce our new principal, Ms. Carter.",
    "She has taught science for twenty years.",
    "This year we are opening a new library on the second floor.",
    "Phones are not allowed in the reading room.",
    "The library is open until six every weekday.",
    "Please ask the staff if you need help finding a book."
   ]
  },
  {
   "id": "en-clinic",
   "language": "en",
   "lines": [
    "This morning I want to talk about how the clinic handles appointments.",
    "We see about forty patience a day.",
    "Most of them book online the day before.",
    "Walk-in visitors usually wait about thirty minutes.",
    "Follow-up visits are scheduled one weak after the first visit.",
    "Please bring your insurance card every time.",
    "If you cannot come, call us as early as you can.",
    "That helps us give the slot to someone else."
   ],
   "expected": [
    "This morning I want to talk about how the clinic handles appointments.",
    "We see about forty patients a day.",
    "Most of them book online the day before.",
    "Walk-in visitors usually wait about thirty minutes.",
    "Follow-up visits are scheduled one week after the first visit.",
    "Please bring your insurance card every time.",
    "If you cannot come, call us as early as you can.",
    "That helps us give the slot to someone else."
   ]
  },
  {
   "id": "en-office",
   "language": "en",
   "lines": [
    "Let's go over the plan for the new office.",
    "The construction sight is next to the train station.",
    "Work will start in March and finish by the end of the year.",
    "The building will have five floors and a roof garden.",
    "Each team will get there own meeting room.",
    "Parking is limited, so we encourage people to take the train.",
    "We will send the floor plan by email this afternoon.",
    "Please reply with any questions by Friday."
   ],
   "expected": [
    "Let's go over the plan for the new office.",
    "The construction site is next to the train station.",
    "Work will start in March and finish by the end of the year.",
    "The building will have five floors and a roof garden.",
    "Each team will get their own meeting room.",
    "Parking is limited, so we encourage people to take the train.",
    "We will send the floor plan by email this afternoon.",
    "Please reply with any questions by Friday."
   ]
  },
  {
   "id": "en-clean-drive",
   "language": "en",
   "lines": [
    "Before a long drive, check the brake fluid and the tires.",
    "Plan to take a break every two hours.",
    "Check the weather forecast before you leave.",
    "It helps you decide whether to take the mountain road.",
    "If there is snow, use the main highway instead.",
    "Keep some water and a blanket in the car.",
    "And make sure your phone is fully charged."
   ],
   "expected": [
    "Before a long drive, check the brake fluid and the tires.",
    "Plan to take a break every two hours.",
    "Check the weather forecast before you leave.",
    "It helps you decide whether to take the mountain road.",
    "If there is snow, use the main highway instead.",
    "Keep some water and a blanket in the car.",
    "And make sure your phone is fully charged."
   ]
  },
  {
   "id": "en-clean-shops",
   "language": "en",
   "lines": [
    "The principal reason for the change is cost.",
    "As a matter of principle, we do not cut corners on safety.",
    "The bakery buys its flour from a local mill.",
    "There is a flower shop next door that shares the delivery van.",
    "Both shops close their doors at seven.",
    "On Sundays they open only in the morning.",
    "Customers seem happy with the new hours."
   ],
   "expected": [
    "The principal reason for the change is cost.",
    "As a matter of principle, we do not cut corners on safety.",
    "The bakery buys its flour from a local mill.",
    "There is a flower shop next door that shares the delivery van.",
    "Both shops close their doors at seven.",
    "On Sundays they open only in the morning.",
    "Customers seem happy with the new hours."
   ]
  }
 ],
 "translation": []
}
"""#),
        (name: "context-long.json", json: #"""
{
 "name": "context-long",
 "audit": [
  {
   "id": "ja-long-orientation",
   "language": "ja",
   "lines": [
    "皆さん、入社おめでとうございます。",
    "今日から二週間、新入社員の研修を行います。",
    "はじめに、会社の概要を説明します。",
    "当社は、一九七五年に大阪で生まれました。",
    "現在の社員は、およそ八百人です。",
    "当社は、病院で使う医療用の機会を作っています。",
    "主な製品は、血圧計と心電計です。",
    "国内の病院の三割が、当社の製品を使っています。",
    "海外では、アジアを中心に二十か国で販売しています。",
    "次に、品質についてお話しします。",
    "医療の現場では、小さな故障も許されません。",
    "そのため、出荷の前に、全ての製品を検査します。",
    "検査に合格した製品だけが、お客様に届きます。",
    "製品の保障期間は三年で、その間の修理は無料です。",
    "修理の依頼は、お客様センターが二十四時間受け付けます。",
    "続いて、工場の見学について説明します。",
    "見学は、明日の午前九時からです。",
    "工場に入る前に、白衣と帽子を身に着けます。",
    "髪の毛やほこりが製品に入らないようにするためです。",
    "工場の中では、走らないでください。",
    "機械に手を触れてはいけません。",
    "安全のために、必ず担当者の支持に従ってください。",
    "写真の撮影は、禁止されています。",
    "見学のあとは、食堂で昼食をとります。",
    "午後は、部署ごとの説明があります。",
    "営業部、開発部、製造部の順に話を聞きます。",
    "質問の時間もありますので、この機会に、何でも聞いてください。",
    "次に、勤務のルールです。",
    "勤務時間は、午前九時から午後六時までです。",
    "休みを取るときは、三日前までに申し出てください。",
    "社会保障の手続きは、人事部が行います。",
    "必要な書類は、今週中に提出してください。",
    "研修の機関は二週間で、最終日に簡単なテストがあります。",
    "テストは、今日からの内容をもとに作ります。",
    "分からないことは、遠慮なく先輩に効いてください。",
    "先輩たちも、最初は同じように悩みました。",
    "この研修は、社長の支持を得て、五年前に始まりました。",
    "これまでに、三百人以上がこの研修を受けています。",
    "それでは、十分間の休憩のあと、会社の歴史のビデオを見ます。",
    "二週間、よろしくお願いします。"
   ],
   "expected": [
    "皆さん、入社おめでとうございます。",
    "今日から二週間、新入社員の研修を行います。",
    "はじめに、会社の概要を説明します。",
    "当社は、一九七五年に大阪で生まれました。",
    "現在の社員は、およそ八百人です。",
    "当社は、病院で使う医療用の機械を作っています。",
    "主な製品は、血圧計と心電計です。",
    "国内の病院の三割が、当社の製品を使っています。",
    "海外では、アジアを中心に二十か国で販売しています。",
    "次に、品質についてお話しします。",
    "医療の現場では、小さな故障も許されません。",
    "そのため、出荷の前に、全ての製品を検査します。",
    "検査に合格した製品だけが、お客様に届きます。",
    "製品の保証期間は三年で、その間の修理は無料です。",
    "修理の依頼は、お客様センターが二十四時間受け付けます。",
    "続いて、工場の見学について説明します。",
    "見学は、明日の午前九時からです。",
    "工場に入る前に、白衣と帽子を身に着けます。",
    "髪の毛やほこりが製品に入らないようにするためです。",
    "工場の中では、走らないでください。",
    "機械に手を触れてはいけません。",
    "安全のために、必ず担当者の指示に従ってください。",
    "写真の撮影は、禁止されています。",
    "見学のあとは、食堂で昼食をとります。",
    "午後は、部署ごとの説明があります。",
    "営業部、開発部、製造部の順に話を聞きます。",
    "質問の時間もありますので、この機会に、何でも聞いてください。",
    "次に、勤務のルールです。",
    "勤務時間は、午前九時から午後六時までです。",
    "休みを取るときは、三日前までに申し出てください。",
    "社会保障の手続きは、人事部が行います。",
    "必要な書類は、今週中に提出してください。",
    "研修の期間は二週間で、最終日に簡単なテストがあります。",
    "テストは、今日からの内容をもとに作ります。",
    "分からないことは、遠慮なく先輩に聞いてください。",
    "先輩たちも、最初は同じように悩みました。",
    "この研修は、社長の支持を得て、五年前に始まりました。",
    "これまでに、三百人以上がこの研修を受けています。",
    "それでは、十分間の休憩のあと、会社の歴史のビデオを見ます。",
    "二週間、よろしくお願いします。"
   ]
  },
  {
   "id": "en-long-museum",
   "language": "en",
   "lines": [
    "Good afternoon, everyone, and welcome to the city museum.",
    "My name is Helen, and I will be your guide today.",
    "The tour takes about one hour.",
    "Let me start with a little history.",
    "The museum was founded in 1890 by a local steal merchant.",
    "He collected paintings and old tools from all over the country.",
    "When he died, he left the whole collection to the city.",
    "Today we have more than ten thousand objects.",
    "Only a small part of them is on display.",
    "Let's begin in the first room, the maritime gallery.",
    "This city grew rich from its harbor.",
    "This painting shows a ship with white sales leaving the harbor at dawn.",
    "The artist painted the same scene at different times of day.",
    "You can see the evening version on the opposite wall.",
    "It is quite large, so step back to see the whole picture.",
    "The model ship in the glass case was built by a retired sailor.",
    "It took him eleven years to finish.",
    "Now we move to the portrait gallery.",
    "Please do not touch the frames, and keep your voice quite.",
    "Some of these paintings are more than four hundred years old.",
    "This is the oldest one, a portrait of the first mayor.",
    "Look at his hands; the artist was famous for painting hands.",
    "The next room is the favorite of most children.",
    "It is the hall of arms and armor.",
    "This suit of armor belonged to a knight from the fourteenth century.",
    "It was found in a castle about twenty miles from here.",
    "The armor weighs over thirty kilos, but he could still ride a hoarse.",
    "The sword next to it is a copy; the real one is too fragile to show.",
    "A night watchman found the original in the cellar in 1920.",
    "Before we finish, a few practical notes.",
    "The cafe on the ground floor is open until five.",
    "The sale of tickets for the special exhibition ends at four.",
    "Photography is allowed, but please turn off the flash.",
    "The gift shop is on your write as you leave.",
    "Members get a ten percent discount there.",
    "If you enjoyed the tour, please tell your friends.",
    "We also offer evening tours on Fridays.",
    "You can book them at the front desk.",
    "Thank you for your attention.",
    "I hope to see you again soon."
   ],
   "expected": [
    "Good afternoon, everyone, and welcome to the city museum.",
    "My name is Helen, and I will be your guide today.",
    "The tour takes about one hour.",
    "Let me start with a little history.",
    "The museum was founded in 1890 by a local steel merchant.",
    "He collected paintings and old tools from all over the country.",
    "When he died, he left the whole collection to the city.",
    "Today we have more than ten thousand objects.",
    "Only a small part of them is on display.",
    "Let's begin in the first room, the maritime gallery.",
    "This city grew rich from its harbor.",
    "This painting shows a ship with white sails leaving the harbor at dawn.",
    "The artist painted the same scene at different times of day.",
    "You can see the evening version on the opposite wall.",
    "It is quite large, so step back to see the whole picture.",
    "The model ship in the glass case was built by a retired sailor.",
    "It took him eleven years to finish.",
    "Now we move to the portrait gallery.",
    "Please do not touch the frames, and keep your voice quiet.",
    "Some of these paintings are more than four hundred years old.",
    "This is the oldest one, a portrait of the first mayor.",
    "Look at his hands; the artist was famous for painting hands.",
    "The next room is the favorite of most children.",
    "It is the hall of arms and armor.",
    "This suit of armor belonged to a knight from the fourteenth century.",
    "It was found in a castle about twenty miles from here.",
    "The armor weighs over thirty kilos, but he could still ride a horse.",
    "The sword next to it is a copy; the real one is too fragile to show.",
    "A night watchman found the original in the cellar in 1920.",
    "Before we finish, a few practical notes.",
    "The cafe on the ground floor is open until five.",
    "The sale of tickets for the special exhibition ends at four.",
    "Photography is allowed, but please turn off the flash.",
    "The gift shop is on your right as you leave.",
    "Members get a ten percent discount there.",
    "If you enjoyed the tour, please tell your friends.",
    "We also offer evening tours on Fridays.",
    "You can book them at the front desk.",
    "Thank you for your attention.",
    "I hope to see you again soon."
   ]
  }
 ],
 "translation": []
}
"""#),
        (name: "translation-mini.json", json: #"""
{
 "name": "translation-mini (hand-written lines with references)",
 "translation": [
  {
   "id": "mini-en-fr",
   "language": "en",
   "target": "fr",
   "domain": "speech",
   "keep": [
    "Roblox"
   ],
   "lines": [
    "Welcome to today's class about Roblox.",
    "First, we will open a new place.",
    "It takes about 10 minutes in total."
   ],
   "references": [
    "Bienvenue au cours d'aujourd'hui sur Roblox.",
    "D'abord, nous allons ouvrir un nouveau lieu.",
    "Cela prend environ 10 minutes au total."
   ]
  },
  {
   "id": "mini-en-th",
   "language": "en",
   "target": "th",
   "domain": "speech",
   "lines": [
    "Thank you all for coming today.",
    "Please save your work often.",
    "We sold 1500 units in the first week."
   ],
   "references": [
    "ขอบคุณทุกคนที่มาในวันนี้",
    "โปรดบันทึกงานของคุณบ่อยๆ",
    "เราขายได้ 1500 ชิ้นในสัปดาห์แรก"
   ]
  },
  {
   "id": "mini-ja-en",
   "language": "ja",
   "target": "en",
   "domain": "speech",
   "lines": [
    "今日は集まってくれてありがとうございます。",
    "まず、新しい場所を開きます。",
    "全部で約20分かかります。"
   ],
   "references": [
    "Thank you for gathering here today.",
    "First, we open a new place.",
    "It takes about 20 minutes in total."
   ]
  }
 ]
}
"""#),
        (name: "translation-terms.json", json: #"""
{
 "name": "translation-terms (hand-written lines with term pairs, no references)",
 "translation": [
  {
   "id": "terms-en-ja",
   "language": "en",
   "target": "ja",
   "domain": "speech",
   "lines": [
    "Before the meeting, please open the dashboard.",
    "Check this week's numbers there."
   ],
   "terms": [
    {
     "source": "dashboard",
     "translation": "管理画面"
    }
   ]
  },
  {
   "id": "terms-en-zh",
   "language": "en",
   "target": "zh",
   "domain": "speech",
   "lines": [
    "Our team will ship the new feature next Monday.",
    "Please finish the tests by Friday."
   ],
   "terms": [
    {
     "source": "ship",
     "translation": "上线"
    }
   ]
  },
  {
   "id": "terms-en-ko",
   "language": "en",
   "target": "ko",
   "domain": "speech",
   "lines": [
    "If the build fails again, please send me the log file."
   ],
   "terms": [
    {
     "source": "log file",
     "translation": "기록 파일"
    }
   ]
  },
  {
   "id": "terms-en-de",
   "language": "en",
   "target": "de",
   "domain": "speech",
   "lines": [
    "Let's move the meeting to Thursday.",
    "And please invite the whole sales team."
   ],
   "terms": [
    {
     "source": "meeting",
     "translation": "Besprechung"
    },
    {
     "source": "sales team",
     "translation": "Vertrieb"
    }
   ]
  },
  {
   "id": "terms-en-fr",
   "language": "en",
   "target": "fr",
   "domain": "speech",
   "lines": [
    "Please upload the file to the cloud before the deadline."
   ],
   "terms": [
    {
     "source": "cloud",
     "translation": "nuage"
    },
    {
     "source": "deadline",
     "translation": "échéance"
    }
   ]
  },
  {
   "id": "terms-en-es",
   "language": "en",
   "target": "es",
   "domain": "speech",
   "lines": [
    "Bring your laptop to the workshop tomorrow.",
    "We will install the new app together."
   ],
   "terms": [
    {
     "source": "laptop",
     "translation": "ordenador portátil"
    },
    {
     "source": "app",
     "translation": "aplicación"
    }
   ]
  },
  {
   "id": "terms-en-ru",
   "language": "en",
   "target": "ru",
   "domain": "speech",
   "lines": [
    "The customer wants a discount, but I think our price is already fair."
   ],
   "terms": [
    {
     "source": "customer",
     "translation": "заказчик"
    }
   ]
  },
  {
   "id": "terms-en-th",
   "language": "en",
   "target": "th",
   "domain": "speech",
   "lines": [
    "Please save the report as a PDF and put it in the shared folder."
   ],
   "terms": [
    {
     "source": "shared folder",
     "translation": "โฟลเดอร์ส่วนกลาง"
    }
   ]
  },
  {
   "id": "terms-ja-en-1",
   "language": "ja",
   "target": "en",
   "domain": "speech",
   "lines": [
    "明日の打ち合わせでは、新しい料金プランを説明します。"
   ],
   "terms": [
    {
     "source": "打ち合わせ",
     "translation": "sync"
    },
    {
     "source": "料金プラン",
     "translation": "pricing tier"
    }
   ]
  },
  {
   "id": "terms-ja-en-2",
   "language": "ja",
   "target": "en",
   "domain": "speech",
   "lines": [
    "この不具合は、次の更新で直します。",
    "少しだけ待ってください。"
   ],
   "terms": [
    {
     "source": "不具合",
     "translation": "defect"
    },
    {
     "source": "更新",
     "translation": "patch"
    }
   ]
  }
 ]
}
"""#)
    ]
}
