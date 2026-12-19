import Foundation

extension LorvexIconCatalog {
  /// Space-separated words, in the user's language, a person might type to find
  /// `symbol`, or nil when the picker has none for it. Shown nowhere; the search
  /// field matches against them.
  public static func keywords(for symbol: String) -> String? {
    switch outlineName(of: symbol) {
    case "list.bullet":
      return String(
        localized: "appearance.icon.keywords.list.bullet", defaultValue: "bullets items outline todo",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "checklist":
      return String(
        localized: "appearance.icon.keywords.checklist", defaultValue: "tasks todo checkbox done", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "checkmark.seal":
      return String(
        localized: "appearance.icon.keywords.checkmark.seal", defaultValue: "verified quality badge certified",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "star":
      return String(
        localized: "appearance.icon.keywords.star", defaultValue: "favorite important rating", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "flag":
      return String(
        localized: "appearance.icon.keywords.flag", defaultValue: "milestone marker report", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "flag.checkered":
      return String(
        localized: "appearance.icon.keywords.flag.checkered", defaultValue: "race goal finish deadline",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "tag":
      return String(
        localized: "appearance.icon.keywords.tag", defaultValue: "label price category", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "bolt":
      return String(
        localized: "appearance.icon.keywords.bolt", defaultValue: "energy power fast electric", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "heart":
      return String(
        localized: "appearance.icon.keywords.heart", defaultValue: "love favorite health care", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "leaf":
      return String(
        localized: "appearance.icon.keywords.leaf", defaultValue: "plant nature eco green", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "flame":
      return String(
        localized: "appearance.icon.keywords.flame", defaultValue: "fire streak hot burn", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "drop":
      return String(
        localized: "appearance.icon.keywords.drop", defaultValue: "drop hydration liquid rain", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "moon":
      return String(
        localized: "appearance.icon.keywords.moon", defaultValue: "night sleep evening dark", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "moon.stars":
      return String(
        localized: "appearance.icon.keywords.moon.stars", defaultValue: "night sleep bedtime", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "sun.max":
      return String(
        localized: "appearance.icon.keywords.sun.max", defaultValue: "day morning sunny summer", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "sun.haze":
      return String(
        localized: "appearance.icon.keywords.sun.haze", defaultValue: "sunrise sunset morning weather",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "cloud":
      return String(
        localized: "appearance.icon.keywords.cloud", defaultValue: "weather sky storage", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "snowflake":
      return String(
        localized: "appearance.icon.keywords.snowflake", defaultValue: "winter cold snow ice", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "sparkles":
      return String(
        localized: "appearance.icon.keywords.sparkles", defaultValue: "magic clean new shine", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "lightbulb":
      return String(
        localized: "appearance.icon.keywords.lightbulb", defaultValue: "light bulb inspiration brainstorm",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "target":
      return String(
        localized: "appearance.icon.keywords.target", defaultValue: "goal aim focus bullseye", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "trophy":
      return String(
        localized: "appearance.icon.keywords.trophy", defaultValue: "win award achievement prize", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "rosette":
      return String(
        localized: "appearance.icon.keywords.rosette", defaultValue: "award ribbon badge prize", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "pencil":
      return String(
        localized: "appearance.icon.keywords.pencil", defaultValue: "write edit draw note", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "book":
      return String(
        localized: "appearance.icon.keywords.book", defaultValue: "read reading study library", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "books.vertical":
      return String(
        localized: "appearance.icon.keywords.books.vertical", defaultValue: "library reading study shelf",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "doc.text":
      return String(
        localized: "appearance.icon.keywords.doc.text", defaultValue: "file paper text report", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "newspaper":
      return String(
        localized: "appearance.icon.keywords.newspaper", defaultValue: "news press article", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "bookmark":
      return String(
        localized: "appearance.icon.keywords.bookmark", defaultValue: "save reading marker", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "paperclip":
      return String(
        localized: "appearance.icon.keywords.paperclip", defaultValue: "attachment clip office", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "folder":
      return String(
        localized: "appearance.icon.keywords.folder", defaultValue: "files project organize", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "tray":
      return String(
        localized: "appearance.icon.keywords.tray", defaultValue: "tray in box", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "archivebox":
      return String(
        localized: "appearance.icon.keywords.archivebox", defaultValue: "storage box old", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "calendar":
      return String(
        localized: "appearance.icon.keywords.calendar", defaultValue: "date schedule day planner", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "calendar.badge.clock":
      return String(
        localized: "appearance.icon.keywords.calendar.badge.clock", defaultValue: "calendar schedule event time",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "clock":
      return String(
        localized: "appearance.icon.keywords.clock", defaultValue: "time hour schedule", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "alarm":
      return String(
        localized: "appearance.icon.keywords.alarm", defaultValue: "wake up clock reminder", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "hourglass":
      return String(
        localized: "appearance.icon.keywords.hourglass", defaultValue: "time wait sand", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "timer":
      return String(
        localized: "appearance.icon.keywords.timer", defaultValue: "countdown time focus", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "stopwatch":
      return String(
        localized: "appearance.icon.keywords.stopwatch", defaultValue: "time race speed", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "bell":
      return String(
        localized: "appearance.icon.keywords.bell", defaultValue: "notification reminder alert", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "bell.badge":
      return String(
        localized: "appearance.icon.keywords.bell.badge", defaultValue: "bell alert reminder badge",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "envelope":
      return String(
        localized: "appearance.icon.keywords.envelope", defaultValue: "email letter message", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "phone":
      return String(
        localized: "appearance.icon.keywords.phone", defaultValue: "call telephone", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "message":
      return String(
        localized: "appearance.icon.keywords.message", defaultValue: "chat text sms", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "bubble.left.and.bubble.right":
      return String(
        localized: "appearance.icon.keywords.bubble.left.and.bubble.right", defaultValue: "chat talk discuss",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "video":
      return String(
        localized: "appearance.icon.keywords.video", defaultValue: "camera call film meeting", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "person.2":
      return String(
        localized: "appearance.icon.keywords.person.2", defaultValue: "friends team family group", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "hand.raised":
      return String(
        localized: "appearance.icon.keywords.hand.raised", defaultValue: "stop wave question", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "figure.run":
      return String(
        localized: "appearance.icon.keywords.figure.run", defaultValue: "run jog exercise fitness cardio",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "figure.walk":
      return String(
        localized: "appearance.icon.keywords.figure.walk", defaultValue: "walk steps stroll", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "figure.hiking":
      return String(
        localized: "appearance.icon.keywords.figure.hiking", defaultValue: "hike trail outdoors trek",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "figure.cooldown":
      return String(
        localized: "appearance.icon.keywords.figure.cooldown", defaultValue: "cooldown stretch yoga flexibility",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "bicycle":
      return String(
        localized: "appearance.icon.keywords.bicycle", defaultValue: "bike cycling ride", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "dumbbell":
      return String(
        localized: "appearance.icon.keywords.dumbbell", defaultValue: "gym weights strength exercise",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "sportscourt":
      return String(
        localized: "appearance.icon.keywords.sportscourt", defaultValue: "sport tennis basketball game",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "bed.double":
      return String(
        localized: "appearance.icon.keywords.bed.double", defaultValue: "bed rest bedroom", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "pills":
      return String(
        localized: "appearance.icon.keywords.pills", defaultValue: "pills medicine vitamins health",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "cross.case":
      return String(
        localized: "appearance.icon.keywords.cross.case", defaultValue: "medical doctor health kit",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "cross":
      return String(
        localized: "appearance.icon.keywords.cross", defaultValue: "health hospital doctor", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "stethoscope":
      return String(
        localized: "appearance.icon.keywords.stethoscope", defaultValue: "doctor health checkup medical",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "lungs":
      return String(
        localized: "appearance.icon.keywords.lungs", defaultValue: "breathing health breath", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "brain.head.profile":
      return String(
        localized: "appearance.icon.keywords.brain.head.profile", defaultValue: "brain thinking mental psychology",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "eye":
      return String(
        localized: "appearance.icon.keywords.eye", defaultValue: "look vision watch", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "fork.knife":
      return String(
        localized: "appearance.icon.keywords.fork.knife", defaultValue: "food meal eat restaurant",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "cup.and.saucer":
      return String(
        localized: "appearance.icon.keywords.cup.and.saucer", defaultValue: "tea drink cafe", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "wineglass":
      return String(
        localized: "appearance.icon.keywords.wineglass", defaultValue: "drink wine party", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "carrot":
      return String(
        localized: "appearance.icon.keywords.carrot", defaultValue: "vegetables food diet groceries",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "house":
      return String(
        localized: "appearance.icon.keywords.house", defaultValue: "house chores family", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "cart":
      return String(
        localized: "appearance.icon.keywords.cart", defaultValue: "shop groceries buy store", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "bag":
      return String(
        localized: "appearance.icon.keywords.bag", defaultValue: "shop buy purchase store", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "shippingbox":
      return String(
        localized: "appearance.icon.keywords.shippingbox", defaultValue: "delivery parcel shipping box",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "gift":
      return String(
        localized: "appearance.icon.keywords.gift", defaultValue: "present birthday holiday", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "pawprint":
      return String(
        localized: "appearance.icon.keywords.pawprint", defaultValue: "pet dog cat animal", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "camera":
      return String(
        localized: "appearance.icon.keywords.camera", defaultValue: "photo picture photography", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "film":
      return String(
        localized: "appearance.icon.keywords.film", defaultValue: "movie cinema video", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "gamecontroller":
      return String(
        localized: "appearance.icon.keywords.gamecontroller", defaultValue: "controller gaming play",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "headphones":
      return String(
        localized: "appearance.icon.keywords.headphones", defaultValue: "music podcast listen audio",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "music.note":
      return String(
        localized: "appearance.icon.keywords.music.note", defaultValue: "song note practice listen",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "guitars":
      return String(
        localized: "appearance.icon.keywords.guitars", defaultValue: "music instrument band", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "theatermasks":
      return String(
        localized: "appearance.icon.keywords.theatermasks", defaultValue: "theatre drama show arts",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "puzzlepiece":
      return String(
        localized: "appearance.icon.keywords.puzzlepiece", defaultValue: "puzzle plugin hobby", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "paintbrush":
      return String(
        localized: "appearance.icon.keywords.paintbrush", defaultValue: "art paint draw creative", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "hammer":
      return String(
        localized: "appearance.icon.keywords.hammer", defaultValue: "build repair diy fix", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "wrench.and.screwdriver":
      return String(
        localized: "appearance.icon.keywords.wrench.and.screwdriver", defaultValue: "repair maintenance fix build",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "gearshape":
      return String(
        localized: "appearance.icon.keywords.gearshape", defaultValue: "settings maintenance system",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "key":
      return String(
        localized: "appearance.icon.keywords.key", defaultValue: "password access keys", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "wifi":
      return String(
        localized: "appearance.icon.keywords.wifi", defaultValue: "internet network wireless", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "briefcase":
      return String(
        localized: "appearance.icon.keywords.briefcase", defaultValue: "work job business office", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "laptopcomputer":
      return String(
        localized: "appearance.icon.keywords.laptopcomputer", defaultValue: "computer work coding",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "terminal":
      return String(
        localized: "appearance.icon.keywords.terminal", defaultValue: "code programming command", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "globe":
      return String(
        localized: "appearance.icon.keywords.globe", defaultValue: "world travel language web", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "map":
      return String(
        localized: "appearance.icon.keywords.map", defaultValue: "travel navigation places", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "mountain.2":
      return String(
        localized: "appearance.icon.keywords.mountain.2", defaultValue: "hiking outdoors nature trip",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "umbrella":
      return String(
        localized: "appearance.icon.keywords.umbrella", defaultValue: "rain weather insurance", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "thermometer":
      return String(
        localized: "appearance.icon.keywords.thermometer", defaultValue: "temperature fever weather",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "airplane":
      return String(
        localized: "appearance.icon.keywords.airplane", defaultValue: "flight travel trip vacation",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "graduationcap":
      return String(
        localized: "appearance.icon.keywords.graduationcap", defaultValue: "school study university degree",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "dollarsign.circle":
      return String(
        localized: "appearance.icon.keywords.dollarsign.circle", defaultValue: "dollar cash finance budget",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "creditcard":
      return String(
        localized: "appearance.icon.keywords.creditcard", defaultValue: "payment bank bills", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "banknote":
      return String(
        localized: "appearance.icon.keywords.banknote", defaultValue: "cash money savings", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "chart.bar":
      return String(
        localized: "appearance.icon.keywords.chart.bar", defaultValue: "statistics data report", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "chart.pie":
      return String(
        localized: "appearance.icon.keywords.chart.pie", defaultValue: "statistics share budget", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "chart.line.uptrend.xyaxis":
      return String(
        localized: "appearance.icon.keywords.chart.line.uptrend.xyaxis", defaultValue: "progress trend stats",
        table: "Localizable", bundle: CoreL10n.bundle)
    case "repeat":
      return String(
        localized: "appearance.icon.keywords.repeat", defaultValue: "loop routine again", table: "Localizable",
        bundle: CoreL10n.bundle)
    case "figure.mind.and.body":
      return String(
        localized: "appearance.icon.keywords.figure.mind.and.body", defaultValue: "meditation yoga calm",
        table: "Localizable", bundle: CoreL10n.bundle)
    default: return nil
    }
  }
}
