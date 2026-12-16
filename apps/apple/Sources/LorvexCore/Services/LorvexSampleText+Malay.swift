extension LorvexSampleText {
  /// The sample datasets in Malay. People are Aiman (Sam), Hafiz (Alex), and
  /// Aisyah (Maya) in every dataset; product names (Zoom, Swift, GRPO, Apple)
  /// and Q3 stay as written. The team offsite is a retret pasukan, and Malaysia
  /// has no spring, so the spring offsite becomes next quarter's. The car chore
  /// is the road tax renewal. Task titles are bare imperative verbs, the way
  /// Malay to-do lists read; the briefings speak in the first person with saya,
  /// the reviews carry no subject, and the app's own terms (penyelarasan, senarai
  /// semak, Peti Masuk) are the ones its catalogs use.
  static let malay: [String: String] = [
    // Tags.
    "work": "kerja",
    "planning": "perancangan",
    "weekly": "mingguan",
    "home": "rumah",
    "urgent": "segera",
    "engineering": "kejuruteraan",
    "research": "penyelidikan",
    "someday": "suatu hari",

    // Lists.
    "Apple Native": "Ekosistem Apple",
    "Apple ecosystem apps and gear to try": "App dan peranti dalam ekosistem Apple untuk dicuba",
    "Work": "Kerja",
    "Day job & deep work": "Kerja tetap & kerja fokus",
    "Personal": "Peribadi",
    "Reading": "Bacaan",
    "Papers & books": "Makalah & buku",

    // Tasks, their notes, and checklist items.
    "Draft the team offsite agenda": "Sediakan agenda retret pasukan",
    "Block out sessions, pick a keynote, and leave time for breakouts.":
      "Jadualkan sesi, pilih penceramah utama dan sediakan masa untuk perbincangan kumpulan kecil.",
    "Confirm session topics with the leads": "Sahkan topik sesi dengan para ketua pasukan",
    "Share the draft agenda for feedback": "Kongsikan draf agenda untuk mendapatkan maklum balas",
    "Book the offsite venue": "Tempah tempat retret pasukan",
    "Compare the two shortlisted venues and reserve the one that fits the group.":
      "Bandingkan dua tempat yang disenarai pendek, kemudian tempah yang paling sesuai untuk pasukan.",
    "Send the weekly status update": "Hantar kemas kini status mingguan",
    "Summarize progress, blockers, and next steps for the team.":
      "Ringkaskan kemajuan, halangan dan langkah seterusnya untuk pasukan.",
    "Look into a standing-desk setup": "Selidik tentang meja berdiri",
    "Keep this as a someday idea until the home office is sorted.":
      "Simpan sebagai idea suatu hari nanti sehingga pejabat di rumah siap diatur.",
    "Pick the offsite dates": "Tentukan tarikh retret pasukan",
    "Cross-check the team calendar and lock the week.":
      "Semak kalendar pasukan dan tetapkan minggunya.",
    "Order a second monitor": "Pesan monitor kedua",
    "Dropped in favour of using the laptop display on the desk.":
      "Dibatalkan kerana cukup menggunakan skrin komputer riba di meja.",
    "Renew the car registration": "Perbaharui cukai jalan kereta",
    "Reply to Maya about the catering quote": "Balas Aisyah tentang sebut harga katering",
    "Drafted a reply that accepts the quote and asks Maya to confirm the menu by Friday. It's in your Drafts folder.":
      "Saya simpan balasan dalam Draf. Dalam balasan itu, saya menerima sebut harga dan meminta Aisyah mengesahkan menu selewat-lewatnya hari Jumaat.",
    "Review the Q3 budget draft": "Semak draf bajet Q3",
    "Outline the board deck": "Sediakan kerangka pembentangan untuk lembaga pengarah",
    "Draft the hiring plan": "Susun rancangan pengambilan pekerja",
    "Reply to the investor update email": "Balas e-mel kemas kini untuk pelabur",
    "Drafted a reply with this quarter's numbers. It's in your Drafts folder, ready for you to check and send.":
      "Balasan dengan angka suku tahun ini sudah disimpan dalam Draf. Anda boleh menyemak dan menghantarnya.",
    "Review the Q3 planning doc": "Semak dokumen perancangan Q3",
    "Refactor the sync layer": "Refaktor lapisan penyelarasan",
    "Buy groceries for the week": "Beli barangan runcit untuk seminggu",
    "Read the GRPO paper": "Baca makalah GRPO",
    "Renew passport": "Perbaharui pasport",
    "Plan the spring offsite": "Rancang retret pasukan suku tahun depan",
    "Submit the weekly timesheet": "Hantar timesheet mingguan",
    "Book the dentist appointment": "Buat temu janji dengan doktor gigi",
    "Review the launch checklist": "Semak senarai semak pelancaran",

    // Deferral notes.
    "The agenda comes first": "Agenda dahulu",
    "Groceries can wait for the evening": "Barangan runcit boleh menunggu hingga malam",

    // Habits and their cues.
    "Daily Review": "Semakan Harian",
    "End of day": "Penghujung hari",
    "Evening walk": "Jalan kaki malam",
    "After dinner": "Selepas makan malam",
    "Morning run": "Berlari pagi",
    "After waking up": "Selepas bangun tidur",
    "Read 30 minutes": "Baca 30 minit",
    "Read 30 min": "Baca 30 min",
    "Before bed": "Sebelum tidur",
    "Meditate": "Bermeditasi",
    "Mid-morning": "Pertengahan pagi",
    "Review the day": "Semak semula hari ini",
    "Evening": "Malam",
    "Evening journal": "Jurnal malam",

    // Calendar events and locations.
    "Swift migration review": "Semakan migrasi Swift",
    "Conference Room B": "Bilik Mesyuarat B",
    "Team standup": "Standup pasukan",
    "1:1 with Sam": "1:1 dengan Aiman",
    "Design review": "Semakan reka bentuk",
    "Studio": "Studio",
    "Sprint planning": "Perancangan sprint",
    "Lunch with Sam": "Makan tengah hari dengan Aiman",
    "1:1 with Alex": "1:1 dengan Hafiz",
    "Customer call": "Panggilan pelanggan",
    "Dentist": "Doktor gigi",
    "Roadmap sync": "Penyelarasan roadmap",
    "Morning gym": "Gim pagi",
    "Demo day": "Hari demo",
    "Team offsite": "Retret pasukan",

    // The assistant's briefings.
    "The offsite agenda comes first: the venue can't be booked until it's settled, so I moved the booking to tomorrow. Two meetings this afternoon.":
      "Agenda retret pasukan didahulukan: tempat tidak boleh ditempah sebelum agenda muktamad, jadi saya mengalihkan tempahan ke esok. Ada dua mesyuarat petang ini.",
    "The planning review first while the doc is fresh; the sync refactor takes the long block before lunch.":
      "Semakan perancangan dahulu selagi dokumen masih segar; refaktor lapisan penyelarasan mendapat blok masa yang panjang sebelum makan tengah hari.",
    "The launch checklist first; the status update after the design review.":
      "Senarai semak pelancaran dahulu; kemas kini status selepas semakan reka bentuk.",

    // Memory.
    "notes_for_ai": "Nota untuk AI",
    "new_laptop": "Komputer riba baharu",
    "work_rhythm": "Rentak kerja",
    "working_hours": "Waktu kerja",
    "manager": "Penyelia",
    "writing_style": "Gaya penulisan",
    "current_focus": "Fokus semasa",
    "The user is weighing a couple of UI frameworks for a personal side project — keep any tech suggestions framework-neutral.":
      "Pengguna sedang menimbang beberapa rangka kerja UI untuk projek sampingan peribadi – pastikan cadangan teknikal neutral terhadap rangka kerja.",
    "Before switching laptops, export the database and photo library so nothing is lost in the move.":
      "Sebelum bertukar komputer riba, eksport pangkalan data dan Pustaka Foto supaya tiada apa yang hilang semasa perpindahan.",
    "Does deep work before lunch and keeps afternoons for meetings and email.":
      "Melakukan kerja fokus sebelum makan tengah hari dan menyimpan waktu petang untuk mesyuarat dan e-mel.",
    "Focuses best 9am–12pm; protect mornings for deep work.":
      "Paling fokus dari 9 pagi hingga 12 tengah hari; lindungi waktu pagi untuk kerja fokus.",
    "Reports to Alex; weekly 1:1 on Mondays.":
      "Melapor kepada Hafiz; 1:1 mingguan setiap hari Isnin.",
    "Prefers concise, direct updates — no filler.":
      "Lebih suka kemas kini yang ringkas dan terus – tanpa berbelit-belit.",
    "Shipping the Apple-native rewrite this quarter.":
      "Melancarkan penulisan semula Apple-native suku tahun ini.",

    // Daily reviews.
    "Reviewed the week and lined up next week's offsite planning.":
      "Menyemak minggu ini dan menyediakan perancangan retret untuk minggu depan.",
    "Cleared the inbox and locked in the offsite dates.":
      "Mengosongkan Peti Masuk dan menetapkan tarikh retret.",
    "Still waiting on venue quotes before booking.":
      "Masih menunggu sebut harga tempat sebelum menempah.",
    "Batching errands into one afternoon freed up the rest of the week.":
      "Menggabungkan semua urusan dalam satu petang membebaskan baki minggu ini.",
    "Solid morning of deep work; shipped the planning review.":
      "Pagi yang mantap untuk kerja fokus; semakan perancangan selesai.",
    "Unblocked the sync layer; cleared the investor email.":
      "Halangan pada lapisan penyelarasan diatasi; e-mel pelabur telah dibalas.",
    "Waiting on design sign-off for the calendar grid.":
      "Menunggu kelulusan reka bentuk untuk grid kalendar.",
    "Batching reviews before noon keeps the afternoon open.":
      "Menggabungkan semua semakan sebelum tengah hari memastikan petang kekal lapang.",
    "Steady progress across tasks.": "Kemajuan stabil pada semua tugas.",
    "Closed a few items.": "Beberapa tugas selesai.",
  ]
}
