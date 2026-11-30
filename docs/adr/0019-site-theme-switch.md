# 0019: The site has a switch between light and dark, and stores that choice

- Status: accepted (owner request, 30 November 2026)
- Changes ADR 0017 and ADR 0018: a second script, and the site now stores one entry in the browser.

## Context

The owner asked for a switch between the light and the dark appearance in the header, a link with an icon to GitHub next to it, and for the link to the agent convention to leave the footer. Until now the site followed the system's appearance and stored nothing; the legal notice said so.

## Decision

- **Switch.** Without a choice the page follows the system, as before. The switch in the header sets the other appearance. `site/theme.js` keeps the choice in the browser's local storage, in the entry `maintenance-watcher-theme`, so it holds on the next page and the next visit. Nothing is stored unless the switch is used. The script is loaded in the head without `defer`, so a stored choice applies before the page is painted. The switch is hidden in the markup and shown by the script.
- **Legal notice.** The sentence "stores nothing in your browser" is gone, and a paragraph "Local storage" names the entry, as on the owner's Kelpie site. The entry holds no personal data and is not transmitted.
- **GitHub link.** An icon link to the repository stands next to the switch, with a text alternative. The icons are inline SVG; the content security policy stays at the site's own files.
- **Footer.** The link to the agent convention is removed; the document stays in the repository and is linked from the README.

## Consequences

- The site has two scripts, `theme.js` and `copy.js`, and both pages load `theme.js`.
- The dark colours are defined twice in the stylesheet: for the system's preference and for the choice. They must be changed together.
