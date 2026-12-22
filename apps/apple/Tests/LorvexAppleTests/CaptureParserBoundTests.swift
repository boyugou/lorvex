import LorvexCore
import Testing

// 2026-09-22 is a Tuesday: weekday 3 in the Gregorian convention.
private func parse(_ text: String, _ language: String) -> LorvexCaptureParse {
  LorvexCaptureParser.parse(text, lists: [], todayWeekday: 3, today: "2026-09-22", languages: [language, "en"])
}

/// A clock time after "before", "by", or "after" bounds a task and does not
/// start it, and an amount of time before or after an event says when, not how
/// long. Reading either as a detail takes it out of the title and leaves a
/// sentence that says something else.
@Suite("Capture parser bounds")
struct CaptureParserBoundTests {
  @Test(
    "A clock written as a bound stays in the title",
    arguments: [
      (
        "es",
        [
          "Enviar informe antes de las 15:00", "Enviar informe antes de las 3 de la tarde",
          "Enviar informe antes del mediodía", "Enviar informe para las 15:00", "Enviar informe hasta las 15:00",
          "Llamar después de las 18:00", "Llamar pasadas las 18:00", "Enviar informe a más tardar a las 17:00",
          "Enviar informe antes de las 15 h", "Enviar informe antes de las 3pm",
        ]
      ),
      (
        "fr",
        [
          "Envoyer le rapport avant 15:00", "Envoyer le rapport avant midi", "Rappeler après 18h",
          "Envoyer le rapport pour 15h", "Envoyer le rapport au plus tard à 17h", "Rapport 17h au plus tard",
        ]
      ),
      (
        "it",
        [
          "Inviare il rapporto entro le 15:00", "Inviare il rapporto prima delle 15:00",
          "Inviare il rapporto prima di mezzogiorno", "Richiamare dopo le 18:00",
          "Inviare il rapporto entro le 3 del pomeriggio", "Inviare il rapporto fino alle 15:00",
          "Inviare il rapporto non più tardi delle 17:00", "Rapporto alle 17:00 al più tardi",
        ]
      ),
      (
        "pt",
        [
          "Enviar relatório até 15:00", "Enviar relatório antes das 15h", "Enviar relatório antes do meio-dia",
          "Enviar relatório até o meio-dia", "Ligar depois das 18h", "Ligar após as 18h",
          "Enviar relatório até 3 da tarde", "Relatório às 17h no máximo",
        ]
      ),
      ("ja", ["午後3時までに提出", "15:00までに提出", "3時半までに提出", "正午までに提出", "18時以降に電話", "15時前に提出", "15時まで会議"]),
      ("ko", ["오후 3시까지 제출", "15:00까지 제출", "3시 반까지 제출", "정오까지 제출", "오후 6시 이후에 전화", "오후 3시 전에 제출"]),
    ])
  func boundClock(language: String, lines: [String]) {
    for text in lines {
      let line = parse(text, language)
      #expect(line.title == text)
      #expect(line.phrases.isEmpty, "\(text)")
    }
  }

  @Test(
    "The day beside a bound is read, and its clock stays in the title",
    arguments: [
      ("es", "Enviar informe antes del viernes a las 15:00", "Enviar informe a las 15:00", 3),
      ("fr", "Envoyer le rapport avant demain 15h", "Envoyer le rapport 15h", 1),
      ("fr", "Rapport d'ici vendredi à midi", "Rapport à midi", 3),
      ("it", "Rapporto entro venerdì alle 15:00", "Rapporto alle 15:00", 3),
      ("pt", "Enviar relatório até amanhã às 15h", "Enviar relatório às 15h", 1),
      ("ja", "明日の午後3時までに提出", "午後3時までに提出", 1),
      ("ja", "明日の夜8時までに連絡", "夜8時までに連絡", 1),
      ("ko", "내일 오후 3시까지 제출", "오후 3시까지 제출", 1),
      ("ko", "오늘 밤 8시까지 연락", "밤 8시까지 연락", 0),
    ])
  func dueDayClock(language: String, text: String, title: String, due: Int) {
    let line = parse(text, language)
    #expect(line.title == title)
    #expect(line.dueDayOffset == due)
    #expect(line.startMinutes == nil)
  }

  @Test(
    "An appointment, a range, and a repeat keep their start time",
    arguments: [
      ("es", "Reservar mesa para mañana a las 21:00", "Reservar mesa", 21 * 60, nil),
      ("es", "Pastilla todos los días hasta el viernes a las 9:00", "Pastilla", 9 * 60, nil),
      ("es", "Turno desde las 14:00 hasta las 16:00", "Turno", 14 * 60, 120),
      ("fr", "Table pour demain à 20h", "Table", 20 * 60, nil),
      ("fr", "Réunion de 14h jusqu'à 16h", "Réunion", 14 * 60, 120),
      ("fr", "Rapport avant vendredi, 14h-16h", "Rapport", 14 * 60, 120),
      ("it", "Tavolo per domani alle 21:00", "Tavolo", 21 * 60, nil),
      ("it", "Riunione dalle 9 fino a mezzogiorno", "Riunione", 9 * 60, 180),
      ("pt", "Academia todos os dias até sexta às 7h", "Academia", 7 * 60, nil),
      ("pt", "Plantão das 9h até o meio-dia", "Plantão", 9 * 60, 180),
      ("ja", "9時から正午まで会議", "会議", 9 * 60, 180),
      ("ja", "15時前後に電話", "電話", 15 * 60, nil),
      ("ko", "오전 9시부터 정오까지 근무", "근무", 9 * 60, 180),
      ("ko", "3시 전화", "전화", 15 * 60, nil),
    ] as [(String, String, String, Int, Int?)])
  func startTimesStillRead(language: String, text: String, title: String, start: Int, length: Int?) {
    let line = parse(text, language)
    #expect(line.title == title)
    #expect(line.startMinutes == start)
    #expect(line.estimatedMinutes == length)
  }

  @Test(
    "An amount of time before or after an event stays in the title",
    arguments: [
      ("en", ["Take pill 30 minutes before dinner", "Leave 2h before flight", "Arrive 30 minutes early"]),
      ("zh-Hans", ["起飞2小时前到机场", "提前半小时出门", "饭后30分钟吃药"]),
      ("ja", ["2時間前に出発", "会議の30分前に準備"]),
      ("ko", ["2시간 전에 출발", "회의 30분 전에 준비"]),
      ("es", ["Salir 2 horas antes del vuelo", "Pastilla 30 minutos después de cenar"]),
      ("fr", ["Partir 2h avant le vol", "Médicament 30 minutes après le dîner"]),
      ("it", ["Partire 2 ore prima del volo", "Pillola 30 minuti dopo cena"]),
      ("pt", ["Sair 2h antes do voo", "Remédio 30 minutos depois do jantar"]),
      ("pl", ["Wyjechać 2 godziny przed lotem", "Tabletka 30 minut po jedzeniu"]),
      ("id", ["Berangkat 2 jam sebelum penerbangan", "Obat 30 menit setelah makan"]),
      ("ms", ["Bertolak 2 jam sebelum penerbangan", "Ubat 30 minit selepas makan"]),
    ])
  func offsets(language: String, lines: [String]) {
    for text in lines {
      let line = parse(text, language)
      #expect(line.title == text)
      #expect(line.phrases.isEmpty, "\(text)")
    }
  }

  @Test(
    "A length that is said to be one, or that a due day follows, is still read",
    arguments: [
      ("en", "Read for 30 minutes before bed", "Read before bed", 30),
      ("en", "Study 2 hours before Friday", "Study", 120),
      ("en", "30 min late lunch", "late lunch", 30),
      ("es", "Leer durante 30 minutos antes de dormir", "Leer antes de dormir", 30),
      ("es", "Estudiar 2 horas antes del viernes", "Estudiar", 120),
      ("fr", "Lire pendant 30 min avant de dormir", "Lire avant de dormir", 30),
      ("fr", "Sieste 30 min après-midi", "Sieste après-midi", 30),
      ("ja", "会議 30分前後", "会議", 30),
      ("ko", "30분 전화", "전화", 30),
      ("zh-Hans", "30分钟前往机场", "前往机场", 30),
    ])
  func lengthsStillRead(language: String, text: String, title: String, minutes: Int) {
    let line = parse(text, language)
    #expect(line.title == title)
    #expect(line.estimatedMinutes == minutes)
  }
}
