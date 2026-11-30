# 0017: The site is English only and has a legal notice

- Status: accepted (owner decision, 30 November 2026)
- Changes the specification's "Languages: English and German" for the website and the site part of ADR 0016.

## Context

The site was built in English and German, with a script that sent German browsers to the German page. The owner decided to keep English only, and to add a legal notice like the one on his other project site.

## Decision

- The site is one English page, `index.html`, plus `legal.html`. The German page, the language switch and the script are gone. The site now has no JavaScript at all, and its content security policy allows none.
- `legal.html` is the Impressum according to § 5 DDG with the privacy information: who is responsible, that the site sets no cookies and stores nothing, hosting on GitHub Pages with its legal basis, the visitor's rights, and links. It follows the notice of the owner's Kelpie site. Two differences: the paragraph on local storage is left out, because this site stores nothing, and a paragraph says what the app itself sends, since the app's update check requests a file from this site.
- The app stays bilingual. This decision is about the website only.

## Consequences

- The screenshots on the site are the English ones; the German renderings were removed.
- The address and e-mail address of the owner are published on the site, at his request.
