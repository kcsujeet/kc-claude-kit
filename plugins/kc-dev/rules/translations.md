---
paths:
  - "**/*.{ts,tsx,js,jsx,vue,svelte,rb,erb}"
contains: (useTranslations|useTranslation|getTranslations|i18n|I18n|(^|[^A-Za-z_.])t[( ] *['"`])
also:
  - "**/{locales,messages,i18n}/**/*.{json,yml,yaml,po}"
---
# Translated text

- Edit only the source language when the others are made by a tool.
- Search the source file for the same text before adding a key, and reuse it.
- A key names its text. Shared words live in the shared section, not in a feature.
- Never join translated pieces; use one message with a placeholder, and plural forms only for a real count.
- Attach no grammar to a placeholder (`{name}'s`).
- Translated text is never stored, compared or used as an id.
