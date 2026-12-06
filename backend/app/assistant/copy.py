"""Static user-facing text (greetings, suggested prompts) in hi / kn / en."""

GREETINGS = {
    "hi": "नमस्ते! मैं राहसेतु सहायक हूँ। बताइए, क्या करना है?",
    "kn": "ನಮಸ್ಕಾರ! ನಾನು ರಾಹಸೇತು ಸಹಾಯಕ. ಹೇಳಿ, ನಿಮಗೆ ಏನು ಬೇಕು?",
    "en": "Hello! I'm the RaahSetu assistant. What would you like to do?",
}

PROMPTS = {
    "shipper": {
        "hi": ["500 किलो टमाटर तुमकुरु से बेंगलुरु भेजना है", "मेरा लोड कहाँ है?", "पिछला रिक्वेस्ट दिखाओ"],
        "kn": ["500 ಕೆಜಿ ಟೊಮೆಟೊ ತುಮಕೂರಿನಿಂದ ಬೆಂಗಳೂರಿಗೆ ಕಳುಹಿಸಬೇಕು", "ನನ್ನ ಲೋಡ್ ಎಲ್ಲಿದೆ?"],
        "en": ["Send 500 kg tomatoes from Tumakuru to Bengaluru", "Where is my load?", "Show my last request"],
    },
    "transporter": {
        "hi": ["तुमकुरु से बेंगलुरु कोई लोड है?", "2 टन का लोड दिखाओ", "मेरी ट्रिप दिखाओ"],
        "kn": ["ತುಮಕೂರಿನಿಂದ ಬೆಂಗಳೂರಿಗೆ ಲೋಡ್ ಇದೆಯೇ?", "ನನ್ನ ಟ್ರಿಪ್ ತೋರಿಸಿ"],
        "en": ["Any load from Tumakuru to Bengaluru?", "Show 2 tonne loads", "Show my trips"],
    },
}


def language_of(locale: str | None) -> str:
    code = (locale or "hi-IN").split("-")[0].lower()
    return code if code in GREETINGS else "en"


def greeting(locale: str | None) -> str:
    return GREETINGS[language_of(locale)]


def suggested_prompts(role: str, locale: str | None) -> list[str]:
    return list(PROMPTS.get(role, PROMPTS["shipper"])[language_of(locale)])


FRIENDLY_ERRORS = {
    "timeout": "The assistant is taking too long. Please try again, or use the form.",
    "unavailable": "The assistant is not available right now. Please use the form.",
    "limit": "You have reached today's assistant limit. Please use the form or try tomorrow.",
}
