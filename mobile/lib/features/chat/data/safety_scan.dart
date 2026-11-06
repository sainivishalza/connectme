/// What kind of risk a message the other person sent may carry.
enum RiskKind { money, offPlatform, personalDetails }

class Risk {
  const Risk(this.kind, this.title, this.advice);
  final RiskKind kind;
  final String title;
  final String advice;
}

/// Looks for the patterns romance scams and pressure tactics rely on in what
/// the *other person* wrote. It runs on this device, on text the app has
/// already decrypted: chats are end-to-end encrypted, so the server cannot do
/// this and never sees the result. It only ever shows a gentle warning; it
/// blocks nothing and guesses often enough to be wrong, so the wording says
/// "may".
class SafetyScan {
  const SafetyScan._();

  // English, Spanish and Hindi (Devanagari and the Latin spelling people use
  // when typing Hindi, "paisa", "udhaar"). Keyword lists, so they will miss
  // some scams and flag some innocent messages: the wording says "may".
  static final _money = RegExp(
    r'\b(gift ?cards?|wire (me|the|some)|western union|money ?gram|bitcoin|btc|crypto|usdt|paypal me|cash ?app|venmo me|zelle|send (me )?(some )?(money|cash)|lend me|loan me|need (some )?(money|cash)|invest(ment)? (opportunity|platform|with me)|trading platform|processing fee|pay (for )?my|bank (details|account|transfer)|emergency fund|medical bills?'
    r'|env[ií]ame (dinero|plata)|necesito (dinero|plata)|pr[eé]stame|transferencia|tarjeta de regalo|criptomonedas?|inversi[oó]n segura'
    r'|paise bhej|paisa bhej|paise chahiye|udhaar|udhar de|upi (id|se)|gpay|phonepe|paytm|bank account number)\b'
    r'|पैसे (भेज|चाहिए)|उधार|पैसा भेज|गिफ्ट कार्ड|क्रिप्टो|बैंक खाता',
    caseSensitive: false,
  );

  static final _offPlatform = RegExp(
    r'(\b(whats ?app|telegram|signal me|text me on|add me on|dm me on|snap(chat)?|kik|wechat|line id|move (this )?(chat|conversation) (to|off)|talk (on|off) (here|this app)|hablemos por|escr[ií]beme (a|por)|mi (n[uú]mero|whatsapp)|number de(de)?|mera number|whatsapp par)\b|https?://\S+)'
    r'|व्हाट्सएप|वॉट्सऐप|टेलीग्राम|मेरा नंबर',
    caseSensitive: false,
  );

  static final _details = RegExp(
    r"\b(what('| i)?s your (home )?address|where do you live exactly|send (me )?(your )?(id|passport|licen[cs]e|ssn|social security|card number|pin|password)|your (full )?(surname|last name) and (work|workplace)|photo of your (id|passport|card)"
    r"|d[oó]nde vives exactamente|tu direcci[oó]n|env[ií]ame (tu )?(dni|pasaporte|contrase[nñ]a)|n[uú]mero de (tarjeta|cuenta)"
    r"|aadhaar|aadhar|pan card|otp bhej|apna address|ghar ka address)\b"
    r'|आधार|ओटीपी|पासवर्ड भेज|घर का पता',
    caseSensitive: false,
  );

  /// The most serious risk in [text], or null when nothing stands out.
  static Risk? check(String text) {
    if (text.length < 4) return null;
    if (_money.hasMatch(text)) {
      return const Risk(
        RiskKind.money,
        'This message may be asking for money',
        'Never send money, gift cards or crypto to someone you have not met in person, however kind or urgent it sounds.',
      );
    }
    if (_details.hasMatch(text)) {
      return const Risk(
        RiskKind.personalDetails,
        'This message asks for private details',
        'Do not share ID documents, card or bank details, passwords or your exact address with someone you have just met.',
      );
    }
    if (_offPlatform.hasMatch(text)) {
      return const Risk(
        RiskKind.offPlatform,
        'They are moving you to another app or a link',
        'Links and other apps are where most scams continue. Stay here until you trust them, and do not open links you did not expect.',
      );
    }
    return null;
  }
}
